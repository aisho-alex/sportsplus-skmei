import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/permissions/bluetooth_permissions.dart';

/// Подставной шлюз: статусы задаются картой, запросы записываются.
///
/// Современный Android (API 31+) моделируется статусом
/// `Permission.bluetooth == denied` (legacy-группа BLUETOOTH в манифесте
/// отсутствует), legacy (API ≤ 30) — `granted`.
class _FakeGateway implements BluetoothPermissionsGateway {
  _FakeGateway({
    this.isAndroid = true,
    bool legacy = false,
    Map<Permission, PermissionStatus> statuses = const {},
  }) : statuses = {
         Permission.bluetooth: legacy
             ? PermissionStatus.granted
             : PermissionStatus.denied,
         ...statuses,
       };

  @override
  final bool isAndroid;
  final Map<Permission, PermissionStatus> statuses;
  final requested = <List<Permission>>[];
  var openSettingsCalls = 0;

  @override
  Future<PermissionStatus> check(Permission permission) async =>
      statuses[permission] ?? PermissionStatus.denied;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) async {
    requested.add(List.of(permissions));
    return {
      for (final permission in permissions)
        permission: statuses[permission] ?? PermissionStatus.denied,
    };
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BluetoothPermissions на не-Android', () {
    test('no-op: разрешения считаются выданными, запросов нет', () async {
      final gateway = _FakeGateway(isAndroid: false);
      final permissions = BluetoothPermissions(gateway: gateway);

      expect((await permissions.ensureScanPermissions()).isGranted, isTrue);
      expect((await permissions.ensureConnectPermissions()).isGranted, isTrue);
      expect(gateway.requested, isEmpty);
    });
  });

  group('BluetoothPermissions на Android API 31+', () {
    test(
      'ensureScanPermissions запрашивает BLUETOOTH_SCAN и CONNECT',
      () async {
        final gateway = _FakeGateway(
          statuses: {
            Permission.bluetoothScan: PermissionStatus.granted,
            Permission.bluetoothConnect: PermissionStatus.granted,
          },
        );

        final result = await BluetoothPermissions(
          gateway: gateway,
        ).ensureScanPermissions();

        expect(result.isGranted, isTrue);
        expect(result.deniedPermissions, isEmpty);
        expect(gateway.requested, [
          [Permission.bluetoothScan, Permission.bluetoothConnect],
        ]);
      },
    );

    test(
      'ensureConnectPermissions запрашивает только BLUETOOTH_CONNECT',
      () async {
        final gateway = _FakeGateway(
          statuses: {Permission.bluetoothConnect: PermissionStatus.granted},
        );

        final result = await BluetoothPermissions(
          gateway: gateway,
        ).ensureConnectPermissions();

        expect(result.isGranted, isTrue);
        expect(gateway.requested, [
          [Permission.bluetoothConnect],
        ]);
      },
    );

    test('геолокация на новых Android не запрашивается', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.denied,
          Permission.bluetoothConnect: PermissionStatus.permanentlyDenied,
        },
      );
      final permissions = BluetoothPermissions(gateway: gateway);

      await permissions.ensureScanPermissions();
      await permissions.ensureConnectPermissions();

      expect(
        gateway.requested.expand((list) => list),
        isNot(contains(Permission.location)),
      );
    });

    test('отказ даёт denied с перечнем разрешений', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.denied,
          Permission.bluetoothConnect: PermissionStatus.granted,
        },
      );

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureScanPermissions();

      expect(result.state, BluetoothPermissionState.denied);
      expect(result.isGranted, isFalse);
      expect(result.requiresSettings, isFalse);
      expect(result.deniedPermissions, [Permission.bluetoothScan]);
    });

    test('SCAN без CONNECT не считается достаточным для поиска', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.granted,
          Permission.bluetoothConnect: PermissionStatus.denied,
        },
      );

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureScanPermissions();

      expect(result.state, BluetoothPermissionState.denied);
      expect(result.deniedPermissions, [Permission.bluetoothConnect]);
    });

    test('permanentlyDenied помечается и ведёт в настройки', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.bluetoothConnect: PermissionStatus.permanentlyDenied,
        },
      );
      final permissions = BluetoothPermissions(gateway: gateway);

      final result = await permissions.ensureConnectPermissions();

      expect(result.state, BluetoothPermissionState.permanentlyDenied);
      expect(result.requiresSettings, isTrue);

      expect(await permissions.openAppSettings(), isTrue);
      expect(gateway.openSettingsCalls, 1);
    });

    test('restricted трактуется как permanentlyDenied', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.restricted,
          Permission.bluetoothConnect: PermissionStatus.granted,
        },
      );

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureScanPermissions();

      expect(result.state, BluetoothPermissionState.permanentlyDenied);
    });

    test('отсутствующий в ответе статус трактуется как denied', () async {
      final gateway = _FakeGateway(); // request ничего не выдаёт

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureScanPermissions();

      expect(result.state, BluetoothPermissionState.denied);
      expect(result.deniedPermissions, [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
      ]);
    });
  });

  group('BluetoothPermissions на Android API ≤ 30 (legacy)', () {
    test('scan и connect запрашивают геолокацию, а не BLUETOOTH_*', () async {
      final gateway = _FakeGateway(
        legacy: true,
        statuses: {Permission.location: PermissionStatus.granted},
      );
      final permissions = BluetoothPermissions(gateway: gateway);

      expect((await permissions.ensureScanPermissions()).isGranted, isTrue);
      expect((await permissions.ensureConnectPermissions()).isGranted, isTrue);
      expect(gateway.requested, [
        [Permission.location],
        [Permission.location],
      ]);
    });

    test('отказ в геолокации даёт denied', () async {
      final gateway = _FakeGateway(
        legacy: true,
        statuses: {Permission.location: PermissionStatus.denied},
      );

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureScanPermissions();

      expect(result.state, BluetoothPermissionState.denied);
      expect(result.deniedPermissions, [Permission.location]);
    });

    test('permanentlyDenied геолокации ведёт в настройки', () async {
      final gateway = _FakeGateway(
        legacy: true,
        statuses: {Permission.location: PermissionStatus.permanentlyDenied},
      );

      final result = await BluetoothPermissions(
        gateway: gateway,
      ).ensureConnectPermissions();

      expect(result.requiresSettings, isTrue);
    });
  });

  group('BluetoothPermissionsResult.throwIfNotGranted', () {
    test('granted не бросает', () {
      const result = BluetoothPermissionsResult(
        BluetoothPermissionState.granted,
      );
      expect(result.throwIfNotGranted, returnsNormally);
    });

    test('denied бросает BluetoothPermissionsException с результатом', () {
      const result = BluetoothPermissionsResult(
        BluetoothPermissionState.denied,
        deniedPermissions: [Permission.bluetoothScan],
      );

      expect(
        result.throwIfNotGranted,
        throwsA(
          isA<BluetoothPermissionsException>()
              .having((e) => e.requiresSettings, 'requiresSettings', isFalse)
              .having((e) => e.result, 'result', same(result)),
        ),
      );
    });

    test('permanentlyDenied даёт requiresSettings в исключении', () {
      const result = BluetoothPermissionsResult(
        BluetoothPermissionState.permanentlyDenied,
        deniedPermissions: [Permission.bluetoothConnect],
      );

      expect(
        result.throwIfNotGranted,
        throwsA(
          isA<BluetoothPermissionsException>().having(
            (e) => e.requiresSettings,
            'requiresSettings',
            isTrue,
          ),
        ),
      );
    });
  });

  group('PermissionHandlerGateway поверх MethodChannel', () {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('check маппит коды плагина в PermissionStatus', () async {
      // Коды PermissionStatus из permission_handler_platform_interface:
      // denied=0, granted=1, restricted=2, limited=3, permanentlyDenied=4.
      final codes = <int, int>{
        Permission.bluetoothScan.value: 1, // granted
        Permission.bluetoothConnect.value: 0, // denied
        Permission.bluetooth.value: 4, // permanentlyDenied
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'checkPermissionStatus');
        return codes[call.arguments as int];
      });

      final gateway = PermissionHandlerGateway(isAndroid: true);
      expect(
        await gateway.check(Permission.bluetoothScan),
        PermissionStatus.granted,
      );
      expect(
        await gateway.check(Permission.bluetoothConnect),
        PermissionStatus.denied,
      );
      expect(
        await gateway.check(Permission.bluetooth),
        PermissionStatus.permanentlyDenied,
      );
    });

    test('request отправляет коды разрешений и декодирует ответ', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return <int, int>{Permission.bluetoothScan.value: 1}; // granted
      });

      final gateway = PermissionHandlerGateway(isAndroid: true);
      final statuses = await gateway.request(const [Permission.bluetoothScan]);

      expect(calls.single.method, 'requestPermissions');
      expect(calls.single.arguments, [Permission.bluetoothScan.value]);
      expect(statuses, {Permission.bluetoothScan: PermissionStatus.granted});
    });

    test('openAppSettings возвращает ответ платформы', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openAppSettings');
        return true;
      });

      expect(await PermissionHandlerGateway().openAppSettings(), isTrue);
    });
  });
}
