import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/connection/watch_connection_bridge.dart';
import 'package:sportplus/core/connection/watch_connection_service_coordinator.dart';
import 'package:sportplus/core/models/ble_log_entry.dart';
import 'package:sportplus/core/permissions/notification_permissions.dart';
import 'package:sportplus/core/transport/android_ble_transport.dart';
import 'package:sportplus/core/transport/ble_event.dart';

/// Fake-мост foreground-сервиса: записывает вызовы, может бросать ошибки.
class _FakeBridge implements WatchConnectionBridge {
  final started = <String?>[];
  final calls = <String>[];
  var stopCalls = 0;
  bool startResult = true;
  Object? startError;
  Object? stopError;

  @override
  Future<bool> start({String? deviceName}) async {
    calls.add('start');
    final error = startError;
    if (error != null) throw error;
    started.add(deviceName);
    return startResult;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    stopCalls++;
    final error = stopError;
    if (error != null) throw error;
  }

  @override
  Future<bool> isRunning() async => started.isNotEmpty && stopCalls == 0;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => true;

  @override
  Future<void> requestIgnoreBatteryOptimizations() async {}
}

/// Fake-шлюз permission_handler для POST_NOTIFICATIONS.
class _FakePermissionsGateway implements NotificationPermissionsGateway {
  _FakePermissionsGateway();

  @override
  bool isAndroid = true;

  PermissionStatus status = PermissionStatus.granted;
  Object? requestError;
  final calls = <String>[];

  @override
  Future<PermissionStatus> check(Permission permission) async => status;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) async {
    calls.add('request');
    final error = requestError;
    if (error != null) throw error;
    return {for (final permission in permissions) permission: status};
  }

  @override
  Future<bool> openAppSettings() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeBridge bridge;
  late _FakePermissionsGateway gateway;
  late List<String> logs;

  WatchConnectionServiceCoordinator coordinator() =>
      WatchConnectionServiceCoordinator(
        bridge: bridge,
        permissions: NotificationPermissions(gateway: gateway),
        log: logs.add,
      );

  setUp(() {
    bridge = _FakeBridge();
    gateway = _FakePermissionsGateway();
    logs = <String>[];
  });

  group('WatchConnectionServiceCoordinator.onWatchConnected', () {
    test('разрешение запрашивается до старта сервиса, имя устройства '
        'передаётся в мост', () async {
      final combined = <String>[];
      final orderedGateway = _OrderedGateway(combined);
      final orderedBridge = _OrderedBridge(combined);
      final coordinator = WatchConnectionServiceCoordinator(
        bridge: orderedBridge,
        permissions: NotificationPermissions(gateway: orderedGateway),
        log: logs.add,
      );

      await coordinator.onWatchConnected('SKMEI 1301');

      expect(combined, ['request', 'start']);
      expect(orderedBridge.deviceName, 'SKMEI 1301');
      expect(logs, isEmpty);
    });

    test('отказ в POST_NOTIFICATIONS не мешает запуску сервиса', () async {
      gateway.status = PermissionStatus.denied;

      await coordinator().onWatchConnected('SKMEI 1301');

      expect(bridge.started, ['SKMEI 1301']);
      expect(logs.single, contains('уведомления'));
    });

    test('permanentlyDenied тоже не мешает запуску сервиса', () async {
      gateway.status = PermissionStatus.permanentlyDenied;

      await coordinator().onWatchConnected('SKMEI 1301');

      expect(bridge.started, ['SKMEI 1301']);
      expect(logs, isNotEmpty);
    });

    test('ошибка запроса разрешения не фатальна — сервис всё равно '
        'запускается', () async {
      gateway.requestError = StateError('нет платформенного канала');

      await coordinator().onWatchConnected('SKMEI 1301');

      expect(bridge.started, ['SKMEI 1301']);
      expect(logs.single, contains('разрешение'));
    });

    test('ошибка моста при старте не пробрасывается', () async {
      bridge.startError = MissingPluginExceptionLike();

      await coordinator().onWatchConnected('SKMEI 1301');

      expect(bridge.started, isEmpty);
      expect(logs.single, contains('foreground-сервис'));
    });

    test('start вернул false — логируется, исключения нет', () async {
      bridge.startResult = false;

      await coordinator().onWatchConnected('SKMEI 1301');

      expect(bridge.started, ['SKMEI 1301']);
      expect(logs.single, contains('не подтвердил запуск'));
    });
  });

  group('WatchConnectionServiceCoordinator.onWatchDisconnected', () {
    test('останавливает сервис', () async {
      await coordinator().onWatchDisconnected();
      expect(bridge.stopCalls, 1);
    });

    test('ошибка моста при останове не пробрасывается', () async {
      bridge.stopError = MissingPluginExceptionLike();

      await coordinator().onWatchDisconnected();

      expect(bridge.stopCalls, 1);
      expect(logs.single, contains('остановить'));
    });
  });

  group('AndroidBleTransport + foreground-сервис', () {
    test('явный disconnect останавливает foreground-сервис', () async {
      final transport = AndroidBleTransport(connectionBridge: bridge);

      await transport.disconnect();
      await transport.dispose().catchError((_) {});

      expect(bridge.stopCalls, greaterThanOrEqualTo(1));
    });

    test('без моста disconnect/dispose работают как раньше', () async {
      final transport = AndroidBleTransport();

      await transport.disconnect();
      // dispose дёргает статику flutter_blue_plus (stopScan) — на хосте
      // без платформы допускаем её ошибку, важно отсутствие ошибок
      // в BLE-части и отсутствие вызовов моста.
      await transport.dispose().catchError((_) {});

      expect(bridge.stopCalls, 0);
    });

    test('лог координатора попадает в системный лог транспорта', () async {
      final transport = AndroidBleTransport(connectionBridge: bridge);
      final entries = <BleLogEntry>[];
      final sub = transport.events.listen((event) {
        if (event is LogEntryAdded) entries.add(event.entry);
      });

      // Прямого доступа к координатору нет — проверяем через disconnect:
      // stop с ошибкой должен залогироваться транспортом.
      bridge.stopError = MissingPluginExceptionLike();
      await transport.disconnect();
      await Future<void>.delayed(Duration.zero);

      expect(
        entries.any(
          (e) =>
              e.direction == LogDirection.system &&
              e.message.contains('foreground-сервис'),
        ),
        isTrue,
      );
      await sub.cancel();
      await transport.dispose().catchError((_) {});
    });
  });
}

/// Плагин-ошибка без импорта flutter/services вспомогательного типа.
class MissingPluginExceptionLike implements Exception {
  @override
  String toString() => 'MissingPluginException(fake)';
}

class _OrderedGateway implements NotificationPermissionsGateway {
  _OrderedGateway(this.calls);

  final List<String> calls;

  @override
  bool get isAndroid => true;

  @override
  Future<PermissionStatus> check(Permission permission) async =>
      PermissionStatus.granted;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) async {
    calls.add('request');
    return {
      for (final permission in permissions)
        permission: PermissionStatus.granted,
    };
  }

  @override
  Future<bool> openAppSettings() async => true;
}

class _OrderedBridge implements WatchConnectionBridge {
  _OrderedBridge(this.calls);

  final List<String> calls;
  String? deviceName;

  @override
  Future<bool> start({String? deviceName}) async {
    calls.add('start');
    this.deviceName = deviceName;
    return true;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<bool> isRunning() async => true;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => true;

  @override
  Future<void> requestIgnoreBatteryOptimizations() async {}
}
