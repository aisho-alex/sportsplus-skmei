import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/permissions/bluetooth_permissions.dart';

import '../helpers/test_fakes.dart';

void main() {
  late FakeTransport transport;
  late FakePermissionsGateway gateway;
  late AppController controller;

  setUp(() => transport = FakeTransport());

  AppController buildController() {
    return AppController(
      transport: transport,
      bluetoothPermissions: BluetoothPermissions(gateway: gateway),
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
  }

  tearDown(() => controller.dispose());

  group('startScan', () {
    test('granted: запускает сканирование через транспорт', () async {
      gateway = FakePermissionsGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.granted,
          Permission.bluetoothConnect: PermissionStatus.granted,
        },
      );
      controller = buildController();

      await controller.startScan();

      expect(gateway.requested, [
        [Permission.bluetoothScan, Permission.bluetoothConnect],
      ]);
      expect(transport.startScanCalls, 1);
      expect(controller.isScanning, isTrue);
      expect(controller.lastError, isNull);
    });

    test('denied: состояние не меняется, транспорт не вызывается', () async {
      gateway = FakePermissionsGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.denied,
          Permission.bluetoothConnect: PermissionStatus.granted,
        },
      );
      controller = buildController();

      await controller.startScan();

      expect(transport.startScanCalls, 0);
      expect(controller.linkState, WatchLinkState.disconnected);
      expect(controller.lastError, contains('Нет разрешения Bluetooth'));
      expect(controller.bluetoothSettingsRequired, isFalse);
    });

    test('без CONNECT поиск не запускается даже при выданном SCAN', () async {
      gateway = FakePermissionsGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.granted,
          Permission.bluetoothConnect: PermissionStatus.denied,
        },
      );
      controller = buildController();

      await controller.startScan();

      expect(transport.startScanCalls, 0);
      expect(controller.linkState, WatchLinkState.disconnected);
      expect(controller.lastError, contains('Нет разрешения Bluetooth'));
    });

    test(
      'permanentlyDenied: ведёт в настройки, транспорт не вызывается',
      () async {
        gateway = FakePermissionsGateway(
          statuses: {
            Permission.bluetoothScan: PermissionStatus.permanentlyDenied,
            Permission.bluetoothConnect: PermissionStatus.granted,
          },
        );
        controller = buildController();

        await controller.startScan();

        expect(transport.startScanCalls, 0);
        expect(controller.linkState, WatchLinkState.disconnected);
        expect(controller.lastError, contains('настройк'));
        expect(controller.bluetoothSettingsRequired, isTrue);

        await controller.openBluetoothPermissionsSettings();
        expect(gateway.openSettingsCalls, 1);
      },
    );
  });

  group('connect', () {
    test('granted: подключается через транспорт', () async {
      gateway = FakePermissionsGateway(
        statuses: {Permission.bluetoothConnect: PermissionStatus.granted},
      );
      controller = buildController();

      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      expect(gateway.requested, [
        [Permission.bluetoothConnect],
      ]);
      expect(transport.connectCalls, 1);
      expect(controller.isConnected, isTrue);
    });

    test('denied: состояние не меняется, транспорт не вызывается', () async {
      gateway = FakePermissionsGateway(
        statuses: {Permission.bluetoothConnect: PermissionStatus.denied},
      );
      controller = buildController();

      await controller.connect(FakeTransport.device);

      expect(transport.connectCalls, 0);
      expect(controller.linkState, WatchLinkState.disconnected);
      expect(controller.connectedDevice, isNull);
      expect(controller.lastError, contains('Нет разрешения Bluetooth'));
      expect(controller.bluetoothSettingsRequired, isFalse);
    });

    test('permanentlyDenied: помечает необходимость настроек', () async {
      gateway = FakePermissionsGateway(
        statuses: {
          Permission.bluetoothConnect: PermissionStatus.permanentlyDenied,
        },
      );
      controller = buildController();

      await controller.connect(FakeTransport.device);

      expect(transport.connectCalls, 0);
      expect(controller.linkState, WatchLinkState.disconnected);
      expect(controller.bluetoothSettingsRequired, isTrue);
    });
  });

  test('успешный запрос сбрасывает флаг настроек после отказа', () async {
    gateway = FakePermissionsGateway(
      statuses: {
        Permission.bluetoothScan: PermissionStatus.permanentlyDenied,
        Permission.bluetoothConnect: PermissionStatus.granted,
      },
    );
    controller = buildController();

    await controller.startScan();
    expect(controller.bluetoothSettingsRequired, isTrue);

    gateway.statuses[Permission.bluetoothScan] = PermissionStatus.granted;
    controller.clearError();
    await controller.startScan();

    expect(controller.bluetoothSettingsRequired, isFalse);
    expect(controller.isScanning, isTrue);
    expect(transport.startScanCalls, 1);
  });
}
