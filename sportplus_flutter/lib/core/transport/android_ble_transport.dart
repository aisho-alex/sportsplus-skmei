library;

import 'dart:async';

import '../commands/watch_command.dart';
import '../connection/watch_connection_backend.dart';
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
import 'watch_mapping.dart';

class _PacketWaiter {
  _PacketWaiter(this.match);

  final bool Function(IncomingPacket packet) match;
  final Completer<void> done = Completer<void>();
}

class AndroidBleTransport implements BleTransport {
  factory AndroidBleTransport({
    DateTime Function()? clock,
    WatchConnectionBackend? backend,
    NotificationPermissions? notificationPermissions,
  }) => AndroidBleTransport._(
    clock ?? DateTime.now,
    backend ?? AndroidWatchConnectionBackend(),
    notificationPermissions,
  );

  AndroidBleTransport._(
    this._clock,
    this._backend,
    this._notificationPermissions,
  ) {
    _backendSubscription = _backend.events.listen(
      _onBackendEvent,
      onError: (Object error) => _emit(
        TransportError(describeBleError(error, fallback: 'Ошибка BLE-моста')),
      ),
    );
    _events.onListen = () => unawaited(_restoreNativeState());
  }

  static const Duration _ackTimeout = Duration(seconds: 3);
  static const int _maxAttempts = 3;

  final DateTime Function() _clock;
  final WatchConnectionBackend _backend;
  final NotificationPermissions? _notificationPermissions;
  late final StreamSubscription<Map<String, Object?>> _backendSubscription;
  final StreamController<BleEvent> _events =
      StreamController<BleEvent>.broadcast();
  final ProtocolParser _parser = ProtocolParser();
  final Map<int, WatchAlarm> _alarmSlots = <int, WatchAlarm>{};
  final Map<int, DateTime> _oneTimeAlarms = <int, DateTime>{};
  final List<_PacketWaiter> _waiters = <_PacketWaiter>[];

  Future<void> _queue = Future<void>.value();
  WatchDevice? _lastDevice;
  WatchData? _lastData;
  bool _ready = false;
  bool _disposed = false;
  String _nativeState = 'disconnected';
  int _connectionRevision = 0;

  @override
  Stream<BleEvent> get events => _events.stream;

  @override
  bool get isMock => false;

  Future<void> _restoreNativeState() async {
    final revision = _connectionRevision;
    try {
      final state = await _backend.getState();
      if (!_disposed && revision == _connectionRevision) {
        _onBackendEvent(state);
      }
    } catch (error) {
      if (!_disposed) {
        _emit(
          LogEntryAdded(
            BleLogEntry(
              timestamp: _clock(),
              direction: LogDirection.system,
              message: 'Не удалось восстановить состояние BLE-сервиса: $error',
            ),
          ),
        );
      }
    }
  }

  void _onBackendEvent(Map<String, Object?> event) {
    switch (event['type']) {
      case 'deviceFound':
        final device = _deviceFromMap(event['device']);
        if (device != null) _emit(DeviceFound(device));
      case 'scanState':
        _emit(ScanStateChanged(event['isScanning'] == true));
      case 'rx':
        final data = event['data'];
        if (data is List<int>) {
          _onRx(data);
        } else if (data is List) {
          _onRx(data.cast<int>());
        }
      case 'connectionState':
        _connectionRevision++;
        _onConnectionState(event);
      case 'oneTimeAlarmChanged':
        if (_ready) unawaited(_enqueue(_readAlarms));
      case 'error':
        _emit(
          TransportError(event['message'] as String? ?? 'Ошибка Bluetooth'),
        );
    }
  }

  void _onConnectionState(Map<String, Object?> event) {
    final state = event['state'] as String? ?? 'disconnected';
    final device = _deviceFromMap(event['device']) ?? _lastDevice;
    final reason = event['reason'] as String?;
    if (state == _nativeState) return;
    final wasReady = _ready;
    _nativeState = state;

    switch (state) {
      case 'connected':
        if (device == null) return;
        _lastDevice = device;
        _ready = true;
        _log(LogDirection.watchToApp, 'Канал обмена с часами готов');
        _emit(WatchConnected(device));
        unawaited(_enqueue(_postConnectRefresh));
      case 'reconnecting':
        if (device != null) _lastDevice = device;
        _dropReady();
        if (wasReady || _lastDevice != null) {
          _emit(
            WatchDisconnected(
              reason: reason ?? 'Переподключение к часам',
              reconnectScheduled: true,
            ),
          );
        }
      case 'disconnected':
        _dropReady();
        _emit(WatchDisconnected(reason: reason));
      case 'connecting':
        if (wasReady) _dropReady();
    }
  }

  WatchDevice? _deviceFromMap(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final name = value['name'];
    final rssi = value['rssi'];
    if (id is! String || name is! String) return null;
    return WatchDevice(id: id, name: name, rssi: rssi is int ? rssi : null);
  }

  void _dropReady() {
    _ready = false;
    _alarmSlots.clear();
    _lastData = null;
    _parser.reset();
    _failWaiters();
  }

  @override
  Future<void> startScan() async {
    try {
      await _backend.startScan();
    } catch (error) {
      throw BleTransportException(
        describeBleError(error, fallback: 'Не удалось запустить сканирование'),
      );
    }
  }

  @override
  Future<void> stopScan() => _backend.stopScan();

  @override
  Future<void> connect(WatchDevice device) async {
    _lastDevice = device;
    _ready = false;
    _nativeState = 'connecting';
    try {
      await _notificationPermissions?.ensurePostNotificationsPermission();
    } catch (error) {
      _log(LogDirection.system, 'Не удалось запросить уведомления: $error');
    }
    try {
      await _backend.connect(device);
    } catch (error) {
      throw BleTransportException(
        describeBleError(error, fallback: 'Не удалось подключиться'),
      );
    }
  }

  @override
  Future<void> disconnect() async {
    _lastDevice = null;
    _dropReady();
    _nativeState = 'disconnected';
    await _backend.disconnect();
  }

  @override
  Future<void> send(WatchCommand command) async {
    if (!_ready) throw BleTransportException('Часы не подключены');
    await _enqueue(() => _executeSafely(command));
  }

  @override
  Future<void> sendNotification(PushNotification notification) async {
    if (!_ready) throw BleTransportException('Часы не подключены');
    try {
      await _backend.sendNotification(notification);
    } catch (error) {
      _log(
        LogDirection.system,
        'Уведомление «${notification.label}» не доставлено: '
        '${describeBleError(error)}',
      );
      rethrow;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _ready = false;
    _failWaiters();
    await _backendSubscription.cancel();
    await _backend.dispose();
    await _events.close();
  }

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
      case InvalidPacket():
        _log(LogDirection.system, 'Отброшен повреждённый кадр: $packet');
      default:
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

  Future<void> _enqueue(Future<void> Function() action) {
    final completer = Completer<void>();
    _queue = _queue.then((_) async {
      try {
        await action();
      } catch (_) {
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
        await _writeFrame(
          WatchCommands.setAlarm(
            id: slot,
            weekMask: alarmWeekMask(alarm),
            hour: alarm.hour,
            minute: alarm.minute,
          ),
          command.description,
        );
        final oneTimeAt = alarm.oneTimeAt;
        if (alarm.enabled && oneTimeAt != null) {
          final disableFrame = WatchCommands.setAlarm(
            id: slot,
            weekMask: disabledAlarmWeekMask(alarm),
            hour: alarm.hour,
            minute: alarm.minute,
          );
          await _backend.scheduleOneTimeAlarm(
            slot: slot,
            triggerAt: oneTimeAt,
            disableFrame: disableFrame,
          );
          _oneTimeAlarms[slot] = oneTimeAt;
        } else {
          await _backend.cancelOneTimeAlarm(slot);
          _oneTimeAlarms.remove(slot);
        }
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
        await _backend.cancelOneTimeAlarm(slot);
        _oneTimeAlarms.remove(slot);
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
        final readBack = await _exchange(
          WatchCommands.requestNotificationSwitches(),
          accept: (p) => p is UnknownPacket && p.opcode == 0x61,
          description: 'контрольное чтение уведомлений',
        );
        final frame = (readBack! as UnknownPacket).frame;
        if (frame[1] != masks.defaultMask ||
            frame[2] != masks.extendMask ||
            frame[3] != masks.otherMask) {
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
        if (packet is UnknownPacket && packet.opcode == 0x87) return true;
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
    final oneTimeAlarms = await _backend.getOneTimeAlarms();
    _oneTimeAlarms
      ..clear()
      ..addEntries(
        oneTimeAlarms.entries.map(
          (entry) => MapEntry(
            entry.key,
            DateTime.fromMillisecondsSinceEpoch(entry.value),
          ),
        ),
      );
    for (var index = 0; index < kAlarmSlotCount; index++) {
      final packet = await _exchange(
        WatchCommands.requestAlarm(index),
        accept: (p) => p is AlarmPacket,
        description: 'чтение будильника ${index + 1}',
      );
      final alarm = packet! as AlarmPacket;
      final slot = alarm.id + 1;
      final oneTimeAt = _oneTimeAlarms[slot];
      final matchesSchedule =
          oneTimeAt != null &&
          oneTimeAt.hour == alarm.hour &&
          oneTimeAt.minute == alarm.minute &&
          alarm.weekMask & (1 << (oneTimeAt.weekday - 1)) != 0;
      _alarmSlots[slot] = watchAlarmFromPacket(
        alarm,
        oneTimeAt: matchesSchedule ? oneTimeAt : null,
      );
    }
    _emit(
      WatchAlarmsReceived(<WatchAlarm>[
        for (var slot = 1; slot <= kAlarmSlotCount; slot++) ?_alarmSlots[slot],
      ]),
    );
  }

  Future<void> _writeFrame(List<int> frame, String description) async {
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
      await _backend.writeFrame(frame);
    } catch (error) {
      throw BleTransportException(describeBleError(error));
    }
  }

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
}
