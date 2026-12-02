import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/permissions/notification_permissions.dart';

import '../helpers/test_fakes.dart';

/// Разрешения звонков/SMS при включении тумблеров: granted включает
/// настройку, denied/permanentlyDenied оставляют её выключенной и объясняют
/// пользователю путь исправления.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTransport transport;
  late FakeNotificationBridge bridge;
  late FakeNotificationPermissionsGateway gateway;
  late AppController controller;

  setUp(() {
    transport = FakeTransport();
    bridge = FakeNotificationBridge();
  });

  tearDown(() async {
    controller.dispose();
    await bridge.close();
  });

  AppController buildController() {
    return AppController(
      transport: transport,
      notificationBridge: bridge,
      notificationPermissions: NotificationPermissions(gateway: gateway),
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
  }

  Future<void> connect() async {
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
  }

  bool settingsCommandSent() => transport.sentCommands
      .whereType<SetNotificationSettingsCommand>()
      .isNotEmpty;

  group('setIncomingCallsEnabled', () {
    test('granted: включает настройку и шлёт команду на часы', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.phone: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();
      await connect();

      final ok = await controller.setIncomingCallsEnabled(true);

      expect(ok, isTrue);
      expect(gateway.requested, [
        [Permission.phone, Permission.contacts],
      ]);
      expect(controller.notificationSettings.incomingCalls, isTrue);
      expect(controller.lastError, isNull);
      expect(controller.notificationPermissionsSettingsRequired, isFalse);
      expect(settingsCommandSent(), isTrue);
    });

    test('denied: настройка не меняется, команда на часы не уходит', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.phone: PermissionStatus.denied,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();
      await connect();

      final ok = await controller.setIncomingCallsEnabled(true);

      expect(ok, isFalse);
      expect(controller.notificationSettings.incomingCalls, isFalse);
      expect(controller.lastError, contains('входящих звонков'));
      expect(controller.notificationPermissionsSettingsRequired, isFalse);
      expect(settingsCommandSent(), isFalse);
    });

    test(
      'permanentlyDenied: флаг настроек и путь в настройки приложения',
      () async {
        gateway = FakeNotificationPermissionsGateway(
          statuses: {
            Permission.phone: PermissionStatus.permanentlyDenied,
            Permission.contacts: PermissionStatus.granted,
          },
        );
        controller = buildController();
        await connect();

        final ok = await controller.setIncomingCallsEnabled(true);

        expect(ok, isFalse);
        expect(controller.notificationSettings.incomingCalls, isFalse);
        expect(controller.lastError, contains('настройк'));
        expect(controller.notificationPermissionsSettingsRequired, isTrue);
        expect(settingsCommandSent(), isFalse);

        await controller.openNotificationPermissionsSettings();
        expect(gateway.openSettingsCalls, 1);
      },
    );

    test('выключение не запрашивает разрешения', () async {
      gateway = FakeNotificationPermissionsGateway();
      controller = buildController();
      await connect();

      final ok = await controller.setIncomingCallsEnabled(false);

      expect(ok, isTrue);
      expect(gateway.requested, isEmpty);
      expect(settingsCommandSent(), isTrue);
    });

    test('без подключения — отказ без запроса разрешений', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.phone: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();

      final ok = await controller.setIncomingCallsEnabled(true);

      expect(ok, isFalse);
      expect(gateway.requested, isEmpty);
      expect(controller.lastError, contains('подключите часы'));
    });

    test('успешный запрос после отказа сбрасывает флаг настроек', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.phone: PermissionStatus.permanentlyDenied,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();
      await connect();

      await controller.setIncomingCallsEnabled(true);
      expect(controller.notificationPermissionsSettingsRequired, isTrue);

      gateway.statuses[Permission.phone] = PermissionStatus.granted;
      controller.clearError();
      await controller.setIncomingCallsEnabled(true);

      expect(controller.notificationPermissionsSettingsRequired, isFalse);
      expect(controller.notificationSettings.incomingCalls, isTrue);
    });
  });

  group('setSmsEnabled', () {
    test('granted: включает настройку и шлёт команду на часы', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.sms: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();
      await connect();

      final ok = await controller.setSmsEnabled(true);

      expect(ok, isTrue);
      expect(gateway.requested, [
        [Permission.sms, Permission.contacts],
      ]);
      expect(controller.notificationSettings.sms, isTrue);
      expect(controller.lastError, isNull);
      expect(settingsCommandSent(), isTrue);
    });

    test('denied: настройка не меняется, команда на часы не уходит', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.sms: PermissionStatus.denied,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      controller = buildController();
      await connect();

      final ok = await controller.setSmsEnabled(true);

      expect(ok, isFalse);
      expect(controller.notificationSettings.sms, isFalse);
      expect(controller.lastError, contains('входящих SMS'));
      expect(controller.notificationPermissionsSettingsRequired, isFalse);
      expect(settingsCommandSent(), isFalse);
    });

    test(
      'permanentlyDenied: флаг настроек и путь в настройки приложения',
      () async {
        gateway = FakeNotificationPermissionsGateway(
          statuses: {
            Permission.sms: PermissionStatus.permanentlyDenied,
            Permission.contacts: PermissionStatus.granted,
          },
        );
        controller = buildController();
        await connect();

        final ok = await controller.setSmsEnabled(true);

        expect(ok, isFalse);
        expect(controller.notificationSettings.sms, isFalse);
        expect(controller.lastError, contains('настройк'));
        expect(controller.notificationPermissionsSettingsRequired, isTrue);
        expect(settingsCommandSent(), isFalse);

        await controller.openNotificationPermissionsSettings();
        expect(gateway.openSettingsCalls, 1);
      },
    );
  });
}
