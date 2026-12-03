import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/models/watch_device.dart';
import 'package:sportplus/core/permissions/bluetooth_permissions.dart';

import '../helpers/test_fakes.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.delay, this.callback);

  final Duration delay;
  final void Function() callback;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;

  void fire({bool ignoreCancel = false}) {
    if (!_active && !ignoreCancel) return;
    _active = false;
    _tick++;
    callback();
  }
}

class _FakeTimerFactory {
  final timers = <_FakeTimer>[];

  Timer call(Duration delay, void Function() callback) {
    final timer = _FakeTimer(delay, callback);
    timers.add(timer);
    return timer;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeTimerFactory timers;
  late List<AppController> controllers;

  setUp(() {
    timers = _FakeTimerFactory();
    controllers = <AppController>[];
  });

  tearDown(() {
    for (final controller in controllers) {
      controller.dispose();
    }
  });

  AppController buildController({
    required FakeTransport transport,
    required AppStateStore store,
    BluetoothPermissions? permissions,
  }) {
    final controller = AppController(
      transport: transport,
      appStateStore: store,
      bluetoothPermissions: permissions,
      autoConnectTimerFactory: timers.call,
    );
    controllers.add(controller);
    return controller;
  }

  test('после восстановления часы подключаются без нажатия', () async {
    final transport = FakeTransport();
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(transport: transport, store: store);

    await controller.initialize();
    await pumpEventQueue();

    expect(transport.connectCalls, 1);
    expect(controller.isConnected, isTrue);
    expect(controller.connectedDevice, FakeTransport.device);
    expect(timers.timers, isEmpty);
  });

  test('без сохранённых часов автоподключение не запускается', () async {
    final transport = FakeTransport();
    final controller = buildController(
      transport: transport,
      store: FakeAppStateStore(),
    );

    await controller.initialize();
    await pumpEventQueue();

    expect(transport.connectCalls, 0);
    expect(controller.isConnected, isFalse);
    expect(timers.timers, isEmpty);
  });

  test('временная ошибка повторяется через секунду', () async {
    final transport = FakeTransport()..connectError = StateError('timeout');
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(transport: transport, store: store);

    await controller.initialize();
    await pumpEventQueue();

    expect(transport.connectCalls, 1);
    expect(controller.isConnected, isFalse);
    expect(timers.timers.single.delay, const Duration(seconds: 1));

    transport.connectError = null;
    timers.timers.single.fire();
    await pumpEventQueue();

    expect(transport.connectCalls, 2);
    expect(controller.isConnected, isTrue);
    expect(timers.timers.last.isActive, isFalse);
  });

  test('отказ в разрешении не запускает повторные запросы', () async {
    final gateway = FakePermissionsGateway();
    final transport = FakeTransport();
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(
      transport: transport,
      store: store,
      permissions: BluetoothPermissions(gateway: gateway),
    );

    await controller.initialize();
    await pumpEventQueue();

    expect(gateway.requested, [
      [Permission.bluetoothConnect],
    ]);
    expect(transport.connectCalls, 0);
    expect(controller.lastError, contains('Нет разрешения Bluetooth'));
    expect(timers.timers, isEmpty);
  });

  test('явное отключение отменяет ожидающий повтор', () async {
    final transport = FakeTransport()..connectError = StateError('timeout');
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(transport: transport, store: store);
    await controller.initialize();
    await pumpEventQueue();
    final pending = timers.timers.single;

    await controller.disconnect();
    pending.fire(ignoreCancel: true);
    await pumpEventQueue();

    expect(pending.isActive, isFalse);
    expect(transport.connectCalls, 1);
    expect(controller.lastDevice, isNull);
  });

  test('ручное подключение заменяет автоматический цикл', () async {
    final transport = FakeTransport()..connectError = StateError('timeout');
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(transport: transport, store: store);
    await controller.initialize();
    await pumpEventQueue();
    final pending = timers.timers.single;
    const otherDevice = WatchDevice(id: 'watch-2', name: 'Другие часы');

    transport.connectError = null;
    await controller.connect(otherDevice);
    pending.fire(ignoreCancel: true);
    await pumpEventQueue();

    expect(transport.connectCalls, 2);
    expect(controller.connectedDevice, otherDevice);
    expect(pending.isActive, isFalse);
  });
}
