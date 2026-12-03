import 'dart:async';
import 'dart:math';

import '../commands/watch_command.dart';
import '../formatting.dart';
import '../models/activity_day.dart';
import '../models/ble_log_entry.dart';
import '../models/push_notification.dart';
import '../models/watch_data.dart';
import '../models/watch_device.dart';
import 'ble_event.dart';
import 'ble_transport.dart';

const List<WatchDevice> _mockDevices = [
  WatchDevice(id: 'mock-skmei-01', name: 'Skmei Sports+ (демо)', rssi: -56),
  WatchDevice(id: 'mock-skmei-02', name: 'Skmei Sports+ 2 (демо)', rssi: -79),
];

/// Имитация BLE-обмена для разработки UI без часов.
///
/// Транспорт не знает UUID сервисов и не кодирует пакеты: он лишь
/// воспроизводит последовательность событий реального канала.
class MockBleTransport implements BleTransport {
  MockBleTransport({
    this.scanDelay = const Duration(milliseconds: 600),
    this.connectDelay = const Duration(milliseconds: 450),
    this.scanDuration = const Duration(seconds: 6),
    this.dataInterval = const Duration(seconds: 2),
    this.commandDelay = const Duration(milliseconds: 300),
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random(7);

  final Duration scanDelay;
  final Duration connectDelay;
  final Duration scanDuration;
  final Duration dataInterval;
  final Duration commandDelay;

  final DateTime Function() _clock;
  final Random _random;
  final StreamController<BleEvent> _events =
      StreamController<BleEvent>.broadcast();
  final Set<Timer> _commandTimers = <Timer>{};

  Timer? _scanDeviceTimer;
  Timer? _scanStopTimer;
  Timer? _connectTimer;
  Timer? _dataTimer;
  WatchDevice? _connectedDevice;
  WatchData? _data;
  List<ActivityDay>? _activityHistory;
  bool _scanning = false;
  bool _connecting = false;
  int _dataTick = 0;

  @override
  Stream<BleEvent> get events => _events.stream;

  @override
  bool get isMock => true;

  @override
  Future<void> startScan() async {
    _cancelScan();
    _scanning = true;
    _emit(const ScanStateChanged(true));
    _log(
      LogDirection.system,
      'Запущено сканирование (mock): реальные BLE-устройства не опрашиваются',
    );
    _scanDeviceTimer = Timer(scanDelay, () {
      for (final device in _mockDevices) {
        _emit(DeviceFound(device));
      }
      _log(
        LogDirection.system,
        'Найдены демо-устройства: ${_mockDevices.length}',
      );
    });
    _scanStopTimer = Timer(scanDuration, () {
      _scanning = false;
      _log(LogDirection.system, 'Сканирование завершено (mock)');
      _emit(const ScanStateChanged(false));
    });
  }

  @override
  Future<void> stopScan() async {
    if (!_scanning) return;
    _cancelScan();
    _log(LogDirection.system, 'Сканирование остановлено (mock)');
    _emit(const ScanStateChanged(false));
  }

  @override
  Future<void> connect(WatchDevice device) async {
    if (_connectedDevice != null) {
      await disconnect();
    }
    _cancelScan();
    _connecting = true;
    _log(LogDirection.system, 'Подключение к «${device.name}» (mock)…');
    _connectTimer = Timer(connectDelay, () {
      _connecting = false;
      _connectedDevice = device;
      _emit(WatchConnected(device));
      _log(
        LogDirection.watchToApp,
        'Соединение установлено, канал обмена готов (mock)',
      );
      _data = _initialData();
      _emit(WatchDataUpdated(_data!));
      _activityHistory = _initialHistory(_data!);
      _emit(ActivityHistoryReceived(_activityHistory!));
      _dataTick = 0;
      _dataTimer = Timer.periodic(dataInterval, (_) => _pushActivity());
    });
  }

  @override
  Future<void> disconnect() async {
    final wasConnected = _connectedDevice != null;
    final wasConnecting = _connecting;
    if (!wasConnected && !wasConnecting) return;
    _connectTimer?.cancel();
    _connectTimer = null;
    _dataTimer?.cancel();
    _dataTimer = null;
    _connecting = false;
    _connectedDevice = null;
    _cancelCommands();
    if (wasConnected) {
      _log(LogDirection.system, 'Соединение закрыто приложением (mock)');
    }
    _emit(
      WatchDisconnected(
        reason: wasConnected
            ? 'Отключено пользователем'
            : 'Подключение отменено',
      ),
    );
  }

  @override
  Future<void> send(WatchCommand command) async {
    if (_connectedDevice == null) {
      throw StateError('Часы не подключены');
    }
    _log(LogDirection.appToWatch, command.description);
    late final Timer timer;
    timer = Timer(commandDelay, () {
      _commandTimers.remove(timer);
      if (_connectedDevice == null) return;
      _acknowledge(command);
    });
    _commandTimers.add(timer);
  }

  @override
  Future<void> sendNotification(PushNotification notification) async {
    if (_connectedDevice == null) {
      throw StateError('Часы не подключены');
    }
    _log(
      LogDirection.appToWatch,
      'Уведомление (appId ${notification.appId}) «${notification.label}» — '
      'демо-режим: реальная отправка на часы не выполняется',
    );
    await Future<void>.delayed(commandDelay);
    if (_connectedDevice == null) return;
    _log(
      LogDirection.watchToApp,
      'Демо-часы «приняли» бы уведомление «${notification.label}» (mock)',
    );
  }

  @override
  Future<void> dispose() async {
    _cancelScan();
    _connectTimer?.cancel();
    _dataTimer?.cancel();
    _cancelCommands();
    _connectedDevice = null;
    await _events.close();
  }

  void _acknowledge(WatchCommand command) {
    switch (command) {
      case SyncTimeCommand(:final time):
        _log(
          LogDirection.watchToApp,
          'Время установлено: ${formatDateTime(time)}',
        );
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Время установлено',
          ),
        );
      case SetAlarmCommand(:final alarm):
        final label = formatHourMinute(alarm.hour, alarm.minute);
        _log(
          LogDirection.watchToApp,
          'Будильник $label сохранён в памяти часов',
        );
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Будильник сохранён',
          ),
        );
      case DeleteAlarmCommand():
        _log(
          LogDirection.watchToApp,
          'Будильник отключён, слот сохранён (протокол не удаляет слоты)',
        );
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Будильник отключён',
          ),
        );
      case SetNotificationSettingsCommand():
        _log(LogDirection.watchToApp, 'Настройки уведомлений приняты часами');
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Настройки уведомлений применены',
          ),
        );
      case RequestWatchStatusCommand():
        final data = _data;
        if (data != null) {
          _emit(WatchDataUpdated(data));
        }
        _log(LogDirection.watchToApp, 'Состояние часов передано приложению');
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'Состояние получено',
          ),
        );
      case RequestActivityHistoryCommand():
        final history = _activityHistory;
        if (history != null) {
          _emit(ActivityHistoryReceived(history));
        }
        _log(LogDirection.watchToApp, 'История активности передана приложению');
        _emit(
          CommandCompleted(
            command,
            success: true,
            message: 'История активности получена',
          ),
        );
    }
  }

  WatchData _initialData() {
    final steps = 4200 + _random.nextInt(1200);
    return WatchData(
      steps: steps,
      calories: (steps * 0.041).round(),
      distanceMeters: steps * 0.72,
      heartRate: 72 + _random.nextInt(10),
      recordedAt: _clock(),
    );
  }

  List<ActivityDay> _initialHistory(WatchData current) {
    final now = _clock();
    final firstDate = DateTime(now.year, now.month, now.day).subtract(
      const Duration(days: RequestActivityHistoryCommand.dayCount - 1),
    );
    final history = <ActivityDay>[];
    for (
      var index = 0;
      index < RequestActivityHistoryCommand.dayCount;
      index++
    ) {
      final isToday = index == RequestActivityHistoryCommand.dayCount - 1;
      final steps = isToday
          ? current.steps
          : 3200 + ((index * 1703 + _random.nextInt(1600)) % 9200);
      history.add(
        ActivityDay(
          date: firstDate.add(Duration(days: index)),
          steps: steps,
          calories: isToday ? current.calories : (steps * 0.041).round(),
        ),
      );
    }
    return history;
  }

  void _pushActivity() {
    final previous = _data;
    if (previous == null || _connectedDevice == null) return;
    final addedSteps = 8 + _random.nextInt(36);
    final steps = previous.steps + addedSteps;
    _data = WatchData(
      steps: steps,
      calories: (steps * 0.041).round(),
      distanceMeters: previous.distanceMeters + addedSteps * 0.72,
      heartRate: 68 + _random.nextInt(28),
      recordedAt: _clock(),
    );
    _emit(WatchDataUpdated(_data!));
    final history = _activityHistory;
    if (history != null && history.isNotEmpty) {
      history[history.length - 1] = ActivityDay(
        date: history.last.date,
        steps: steps,
        calories: _data!.calories,
      );
    }
    _dataTick++;
    if (_dataTick % 5 == 0) {
      _log(
        LogDirection.watchToApp,
        'Пакет активности: $steps шагов, пульс ${_data!.heartRate} уд/мин',
      );
    }
  }

  void _cancelScan() {
    _scanDeviceTimer?.cancel();
    _scanDeviceTimer = null;
    _scanStopTimer?.cancel();
    _scanStopTimer = null;
    _scanning = false;
  }

  void _cancelCommands() {
    for (final timer in _commandTimers) {
      timer.cancel();
    }
    _commandTimers.clear();
  }

  void _log(LogDirection direction, String message) {
    _emit(
      LogEntryAdded(
        BleLogEntry(
          timestamp: _clock(),
          direction: direction,
          message: message,
          detail: 'mock',
        ),
      ),
    );
  }

  void _emit(BleEvent event) {
    if (!_events.isClosed) _events.add(event);
  }
}
