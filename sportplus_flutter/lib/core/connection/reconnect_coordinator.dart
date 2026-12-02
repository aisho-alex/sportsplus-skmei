/// Автоматическое переподключение к последним часам после непреднамеренного
/// разрыва BLE-связи.
///
/// Логика отделена от `AndroidBleTransport` и платформы, чтобы backoff,
/// отмена и защита от параллельных/устаревших попыток проверялись
/// unit-тестами. Транспорт передаёт [ReconnectCoordinator.start] колбэк,
/// который выполняет реальное подключение и возвращает `true` при успехе.
library;

import 'dart:async';

import '../models/watch_device.dart';

/// Политика задержек между попытками: 1, 2, 4, 8, 16, 30, 30… секунд.
///
/// Первая попытка — примерно через секунду после разрыва; рост
/// экспоненциальный с потолком [maxDelay] (30 секунд).
class ReconnectBackoff {
  ReconnectBackoff({
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.multiplier = 2,
  }) : assert(initialDelay > Duration.zero, 'initialDelay must be > 0'),
       assert(maxDelay >= initialDelay, 'maxDelay must be >= initialDelay'),
       assert(multiplier > 1, 'multiplier must be > 1'),
       _next = initialDelay;

  final Duration initialDelay;
  final Duration maxDelay;
  final num multiplier;

  Duration _next;

  /// Возвращает задержку очередной попытки и сдвигает внутренний шаг.
  Duration nextDelay() {
    final delay = _next;
    final increased = _next * multiplier;
    _next = increased > maxDelay ? maxDelay : increased;
    return delay;
  }

  /// Возвращает последовательность к первой задержке.
  void reset() => _next = initialDelay;
}

/// Фабрика таймеров: подменяется в тестах, чтобы не ждать реальные секунды.
typedef ReconnectTimerFactory =
    Timer Function(Duration delay, void Function() callback);

/// Колбэк одной попытки. [generation] меняется при [ReconnectCoordinator.start]
/// и [ReconnectCoordinator.cancel]; реализация должна сверять его с
/// актуальным, чтобы не применить результат устаревшей попытки.
typedef ReconnectAttempt =
    Future<bool> Function(WatchDevice device, int generation);

/// Единственный владелец таймера переподключения.
///
/// Гарантии:
/// - одновременно запланирована максимум одна попытка;
/// - [start] и [cancel] увеличивают поколение, поэтому сработавший старый
///   таймер (даже если платформа не отменила его) игнорируется;
/// - при неудаче или исключении попытки планируется следующая с backoff;
/// - успешная попытка останавливает цикл, но не стирает последнее устройство
///   в транспорте — следующий разрыв снова вызовет [start].
class ReconnectCoordinator {
  factory ReconnectCoordinator({
    ReconnectBackoff? backoff,
    ReconnectTimerFactory? timerFactory,
    void Function(String message)? log,
  }) => ReconnectCoordinator._(
    backoff ?? ReconnectBackoff(),
    timerFactory ?? ((delay, callback) => Timer(delay, callback)),
    log,
  );

  ReconnectCoordinator._(this._backoff, this._timerFactory, this._log);

  final ReconnectBackoff _backoff;
  final ReconnectTimerFactory _timerFactory;
  final void Function(String message)? _log;

  Timer? _timer;
  WatchDevice? _device;
  ReconnectAttempt? _attempt;
  bool _enabled = false;
  bool _inFlight = false;
  int _generation = 0;
  int _attemptNumber = 0;
  Duration? _pendingDelay;

  /// `true`, пока цикл переподключения активен (включая ожидание таймера).
  bool get isEnabled => _enabled;

  /// `true`, если сейчас ждём срабатывания таймера.
  bool get isScheduled => _timer != null;

  /// `true`, если попытка подключения выполняется.
  bool get isInFlight => _inFlight;

  /// Текущее поколение цикла.
  int get generation => _generation;

  /// Количество начатых попыток в текущем цикле.
  int get attemptNumber => _attemptNumber;

  /// Задержка запланированной попытки (`null`, если таймера нет).
  Duration? get pendingDelay => _pendingDelay;

  /// Запускает цикл для [device]; возвращает задержку первой попытки.
  ///
  /// Повторный вызов заменяет предыдущий цикл: старый таймер отменяется, а
  /// его поколение становится недействительным.
  Duration start(WatchDevice device, ReconnectAttempt attempt) {
    cancel();
    _enabled = true;
    _device = device;
    _attempt = attempt;
    return _scheduleNext();
  }

  /// Отменяет таймер и текущий цикл. Результат уже выполняющейся попытки
  /// будет проигнорирован благодаря смене поколения.
  void cancel() {
    _generation++;
    _enabled = false;
    _timer?.cancel();
    _timer = null;
    _pendingDelay = null;
    _device = null;
    _attempt = null;
    _inFlight = false;
    _attemptNumber = 0;
    _backoff.reset();
  }

  Duration _scheduleNext() {
    _timer?.cancel();
    final generation = _generation;
    final device = _device;
    final delay = _backoff.nextDelay();
    _pendingDelay = delay;
    if (device != null) {
      _log?.call(
        'Повторное подключение к «${device.name}» через '
        '${delay.inMilliseconds} мс',
      );
    }
    _timer = _timerFactory(delay, () {
      if (!_enabled || generation != _generation) return;
      _timer = null;
      _pendingDelay = null;
      unawaited(_run(generation));
    });
    return delay;
  }

  Future<void> _run(int generation) async {
    if (!_enabled || generation != _generation || _inFlight) return;
    final attempt = _attempt;
    final device = _device;
    if (attempt == null || device == null) return;
    _inFlight = true;
    _attemptNumber++;
    var succeeded = false;
    try {
      succeeded = await attempt(device, generation);
    } catch (error) {
      if (generation == _generation) {
        _log?.call('Повторное подключение не удалось: $error');
      }
      succeeded = false;
    } finally {
      if (generation == _generation) _inFlight = false;
    }
    if (!_enabled || generation != _generation) return;
    if (succeeded) {
      _enabled = false;
      _device = null;
      _attempt = null;
      _timer = null;
      _pendingDelay = null;
      return;
    }
    _scheduleNext();
  }
}
