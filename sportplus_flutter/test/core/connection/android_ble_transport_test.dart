import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/connection/watch_connection_backend.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/models/push_notification.dart';
import 'package:sportplus/core/models/watch_alarm.dart';
import 'package:sportplus/core/models/watch_device.dart';
import 'package:sportplus/core/protocol/frame.dart';
import 'package:sportplus/core/transport/android_ble_transport.dart';
import 'package:sportplus/core/transport/ble_event.dart';

class _FakeBackend implements WatchConnectionBackend {
  final _events = StreamController<Map<String, Object?>>.broadcast();
  final writtenFrames = <List<int>>[];
  final notifications = <PushNotification>[];
  final connectCalls = <WatchDevice>[];
  final oneTimeAlarms = <int, int>{};
  final scheduledAlarms = <int>[];
  final cancelledAlarms = <int>[];
  var notificationSwitches = <int>[0, 0, 0];
  var disconnectCalls = 0;
  var disposeCalls = 0;
  Map<String, Object?> snapshot = const {
    'type': 'connectionState',
    'state': 'disconnected',
  };

  @override
  Stream<Map<String, Object?>> get events => _events.stream;

  @override
  Future<Map<String, Object?>> getState() async => snapshot;

  void emit(Map<String, Object?> event) {
    if (event['type'] == 'connectionState') snapshot = event;
    _events.add(event);
  }

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<void> connect(WatchDevice device) async {
    connectCalls.add(device);
    emit({
      'type': 'connectionState',
      'state': 'connected',
      'device': {'id': device.id, 'name': device.name},
    });
  }

  @override
  Future<void> disconnect() async => disconnectCalls++;

  @override
  Future<void> writeFrame(List<int> frame) async {
    writtenFrames.add(frame);
    if (frame[0] == 0x60) {
      notificationSwitches = [frame[1], frame[2], frame[3]];
    }
    final response = switch (frame[0]) {
      0x07 => buildFrame(0x87),
      0x24 => buildFrame(0x24, [frame[1]]),
      0x61 => buildFrame(0x61, notificationSwitches),
      _ => List<int>.from(frame),
    };
    scheduleMicrotask(() => emit({'type': 'rx', 'data': response}));
  }

  @override
  Future<void> sendNotification(PushNotification notification) async {
    notifications.add(notification);
  }

  @override
  Future<Map<int, int>> getOneTimeAlarms() async => Map.of(oneTimeAlarms);

  @override
  Future<void> scheduleOneTimeAlarm({
    required int slot,
    required DateTime triggerAt,
    required List<int> disableFrame,
  }) async {
    oneTimeAlarms[slot] = triggerAt.millisecondsSinceEpoch;
    scheduledAlarms.add(slot);
  }

  @override
  Future<void> cancelOneTimeAlarm(int slot) async {
    oneTimeAlarms.remove(slot);
    cancelledAlarms.add(slot);
  }

  @override
  Future<void> dispose() async => disposeCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const device = WatchDevice(id: 'AA:BB', name: 'XWatch');
  late _FakeBackend backend;
  late AndroidBleTransport transport;
  late List<BleEvent> events;
  late StreamSubscription<BleEvent> subscription;

  setUp(() {
    backend = _FakeBackend();
    transport = AndroidBleTransport(backend: backend);
    events = <BleEvent>[];
    subscription = transport.events.listen(events.add);
  });

  tearDown(() async {
    await subscription.cancel();
    await transport.dispose();
    await pumpEventQueue();
  });

  test('новый Dart-клиент восстанавливает connected snapshot', () async {
    backend.snapshot = const {
      'type': 'connectionState',
      'state': 'connected',
      'device': {'id': 'AA:BB', 'name': 'XWatch'},
    };
    transport.dispose();
    transport = AndroidBleTransport(backend: backend);
    subscription = transport.events.listen(events.add);

    await pumpEventQueue();

    expect(events.whereType<WatchConnected>().single.device, device);
  });

  test(
    'повторное подтверждение уже активного GATT завершает connect',
    () async {
      backend.emit({
        'type': 'connectionState',
        'state': 'connected',
        'device': {'id': device.id, 'name': device.name},
      });
      await pumpEventQueue();
      final initialCount = events.whereType<WatchConnected>().length;

      await transport.connect(device);
      await pumpEventQueue();

      expect(events.whereType<WatchConnected>().length, initialCount + 1);
    },
  );

  test('dispose отписывает UI, но не отключает нативный сервис', () async {
    await transport.dispose();
    await pumpEventQueue();

    expect(backend.disconnectCalls, 0);
    expect(backend.disposeCalls, 1);
  });

  test('явный disconnect делегируется нативному сервису', () async {
    await transport.disconnect();

    expect(backend.disconnectCalls, 1);
  });

  test('reconnecting превращается в событие ожидания связи', () async {
    backend.emit({
      'type': 'connectionState',
      'state': 'reconnecting',
      'device': {'id': device.id, 'name': device.name},
      'reason': 'GATT 133',
    });
    await pumpEventQueue();

    final event = events.whereType<WatchDisconnected>().single;
    expect(event.reconnectScheduled, isTrue);
    expect(event.reason, 'GATT 133');
  });

  test('команды используют нативную запись и Dart parser', () async {
    backend.emit({
      'type': 'connectionState',
      'state': 'connected',
      'device': {'id': device.id, 'name': device.name},
    });
    await pumpEventQueue();

    await transport.send(SyncTimeCommand(DateTime(2026, 12, 7, 8, 30)));
    await pumpEventQueue();

    expect(backend.writtenFrames.any((frame) => frame[0] == 0x01), isTrue);
    expect(
      events.whereType<CommandCompleted>().any(
        (event) => event.command is SyncTimeCommand && event.success,
      ),
      isTrue,
    );
  });

  test('Telegram записывает и проверяет маску WeChat', () async {
    backend.emit({
      'type': 'connectionState',
      'state': 'connected',
      'device': {'id': device.id, 'name': device.name},
    });
    await pumpEventQueue();

    await transport.send(
      const SetNotificationSettingsCommand(
        NotificationSettings(
          enabled: true,
          incomingCalls: false,
          sms: false,
          messengers: true,
          otherApps: true,
          vibration: true,
          enabledAppIds: {13},
        ),
      ),
    );
    await pumpEventQueue();

    final frame = backend.writtenFrames.singleWhere(
      (frame) => frame[0] == 0x60,
    );
    expect([frame[1], frame[2], frame[3]], [0x08, 0, 0]);
    expect(
      events.whereType<CommandCompleted>().any(
        (event) =>
            event.command is SetNotificationSettingsCommand && event.success,
      ),
      isTrue,
    );
  });

  test(
    'однократный будильник сохраняет нативное отключение после даты',
    () async {
      backend.emit({
        'type': 'connectionState',
        'state': 'connected',
        'device': {'id': device.id, 'name': device.name},
      });
      await pumpEventQueue();
      final triggerAt = DateTime(2026, 12, 8, 7, 30);

      await transport.send(
        SetAlarmCommand(
          WatchAlarm(
            id: 'alarm-new',
            hour: 7,
            minute: 30,
            enabled: true,
            weekdays: {triggerAt.weekday},
            oneTimeAt: triggerAt,
          ),
        ),
      );

      expect(backend.scheduledAlarms, [1]);
      expect(backend.oneTimeAlarms[1], triggerAt.millisecondsSinceEpoch);
    },
  );

  test('diagnostic push отправляется нативному backend', () async {
    backend.emit({
      'type': 'connectionState',
      'state': 'connected',
      'device': {'id': device.id, 'name': device.name},
    });
    await pumpEventQueue();
    final notification = PushNotification(
      appId: 16,
      title: 'Sports+',
      body: 'Test',
    );

    await transport.sendNotification(notification);

    expect(backend.notifications, [notification]);
  });
}
