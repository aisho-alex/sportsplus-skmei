import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/notifications/android_notification_bridge.dart';
import 'package:sportplus/core/permissions/notification_permissions.dart';

/// Подставной шлюз: статусы задаются картой, запросы записываются.
class _FakeGateway implements NotificationPermissionsGateway {
  _FakeGateway({this.isAndroid = true, this.statuses = const {}});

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

  const channel = MethodChannel(AndroidNotificationBridge.kAccessChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  var refreshCalls = 0;

  setUp(() {
    refreshCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'refreshCallStateListener') {
        refreshCalls++;
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('NotificationPermissions на не-Android', () {
    test('no-op: разрешения считаются выданными, запросов нет', () async {
      final gateway = _FakeGateway(isAndroid: false);
      final permissions = NotificationPermissions(gateway: gateway);

      expect((await permissions.ensureCallPermissions()).isGranted, isTrue);
      expect((await permissions.ensureSmsPermissions()).isGranted, isTrue);
      expect(
        (await permissions.ensurePostNotificationsPermission()).isGranted,
        isTrue,
      );
      expect(gateway.requested, isEmpty);
      // Нативный listener на не-Android не трогаем.
      expect(refreshCalls, 0);
    });
  });

  group('NotificationPermissions.ensureCallPermissions', () {
    test('запрашивает phone + contacts и включает нативный listener', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.phone: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );

      final result = await NotificationPermissions(
        gateway: gateway,
      ).ensureCallPermissions();

      expect(result.isGranted, isTrue);
      expect(gateway.requested, [
        [Permission.phone, Permission.contacts],
      ]);
      expect(refreshCalls, 1);
    });

    test('без выданных разрешений listener не перерегистрируется', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.phone: PermissionStatus.denied,
          Permission.contacts: PermissionStatus.granted,
        },
      );

      final result = await NotificationPermissions(
        gateway: gateway,
      ).ensureCallPermissions();

      expect(result.state, NotificationPermissionState.denied);
      expect(result.deniedPermissions, [Permission.phone]);
      expect(refreshCalls, 0);
    });

    test('permanentlyDenied ведёт в настройки', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.phone: PermissionStatus.permanentlyDenied,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      final permissions = NotificationPermissions(gateway: gateway);

      final result = await permissions.ensureCallPermissions();

      expect(result.state, NotificationPermissionState.permanentlyDenied);
      expect(result.requiresSettings, isTrue);
      expect(await permissions.openAppSettings(), isTrue);
      expect(gateway.openSettingsCalls, 1);
    });
  });

  group('NotificationPermissions.ensureSmsPermissions', () {
    test('запрашивает sms + contacts, listener не трогает', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.sms: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );

      final result = await NotificationPermissions(
        gateway: gateway,
      ).ensureSmsPermissions();

      expect(result.isGranted, isTrue);
      expect(gateway.requested, [
        [Permission.sms, Permission.contacts],
      ]);
      expect(refreshCalls, 0);
    });

    test('отказ даёт denied с перечнем разрешений', () async {
      final gateway = _FakeGateway(
        statuses: {
          Permission.sms: PermissionStatus.denied,
          Permission.contacts: PermissionStatus.denied,
        },
      );

      final result = await NotificationPermissions(
        gateway: gateway,
      ).ensureSmsPermissions();

      expect(result.state, NotificationPermissionState.denied);
      expect(result.deniedPermissions, [Permission.sms, Permission.contacts]);
    });
  });

  group('NotificationPermissions.ensurePostNotificationsPermission', () {
    test('запрашивает только notification', () async {
      final gateway = _FakeGateway(
        statuses: {Permission.notification: PermissionStatus.granted},
      );

      final result = await NotificationPermissions(
        gateway: gateway,
      ).ensurePostNotificationsPermission();

      expect(result.isGranted, isTrue);
      expect(gateway.requested, [
        [Permission.notification],
      ]);
    });
  });

  group('NotificationPermissions.refreshNativeCallListener', () {
    test('возвращает ответ платформы', () async {
      final permissions = NotificationPermissions(gateway: _FakeGateway());
      expect(await permissions.refreshNativeCallListener(), isTrue);
      expect(refreshCalls, 1);
    });

    test('null от платформы даёт false', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      final permissions = NotificationPermissions(gateway: _FakeGateway());
      expect(await permissions.refreshNativeCallListener(), isFalse);
    });

    test('MissingPluginException трактуется как false', () async {
      messenger.setMockMethodCallHandler(channel, null);
      final permissions = NotificationPermissions(gateway: _FakeGateway());
      expect(await permissions.refreshNativeCallListener(), isFalse);
    });

    test('PlatformException трактуется как false', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'boom');
      });
      final permissions = NotificationPermissions(gateway: _FakeGateway());
      expect(await permissions.refreshNativeCallListener(), isFalse);
    });
  });
}
