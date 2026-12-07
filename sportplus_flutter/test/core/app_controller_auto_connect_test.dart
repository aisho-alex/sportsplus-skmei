import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/permissions/bluetooth_permissions.dart';

import '../helpers/test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<AppController> controllers;

  setUp(() => controllers = <AppController>[]);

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
  });

  test(
    'временная ошибка не создаёт второй Dart-цикл переподключения',
    () async {
      final transport = FakeTransport()..connectError = StateError('timeout');
      final store = FakeAppStateStore()
        ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
      final controller = buildController(transport: transport, store: store);

      await controller.initialize();
      await pumpEventQueue();

      expect(transport.connectCalls, 1);
      expect(controller.isConnected, isFalse);
      expect(controller.lastError, contains('Не удалось подключиться'));
    },
  );

  test('отказ в разрешении не запускает обращение к транспорту', () async {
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
  });

  test('явное отключение очищает сохранённое устройство', () async {
    final transport = FakeTransport();
    final store = FakeAppStateStore()
      ..saved = const AppStateSnapshot(lastDevice: FakeTransport.device);
    final controller = buildController(transport: transport, store: store);
    await controller.initialize();
    await pumpEventQueue();

    await controller.disconnect();
    await pumpEventQueue();

    expect(transport.connectCalls, 1);
    expect(controller.lastDevice, isNull);
    expect(controller.isConnected, isFalse);
  });
}
