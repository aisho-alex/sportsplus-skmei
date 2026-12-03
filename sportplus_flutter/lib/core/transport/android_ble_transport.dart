/// Реальный BLE-транспорт часов Sports+ (Skmei) для Android на
/// `flutter_blue_plus`.
///
/// GATT и последовательность подключения Sports+: service 0xFFF0, запись в
/// 0xFFF6, уведомления 0xFFF7; обмен начинается после подписки на 0xFFF7.
/// Handshake — безопасное подмножество из `session.md` §10: установка
/// времени (0x01, обязательный ack) и запрос конфигурации (0x62, запрос
/// без записи). Профиль пользователя (0x02), цель шагов (0x0B), единицы
/// (0x0F) и формат времени (0x37) при подключении НЕ отправляются, чтобы
/// не перезаписывать настройки часов. Ответ 0x62 задаёт режим push: при
/// `messagePush == true` и для нулевого эхо Skmei отправляются текстовые кадры;
/// при достоверном false или отсутствии ответа — только событие 0x4D.
///
/// Непреднамеренный разрыв связи запускает автоматическое переподключение
/// к последним часам ([ReconnectCoordinator]): первая попытка примерно
/// через секунду, затем экспоненциальный backoff с потолком 30 секунд.
/// Foreground-сервис на это время не останавливается; явный [disconnect]
/// или [dispose] отменяют цикл и останавливают сервис.
library;

import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../commands/watch_command.dart';
import '../connection/reconnect_coordinator.dart';
import '../connection/watch_connection_bridge.dart';
import '../connection/watch_connection_service_coordinator.dart';
import '../models/activity_day.dart';
import '../models/ble_log_entry.dart';
import '../models/push_notification.dart';
import '../models/watch_alarm.dart';
import '../models/watch_data.dart';
import '../models/watch_device.dart';
import '../permissions/notification_permissions.dart';
import '../protocol/protocol.dart';
import 'ble_event.dart';
import 'ble_transport.dart';
import 'push_delivery.dart';
import 'watch_mapping.dart';

/// Ожидание конкретного входящего пакета после записи кадра.
class _PacketWaiter {
  _PacketWaiter(this.match);

  /// Возвращает true, когда пакет — искомый ответ (пакет потребляется
  /// и не уходит в общую диспетчеризацию).
  final bool Function(IncomingPacket packet) match;
  final Completer<void> done = Completer<void>();
}

/// Попытка подключения/переподключения устарела: пользователь отключился,
/// начал новое подключение или цикл retry отменён.
class _StaleConnectionAttempt implements Exception {
  const _StaleConnectionAttempt();
}

/// BLE-транспорт Sports+ поверх flutter_blue_plus.
class AndroidBleTransport implements BleTransport {
  AndroidBleTransport({
    DateTime Function()? clock,
    WatchConnectionBridge? connectionBridge,
    NotificationPermissions? notificationPermissions,
    ReconnectBackoff? reconnectBackoff,
    ReconnectTimerFactory? reconnectTimerFactory,
  }) : _clock = clock ?? DateTime.now {
    _reconnects = ReconnectCoordinator(
      backoff: reconnectBackoff,
      timerFactory: reconnectTimerFactory,
      log: (message) => _log(LogDirection.system, message),
    );
    // Foreground-сервис подключается только когда передан мост (Android);
    // без него транспорт работает как раньше — только BLE.
    final bridge = connectionBridge;
    if (bridge != null) {
      _connectionService = WatchConnectionServiceCoordinator(
        bridge: bridge,
        permissions: notificationPermissions,
        log: (message) => _log(LogDirection.system, message),
      );
    }
  }

  /// Сервис и характеристики Sports+: fff0 / запись fff6 / notify fff7.
  static final Guid _serviceUuid = Guid('fff0');
  static final Guid _writeUuid = Guid('fff6');
  static final Guid _notifyUuid = Guid('fff7');

  static const Duration _scanTimeout = Duration(seconds: 15);
  static const Duration _connectTimeout = Duration(seconds: 20);
  static const Duration _adapterOnTimeout = Duration(seconds: 15);

  /// Ретраи как в оригинале: шаг повторяется с периодом 3 с
  /// (`m1/a.java`), общий бюджет ограничен 30-секундным таймаутом.
  static const Duration _ackTimeout = Duration(seconds: 3);
  static const int _maxAttempts = 3;

  /// Интервал между текстовыми кадрами уведомления — `postDelayed(…, 50)`
  /// оригинала (`y1/a.java:107–110`).
  static const Duration _textFrameInterval = Duration(milliseconds: 50);

  final DateTime Function() _clock;
  WatchConnectionServiceCoordinator? _connectionService;
  late final ReconnectCoordinator _reconnects;
  final StreamController<BleEvent> _events =
      StreamController<BleEvent>.broadcast();
  final ProtocolParser _parser = ProtocolParser();
  final Map<int, WatchAlarm> _alarmSlots = <int, WatchAlarm>{};
  final List<_PacketWaiter> _waiters = <_PacketWaiter>[];
  final WatchPushSupport _pushSupport = WatchPushSupport();

  StreamSubscription<List<ScanResult>>? _scanResultsSub;
  StreamSubscription<bool>? _scanStateSub;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;

  Future<void> _queue = Future<void>.value();
  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;
  WatchData? _lastData;
  DateTime? _connectedAt;

  /// Последние часы, к которым подключался пользователь. Переживает
  /// непреднамеренный разрыв и используется для автопереподключения;
  /// очищается при явном [disconnect]/[dispose].
  WatchDevice? _lastDevice;
  bool _scanning = false;
  bool _ready = false;
  bool _userDisconnect = false;

  /// `true` после успешного handshake: только тогда потеря связи запускает
  /// автопереподключение. Явное отключение сбрасывает флаг.
  bool _autoReconnect = false;

  /// Поколение подключения. Инкрементируется при каждом явном подключении,
  /// отключении и новой попытке автопереподключения. Асинхронные шаги
  /// сверяют захваченное значение и не применяют результат устаревшей
  /// попытки (аналог session guard для кадров уведомлений).
  var _connectGeneration = 0;

  /// Счётчик сессий подключения: инкрементируется при каждом разрыве.
  /// Долгие операции (отправка уведомления) сверяют захваченное значение
  /// и прекращают запись хвоста кадров после дисконнекта — аналог очистки
  /// очередей при разрыве в оригинале (`y1/a.java:46–51`).
  var _session = 0;

  @override
  Stream<BleEvent> get events => _events.stream;

  @override
  bool get isMock => false;

  // ---------------------------------------------------------------- scan

  @override
  Future<void> startScan() async {
    await stopScan();
    await _ensureAdapterOn();
    _scanning = true;
    _emit(const ScanStateChanged(true));
    _log(
      LogDirection.system,
      'Запущено сканирование BLE (как в оригинале — все устройства с именем)',
    );
    _scanResultsSub = FlutterBluePlus.onScanResults.listen(
      _onScanResults,
      onError: (Object error) => _emit(
        TransportError(
          describeBleError(error, fallback: 'Ошибка сканирования'),
        ),
      ),
    );
    _scanStateSub = FlutterBluePlus.isScanning.listen((isScanning) {
      if (!isScanning && _scanning) {
        _scanning = false;
        _log(LogDirection.system, 'Сканирование завершено');
        _emit(const ScanStateChanged(false));
      }
    });
    try {
      await FlutterBluePlus.startScan(timeout: _scanTimeout);
    } catch (error) {
      _scanning = false;
      await _cancelScanSubscriptions();
      _emit(const ScanStateChanged(false));
      throw BleTransportException(
        describeBleError(error, fallback: 'Не удалось запустить сканирование'),
      );
    }
  }

  @override
  Future<void> stopScan() async {
    if (FlutterBluePlus.isScanningNow) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // Уже остановлено системой — не критично.
      }
    }
    await _cancelScanSubscriptions();
    if (_scanning) {
      _scanning = false;
      _log(LogDirection.system, 'Сканирование остановлено');
      _emit(const ScanStateChanged(false));
    }
  }

  void _onScanResults(List<ScanResult> results) {
    for (final result in results) {
      final advName = result.advertisementData.advName;
      final name = advName.isNotEmpty ? advName : result.device.platformName;
      // Оригинал отбрасывает устройства без имени (`n2/b.java:32`).
      if (name.isEmpty) continue;
      _emit(
        DeviceFound(
          WatchDevice(
            id: result.device.remoteId.str,
            name: name,
            rssi: result.rssi,
          ),
        ),
      );
    }
  }

  Future<void> _cancelScanSubscriptions() async {
    await _scanResultsSub?.cancel();
    _scanResultsSub = null;
    await _scanStateSub?.cancel();
    _scanStateSub = null;
  }

  Future<void> _ensureAdapterOn() async {
    // Вызывается только из явного startScan: в фоне автопереподключение
    // никогда не включает Bluetooth (turnOn) само.
    if (!await FlutterBluePlus.isSupported) {
      throw BleTransportException('BLE не поддерживается на этом устройстве');
    }
    final state = FlutterBluePlus.adapterStateNow;
    if (state == BluetoothAdapterState.on) return;
    if (state == BluetoothAdapterState.unauthorized) {
      throw BleTransportException(
        'Нет разрешения на Bluetooth. Разрешите «Устройства поблизости» '
        'для приложения в настройках системы.',
      );
    }
    if (state == BluetoothAdapterState.off) {
      _log(
        LogDirection.system,
        'Bluetooth выключен — запрашиваем включение у системы',
      );
      try {
        await FlutterBluePlus.turnOn();
      } catch (error) {
        throw BleTransportException(describeBleError(error));
      }
    }
    try {
      await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(_adapterOnTimeout);
    } on TimeoutException {
      throw BleTransportException(
        'Bluetooth выключен. Включите Bluetooth и повторите поиск.',
      );
    }
  }

  // ------------------------------------------------------------ connect

  @override
  Future<void> connect(WatchDevice device) async {
    // Явное подключение отменяет возможный цикл переподключения и начинает
    // новое поколение: результаты старых асинхронных шагов игнорируются.
    _reconnects.cancel();
    _autoReconnect = false;
    _userDisconnect = false;
    _lastDevice = device;
    final generation = ++_connectGeneration;

    if (_device != null) {
      await _teardown(generation: generation);
      await _connectionService?.onWatchDisconnected();
      _emit(
        const WatchDisconnected(reason: 'Переключение на другое устройство'),
      );
    }
    await stopScan();
    _alarmSlots.clear();
    _lastData = null;
    _parser.reset();
    _pushSupport.reset();
    _log(LogDirection.system, 'Подключение к «${device.name}»…');

    try {
      await _establishLink(device, generation);
    } on _StaleConnectionAttempt {
      // Пользователь отключился или начал новое подключение — молча выходим.
      return;
    } catch (error) {
      if (generation != _connectGeneration) return;
      await _connectionService?.onWatchDisconnected();
      throw BleTransportException(
        describeBleError(error, fallback: 'Не удалось подключиться'),
      );
    }
    if (generation != _connectGeneration) return;
    _markConnected(device, generation);
  }

  /// Подключение, подписка на notify и handshake без изменения публичного
  /// состояния (кроме временных [_device]/[_writeChar] для teardown).
  ///
  /// Вызывается и из явного [connect], и из автопереподключения. При ошибке
  /// в актуальном поколении выполняет [_teardown]; устаревшая попытка сама
  /// освобождает свои подписки, не трогая состояние более новой сессии.
  Future<void> _establishLink(WatchDevice device, int generation) async {
    final btDevice = BluetoothDevice.fromId(device.id);
    StreamSubscription<List<int>>? rxSub;
    BluetoothCharacteristic? writeChar;
    try {
      // MTU не запрашиваем — кадры 16 байт помещаются в дефолтный ATT
      // payload, оригинал MTU тоже не меняет (`session.md` §9).
      // License.nonprofit: личное некоммерческое использование
      // (замена приложения для собственных часов).
      await btDevice.connect(
        license: License.nonprofit,
        timeout: _connectTimeout,
        mtu: null,
      );
      if (generation != _connectGeneration) {
        throw const _StaleConnectionAttempt();
      }
      _device = btDevice;

      final channel = await _openChannel(btDevice);
      writeChar = channel.write;
      rxSub = channel.rx;
      if (generation != _connectGeneration) {
        throw const _StaleConnectionAttempt();
      }
      _writeChar = writeChar;
      _rxSub = rxSub;

      await _handshake();
      if (generation != _connectGeneration) {
        throw const _StaleConnectionAttempt();
      }
      if (!btDevice.isConnected) {
        throw BleTransportException(
          'Соединение с часами закрыто во время handshake',
        );
      }

      // Слушатели вешаются только после handshake: до этого разрыв уже
      // приводит к ошибке connect/handshake, и отдельный retry не нужен.
      _connSub = btDevice.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected &&
            identical(_device, btDevice) &&
            !_userDisconnect) {
          _handleLinkLoss('Соединение с часами разорвано');
        }
      });
      // Потеря Bluetooth во время работы — понятная ошибка и разрыв.
      _adapterSub = FlutterBluePlus.adapterState.listen((state) {
        if (state != BluetoothAdapterState.on && identical(_device, btDevice)) {
          _handleLinkLoss('Bluetooth выключен — соединение с часами потеряно');
        }
      });
    } on _StaleConnectionAttempt {
      await _releaseAttempt(btDevice, rxSub, writeChar);
      rethrow;
    } catch (error) {
      if (generation == _connectGeneration) {
        await _teardown(generation: generation);
      } else {
        await _releaseAttempt(btDevice, rxSub, writeChar);
      }
      rethrow;
    }
  }

  Future<({BluetoothCharacteristic write, StreamSubscription<List<int>> rx})>
  _openChannel(BluetoothDevice btDevice) async {
    final services = await btDevice.discoverServices();
    BluetoothCharacteristic? writeChar;
    BluetoothCharacteristic? notifyChar;
    for (final service in services) {
      if (!_uuidIs(service.uuid, _serviceUuid)) continue;
      for (final characteristic in service.characteristics) {
        if (_uuidIs(characteristic.uuid, _writeUuid)) {
          writeChar = characteristic;
        } else if (_uuidIs(characteristic.uuid, _notifyUuid)) {
          notifyChar = characteristic;
        }
      }
    }
    if (writeChar == null || notifyChar == null) {
      throw BleTransportException(
        'Это устройство не похоже на часы Sports+: сервис FFF0 '
        'с характеристиками FFF6/FFF7 не найден.',
      );
    }
    // Подписка на данные до включения уведомлений — как требует
    // flutter_blue_plus (onValueReceived).
    final rxSub = notifyChar.onValueReceived.listen(_onRx);
    try {
      // setNotifyValue пишет CCCD 0x2902 и завершается после
      // onDescriptorWrite — точки старта сессии в оригинале
      // (`session.md` §2).
      await notifyChar.setNotifyValue(true);
    } catch (_) {
      await rxSub.cancel();
      rethrow;
    }
    return (write: writeChar, rx: rxSub);
  }

  /// Успешное завершение подключения: публичное событие, foreground-сервис
  /// и начальное чтение. Вызывается для явного connect и reconnect.
  void _markConnected(WatchDevice device, int generation) {
    if (generation != _connectGeneration) return;
    _ready = true;
    _autoReconnect = true;
    _connectedAt = _clock();
    _log(LogDirection.watchToApp, 'Канал обмена с часами готов');
    _emit(WatchConnected(device));
    // Foreground-сервис запускается (или подтверждает работу после
    // reconnect) только после успешного handshake. Запрос
    // POST_NOTIFICATIONS может ждать пользователя, поэтому не блокирует
    // завершение connect().
    unawaited(_connectionService?.onWatchConnected(device.name));
    unawaited(_enqueue(_postConnectRefresh));
  }

  /// Минимальный безопасный handshake (`session.md` §10): время + запрос
  /// конфигурации. Настройки (профиль/цель/единицы/формат) не пишутся.
  ///
  /// Ответ 0x62 сохраняется в [_pushSupport]. Нулевое эхо Skmei 1301 включает
  /// проверенный режим совместимости с текстом. Если ответа нет, режим
  /// остаётся выключенным (только звук).
  Future<void> _handshake() async {
    await _exchange(
      WatchCommands.setTime(_clock()),
      accept: (p) => p is AckPacket && p.opcode == 0x01,
      description: 'синхронизация времени',
    );
    _log(LogDirection.watchToApp, 'Часы подтвердили установку времени');
    try {
      final config = await _exchange(
        WatchCommands.requestDeviceConfig(),
        accept: (p) => p is DeviceConfigPacket,
        description: 'запрос конфигурации часов',
      );
      final packet = config! as DeviceConfigPacket;
      _applyPushConfig(packet);
    } catch (error) {
      // Запрос информационный — отсутствие ответа не блокирует работу,
      // но текст отправлять нельзя: режим неизвестен → только звук.
      _pushSupport.reset();
      _log(
        LogDirection.system,
        'Конфигурация часов не получена: ${describeBleError(error)}. '
        'Текст уведомлений отключён — только звук (0x4D)',
      );
    }
  }

  /// Применяет [DeviceConfigPacket.messagePush] и явно логирует режим.
  void _applyPushConfig(DeviceConfigPacket config) {
    _pushSupport.apply(config);
    if (_pushSupport.isEchoCompatibility) {
      _log(
        LogDirection.system,
        'Конфигурация часов вернула эхо запроса: возможности неизвестны, '
        'используется проверенный режим 0x4D и текстовых кадров',
      );
    } else if (_pushSupport.messagePush) {
      _log(
        LogDirection.system,
        'Часы поддерживают текст уведомлений (messagePush=true): '
        'будут кадры 0x4D и текстовые',
      );
    } else {
      _log(
        LogDirection.system,
        'Часы в режиме только звука (messagePush=false): '
        'отправляется 0x4D, текстовые кадры не отправляются',
      );
    }
  }

  /// Отпускает ресурсы устаревшей попытки, не затрагивая более новую сессию.
  Future<void> _releaseAttempt(
    BluetoothDevice btDevice,
    StreamSubscription<List<int>>? rxSub,
    BluetoothCharacteristic? writeChar,
  ) async {
    await rxSub?.cancel();
    if (identical(_rxSub, rxSub)) _rxSub = null;
    if (identical(_writeChar, writeChar)) _writeChar = null;
    if (identical(_device, btDevice)) _device = null;
    await _disconnectQuietly(btDevice);
  }

  Future<void> _disconnectQuietly(BluetoothDevice device) async {
    try {
      await device.disconnect();
    } catch (_) {
      // Соединение уже разорвано системой.
    }
  }

  /// Начальное чтение после подключения: заряд, текущая активность и
  /// будильники. Полная история автоматически не запрашивается.
  Future<void> _postConnectRefresh() async {
    try {
      await _requestBattery();
    } catch (error) {
      _log(
        LogDirection.system,
        'Заряд батареи не получен: ${describeBleError(error)}',
      );
    }
    try {
      await _requestTodaySummary();
    } catch (error) {
      _log(
        LogDirection.system,
        'Текущая активность не получена: ${describeBleError(error)}',
      );
    }
    try {
      await _readAlarms();
    } catch (error) {
      _log(
        LogDirection.system,
        'Будильники не прочитаны: ${describeBleError(error)}',
      );
    }
  }

  @override
  Future<void> disconnect() async {
    final wasReady = _ready;
    final wasRetrying =
        _reconnects.isEnabled ||
        _reconnects.isScheduled ||
        _reconnects.isInFlight;
    _autoReconnect = false;
    _userDisconnect = true;
    _lastDevice = null;
    _connectGeneration++;
    _reconnects.cancel();
    await _teardown();
    await _connectionService?.onWatchDisconnected();
    if (wasRetrying) {
      _log(LogDirection.system, 'Автоматическое переподключение отменено');
    }
    if (wasReady) {
      _log(LogDirection.system, 'Соединение закрыто приложением');
    }
    if (wasReady || wasRetrying) {
      _emit(const WatchDisconnected(reason: 'Отключено пользователем'));
    }
  }

  void _handleLinkLoss(String reason) {
    if (_device == null) return;
    final lastDevice = _lastDevice;
    final shouldReconnect =
        _autoReconnect && !_userDisconnect && lastDevice != null;
    final connectedAt = _connectedAt;
    final sessionSuffix = connectedAt == null
        ? ''
        : ' (сессия ${_clock().difference(connectedAt).inSeconds} с)';
    final teardown = _teardown();
    _log(LogDirection.system, '$reason$sessionSuffix');
    _emit(
      WatchDisconnected(reason: reason, reconnectScheduled: shouldReconnect),
    );
    if (!shouldReconnect) _emit(TransportError(reason));
    unawaited(_finishLinkLoss(teardown, lastDevice, shouldReconnect));
  }

  /// Дожидается teardown и только затем запускает retry: так первая попытка
  /// не пересекается с отменой подписок и disconnect старого соединения.
  Future<void> _finishLinkLoss(
    Future<void> teardown,
    WatchDevice? lastDevice,
    bool shouldReconnect,
  ) async {
    try {
      await teardown;
    } catch (_) {
      // Ошибки teardown уже не влияют на решение о переподключении.
    }
    final currentDevice = _lastDevice;
    final reconnect =
        shouldReconnect &&
        _autoReconnect &&
        !_userDisconnect &&
        lastDevice != null &&
        !_ready &&
        _device == null &&
        currentDevice != null &&
        currentDevice.id == lastDevice.id;
    if (reconnect) {
      // Foreground-сервис намеренно не останавливается: он удерживает
      // процесс и BLE-стек, пока идут попытки переподключения.
      _log(
        LogDirection.system,
        'Связь потеряна — запускаем автопереподключение; '
        'foreground-сервис остаётся активным',
      );
      _reconnects.start(currentDevice, _attemptReconnect);
    } else if (!_ready && _device == null && !_reconnects.isEnabled) {
      // Нет активного соединения и нового цикла — сервис больше не нужен.
      await _connectionService?.onWatchDisconnected();
    }
  }

  /// Одна попытка автопереподключения. Возвращает `true`, когда цикл нужно
  /// остановить (успех, отмена или смена устройства), `false` — когда
  /// координатор должен запланировать следующую попытку.
  Future<bool> _attemptReconnect(WatchDevice device, int generation) async {
    if (generation != _reconnects.generation) return true;
    if (_userDisconnect || !_autoReconnect) return true;
    final last = _lastDevice;
    if (last == null || last.id != device.id) return true;

    // Никакого turnOn в фоне: если Bluetooth выключен, просто ждём
    // следующую попытку. Пользователь включит адаптер сам.
    final adapter = FlutterBluePlus.adapterStateNow;
    if (adapter != BluetoothAdapterState.on) {
      _log(
        LogDirection.system,
        adapter == BluetoothAdapterState.off
            ? 'Bluetooth выключен — переподключение отложено '
                  '(включение в фоне не запрашивается)'
            : 'Bluetooth недоступен ($adapter) — переподключение отложено',
      );
      return false;
    }

    final attemptNumber = _reconnects.attemptNumber;
    final connectGeneration = ++_connectGeneration;
    _alarmSlots.clear();
    _lastData = null;
    _parser.reset();
    _pushSupport.reset();
    _log(
      LogDirection.system,
      'Повторное подключение к «${device.name}»… (попытка $attemptNumber)',
    );
    try {
      await _establishLink(device, connectGeneration);
    } on _StaleConnectionAttempt {
      return true;
    } catch (error) {
      if (connectGeneration != _connectGeneration) return true;
      _log(
        LogDirection.system,
        'Переподключение не удалось (попытка $attemptNumber): '
        '${describeBleError(error)}',
      );
      return false;
    }
    if (connectGeneration != _connectGeneration) return true;
    _log(
      LogDirection.system,
      'Связь с «${device.name}» восстановлена (попытка $attemptNumber)',
    );
    _markConnected(device, connectGeneration);
    return true;
  }

  Future<void> _teardown({int? generation}) async {
    // Устаревшая попытка не должна рвать состояние более новой сессии.
    if (generation != null && generation != _connectGeneration) return;
    _ready = false;
    _connectedAt = null;
    _session++;
    _failWaiters();
    final device = _device;
    _device = null;
    _writeChar = null;
    await _rxSub?.cancel();
    _rxSub = null;
    await _connSub?.cancel();
    _connSub = null;
    await _adapterSub?.cancel();
    _adapterSub = null;
    _parser.reset();
    _pushSupport.reset();
    if (device != null && device.isConnected) {
      await _disconnectQuietly(device);
    }
  }

  // ------------------------------------------------------------ incoming

  void _onRx(List<int> data) {
    for (final packet in _parser.feed(data)) {
      _logPacket(packet);
      if (_offerToWaiters(packet)) continue;
      _dispatch(packet);
    }
  }

  bool _offerToWaiters(IncomingPacket packet) {
    for (final waiter in List<_PacketWaiter>.of(_waiters)) {
      if (waiter.match(packet)) {
        if (!waiter.done.isCompleted) waiter.done.complete();
        return true;
      }
    }
    return false;
  }

  void _failWaiters() {
    for (final waiter in _waiters) {
      if (!waiter.done.isCompleted) waiter.done.complete();
    }
    _waiters.clear();
  }

  void _dispatch(IncomingPacket packet) {
    switch (packet) {
      case RealtimePacket():
        _lastData = watchDataFromRealtime(packet, _clock());
        _emit(WatchDataUpdated(_lastData!));
      case BatteryPacket():
        _logBattery(packet);
      case AlarmPacket():
        _alarmSlots[packet.id + 1] = watchAlarmFromPacket(packet);
      case DeviceConfigPacket():
        _applyPushConfig(packet);
      case InvalidPacket():
        _log(LogDirection.system, 'Отброшен повреждённый кадр: $packet');
      default:
        // Остальные типизированные пакеты (история и т.п.) уже залогированы.
        break;
    }
  }

  void _logPacket(IncomingPacket packet) {
    final detail = switch (packet) {
      InvalidPacket(:final bytes) => frameToHex(bytes),
      UnknownPacket(:final frame) => frameToHex(frame),
      SumSportPartPacket(:final frame) => frameToHex(frame),
      HeartHistoryPacket(:final frame) => frameToHex(frame),
      _ => null,
    };
    _emit(
      LogEntryAdded(
        BleLogEntry(
          timestamp: _clock(),
          direction: LogDirection.watchToApp,
          message: 'Пакет: $packet',
          detail: detail,
        ),
      ),
    );
  }

  // ------------------------------------------------------------ commands

  @override
  Future<void> send(WatchCommand command) async {
    if (_device == null || !_ready) {
      throw BleTransportException('Часы не подключены');
    }
    await _enqueue(() => _executeSafely(command));
  }

  @override
  Future<void> sendNotification(PushNotification notification) async {
    if (_device == null || !_ready) {
      throw BleTransportException('Часы не подключены');
    }
    final session = _session;
    try {
      await _enqueueReporting(() => _pushNotification(notification, session));
    } catch (error) {
      _log(
        LogDirection.system,
        'Уведомление «${notification.label}» не доставлено: '
        '${describeBleError(error)}',
      );
      rethrow;
    }
  }

  /// Отправка одного уведомления: кадр-событие `0x4D` — всегда и ровно один
  /// раз, затем текстовые кадры с паузой [_textFrameInterval], если они
  /// разрешены конфигурацией или режимом совместимости (см. [_pushSupport]).
  /// Подтверждения не ждутся ни для `0x4D` (входящий `0x4D`
  /// попадает в generic-ветку диспетчера и не используется,
  /// `m1/d.java:193`). Текстовые opcode 0x70–0x80 могут получить ответный
  /// кадр, но он журналируется как UnknownPacket и не меняет результат записи.
  /// Вся последовательность стоит
  /// в общей очереди и не перемешивается с другими командами.
  Future<void> _pushNotification(
    PushNotification notification,
    int session,
  ) async {
    // Уведомление могло пролежать в очереди через разрыв и reconnect:
    // в новую сессию его хвост отправлять нельзя.
    if (session != _session) return;
    final plan = PushDeliveryPlan.forNotification(
      notification,
      messagePush: _pushSupport.textEnabled,
    );
    await _writeFrame(
      plan.eventFrame,
      'Уведомление «${notification.label}»: событие 0x4D '
      '(appId ${notification.appId})',
    );
    if (!plan.textEnabled) {
      _log(
        LogDirection.appToWatch,
        'Уведомление «${notification.label}»: часы только со звуком '
        '(messagePush=false) — кадр 0x4D отправлен, текст не отправляется',
      );
      return;
    }
    final frames = plan.textFrames;
    for (var i = 0; i < frames.length; i++) {
      await Future<void>.delayed(_textFrameInterval);
      // Дисконнект отменяет недоставленный хвост сообщения.
      if (session != _session) return;
      await _writeFrame(
        frames[i],
        'Уведомление «${notification.label}»: кадр ${i + 1}/${frames.length}',
      );
    }
    _log(
      LogDirection.appToWatch,
      'Уведомление «${notification.label}» записано в канал: '
      '${frames.length} текстовых кадров',
    );
  }

  /// Как [_enqueue], но результат и ошибка действия пробрасываются
  /// вызывающему — для операций вне [WatchCommand], у которых нет
  /// события CommandCompleted. Сама очередь при этом не ломается.
  Future<void> _enqueueReporting(Future<void> Function() action) {
    final completer = Completer<void>();
    _queue = _queue.then((_) async {
      try {
        await action();
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final completer = Completer<void>();
    _queue = _queue.then((_) async {
      try {
        await action();
      } catch (_) {
        // Ошибки команд репортятся через CommandCompleted/TransportError;
        // очередь не должна ломаться, иначе следующие команды встанут.
      } finally {
        completer.complete();
      }
    });
    return completer.future;
  }

  Future<void> _executeSafely(WatchCommand command) async {
    try {
      await _execute(command);
    } catch (error) {
      _emit(
        CommandCompleted(
          command,
          success: false,
          message: describeBleError(error, fallback: 'Команда не выполнена'),
        ),
      );
    }
  }

  Future<void> _execute(WatchCommand command) async {
    switch (command) {
      case SyncTimeCommand(:final time):
        await _exchange(
          WatchCommands.setTime(time),
          accept: (p) => p is AckPacket && p.opcode == 0x01,
          description: command.description,
        );
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Время установлено на часах',
          ),
        );

      case SetAlarmCommand(:final alarm):
        final slot =
            resolveAlarmSlot(alarm.id, _alarmSlots) ??
            freeAlarmSlot(_alarmSlots);
        if (slot == null) {
          _emit(
            CommandCompleted(
              command,
              success: false,
              message:
                  'Все $kAlarmSlotCount слота будильников на часах заняты '
                  'включёнными — сначала отключите один из них',
            ),
          );
          return;
        }
        // У команды 0x23 нет ack в протоколе — подтверждением служит
        // обратное чтение 0x24 (`m1/e.java:21–28, 64–85`).
        await _writeFrame(
          WatchCommands.setAlarm(
            id: slot,
            weekMask: alarmWeekMask(alarm),
            hour: alarm.hour,
            minute: alarm.minute,
          ),
          command.description,
        );
        _alarmSlots[slot] = alarm;
        await _readAlarms();
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Будильник сохранён на часах',
          ),
        );

      case DeleteAlarmCommand(:final alarmId):
        final slot = resolveAlarmSlot(alarmId, _alarmSlots);
        if (slot == null) {
          _emit(
            CommandCompleted(
              command,
              success: false,
              message: 'Будильник не найден в памяти часов',
            ),
          );
          return;
        }
        // В протоколе нет команды удаления будильника — честно отключаем
        // существующий слот: бит включения снимается, время и дни недели
        // сохраняются (weekMask = 0 обнулил бы и дни).
        final known = _alarmSlots[slot];
        await _writeFrame(
          WatchCommands.setAlarm(
            id: slot,
            weekMask: known != null ? disabledAlarmWeekMask(known) : 0,
            hour: known?.hour ?? 0,
            minute: known?.minute ?? 0,
          ),
          command.description,
        );
        await _readAlarms();
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Будильник отключён (протокол не поддерживает удаление)',
          ),
        );

      case SetNotificationSettingsCommand(:final settings):
        final masks = notificationMasks(settings);
        await _writeFrame(
          WatchCommands.setNotificationSwitches(
            defaultMask: masks.defaultMask,
            extendMask: masks.extendMask,
            otherMask: masks.otherMask,
          ),
          command.description,
        );
        if (settings.vibration) {
          _log(
            LogDirection.system,
            'Вибрация не входит в кадр 0x60 — это настройка самих часов, '
            'приложением не изменяется',
          );
        }
        // Контрольное чтение 0x61 (ответ разбирается как UnknownPacket:
        // маски в b[1..3], `m1/d.java:1294–1297`).
        final readBack = await _exchange(
          WatchCommands.requestNotificationSwitches(),
          accept: (p) => p is UnknownPacket && p.opcode == 0x61,
          description: 'контрольное чтение уведомлений',
        );
        final frame = (readBack! as UnknownPacket).frame;
        if (frame[1] != masks.defaultMask) {
          _emit(
            CommandCompleted(
              command,
              success: false,
              message:
                  'Часы вернули другие маски уведомлений: '
                  '${frame[1]}/${frame[2]}/${frame[3]}',
            ),
          );
          return;
        }
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Настройки уведомлений применены',
          ),
        );

      case RequestWatchStatusCommand():
        await _requestBattery();
        await _requestTodaySummary();
        await _readAlarms();
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Состояние часов получено',
          ),
        );

      case RequestActivityHistoryCommand():
        await _requestActivityHistory();
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'История активности получена',
          ),
        );
    }
  }

  Future<void> _requestBattery() async {
    final packet = await _exchange(
      WatchCommands.requestBattery(),
      accept: (p) => p is BatteryPacket,
      description: 'запрос заряда батареи',
    );
    _logBattery(packet! as BatteryPacket);
  }

  void _logBattery(BatteryPacket packet) {
    _log(
      LogDirection.watchToApp,
      packet.isRequestEcho
          ? 'Заряд не предоставлен часами (эхо запроса)'
          : 'Заряд батареи: ${packet.percent}%',
    );
  }

  Future<SportSummary?> _requestSportSummary(
    int dayIndex,
    String description,
  ) async {
    final assembler = SumSportAssembler();
    SportSummary? summary;
    await _exchange(
      WatchCommands.requestSportSummary(dayIndex),
      accept: (packet) {
        if (packet is UnknownPacket && packet.opcode == 0x87) {
          return true;
        }
        if (packet is! SumSportPartPacket || packet.dayIndex != dayIndex) {
          return false;
        }
        summary = assembler.add(packet) ?? summary;
        return summary != null;
      },
      description: description,
    );
    return summary;
  }

  Future<void> _requestTodaySummary() async {
    final result = await _requestSportSummary(
      0,
      'запрос сводки активности за сегодня',
    );
    if (result == null) return;
    _lastData = watchDataFromSummary(
      result,
      heartRate: _lastData?.heartRate ?? 0,
      recordedAt: _clock(),
    );
    _emit(WatchDataUpdated(_lastData!));
  }

  Future<void> _requestActivityHistory() async {
    final today = _clock();
    final history = <ActivityDay>[];
    for (
      var dayIndex = 0;
      dayIndex < RequestActivityHistoryCommand.dayCount;
      dayIndex++
    ) {
      final summary = await _requestSportSummary(
        dayIndex,
        'запрос истории активности: день $dayIndex',
      );
      history.add(
        summary == null
            ? ActivityDay(
                date: DateTime(
                  today.year,
                  today.month,
                  today.day,
                ).subtract(Duration(days: dayIndex)),
                steps: 0,
                calories: 0,
              )
            : activityDayFromSummary(summary, today: today),
      );
      if (dayIndex == 0 && summary != null) {
        _lastData = watchDataFromSummary(
          summary,
          heartRate: _lastData?.heartRate ?? 0,
          recordedAt: _clock(),
        );
        _emit(WatchDataUpdated(_lastData!));
      }
    }
    _emit(ActivityHistoryReceived(history));
    _log(
      LogDirection.watchToApp,
      'История активности получена: ${history.length} дней',
    );
  }

  Future<void> _readAlarms() async {
    for (var index = 0; index < kAlarmSlotCount; index++) {
      final packet = await _exchange(
        WatchCommands.requestAlarm(index),
        accept: (p) => p is AlarmPacket,
        description: 'чтение будильника ${index + 1}',
      );
      final alarm = packet! as AlarmPacket;
      _alarmSlots[alarm.id + 1] = watchAlarmFromPacket(alarm);
    }
    _emit(
      WatchAlarmsReceived(<WatchAlarm>[
        for (var slot = 1; slot <= kAlarmSlotCount; slot++) ?_alarmSlots[slot],
      ]),
    );
  }

  // -------------------------------------------------------------- frames

  Future<void> _writeFrame(List<int> frame, String description) async {
    final characteristic = _writeChar;
    if (characteristic == null) {
      throw BleTransportException('Канал с часами не открыт');
    }
    _emit(
      LogEntryAdded(
        BleLogEntry(
          timestamp: _clock(),
          direction: LogDirection.appToWatch,
          message: description,
          detail: frameToHex(frame),
        ),
      ),
    );
    try {
      await characteristic.write(frame, withoutResponse: false);
    } catch (error) {
      if (isGatt133Error(error)) {
        _handleLinkLoss('Связь с часами потеряна (GATT 133)');
      }
      rethrow;
    }
  }

  /// Запись кадра с ожиданием подходящего ответа; до [_maxAttempts]
  /// попыток с паузой [_ackTimeout] — ретрай-политика оригинала
  /// (`session.md` §8).
  Future<IncomingPacket?> _exchange(
    List<int> frame, {
    required bool Function(IncomingPacket packet) accept,
    required String description,
  }) async {
    Object? lastError;
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      IncomingPacket? matched;
      final waiter = _PacketWaiter((packet) {
        if (!accept(packet)) return false;
        matched = packet;
        return true;
      });
      _waiters.add(waiter);
      try {
        await _writeFrame(frame, description);
        await waiter.done.future.timeout(_ackTimeout);
        if (matched == null) {
          throw BleTransportException(
            'Соединение закрыто во время ожидания ответа',
          );
        }
        return matched;
      } on TimeoutException {
        lastError = TimeoutException('Часы не ответили на «$description»');
        if (attempt < _maxAttempts) {
          _log(
            LogDirection.system,
            'Нет ответа на «$description», повтор $attempt из $_maxAttempts',
          );
        }
      } finally {
        _waiters.remove(waiter);
      }
    }
    throw lastError ?? TimeoutException('Часы не ответили на «$description»');
  }

  // -------------------------------------------------------------- helpers

  static bool _uuidIs(Guid uuid, Guid expected) =>
      uuid.toString().toLowerCase() == expected.toString().toLowerCase();

  void _log(LogDirection direction, String message) {
    _emit(
      LogEntryAdded(
        BleLogEntry(
          timestamp: _clock(),
          direction: direction,
          message: message,
        ),
      ),
    );
  }

  void _emit(BleEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Future<void> dispose() async {
    _autoReconnect = false;
    _userDisconnect = true;
    _lastDevice = null;
    _connectGeneration++;
    _reconnects.cancel();
    await stopScan();
    await _teardown();
    await _connectionService?.onWatchDisconnected();
    await _events.close();
  }
}
