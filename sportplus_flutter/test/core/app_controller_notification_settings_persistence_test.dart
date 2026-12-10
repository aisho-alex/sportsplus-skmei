import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/permissions/notification_permissions.dart';

import '../helpers/test_fakes.dart';

/// Сохранение настроек уведомлений между запусками: загрузка при
/// initialize, запись при изменениях, defaults и гонка загрузки с
/// пользовательским переключением.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTransport transport;
  late FakeNotificationBridge bridge;
  late FakeNotificationSettingsStore store;
  late FakeNotificationPermissionsGateway gateway;
  late AppController controller;

  setUp(() {
    transport = FakeTransport();
    bridge = FakeNotificationBridge();
    store = FakeNotificationSettingsStore();
    gateway = FakeNotificationPermissionsGateway();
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
      notificationSettingsStore: store,
      clock: () => DateTime(2026, 12, 2, 10, 30),
    );
  }

  Future<void> initialize({bool connectWatch = false}) async {
    controller = buildController();
    await controller.initialize();
    if (connectWatch) {
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();
    }
  }

  const stored = NotificationSettings(
    enabled: false,
    incomingCalls: true,
    sms: true,
    messengers: true,
    otherApps: true,
    vibration: false,
  );

  group('загрузка', () {
    test('initialize восстанавливает сохранённые настройки', () async {
      store.saved = stored;

      await initialize();

      expect(controller.notificationSettings, stored);
      // Загрузка не должна ничего перезаписывать.
      expect(store.saveCalls, 0);
    });

    test('initialize восстанавливает пакеты «прочих»', () async {
      store.saved = stored.copyWith(
        enabledOtherPackages: {'ru.oneme.app', 'com.example.bank'},
      );

      await initialize();

      expect(controller.notificationSettings.enabledOtherPackages, {
        'ru.oneme.app',
        'com.example.bank',
      });
      expect(
        controller.notificationSettings.isPackageEnabled(16, 'ru.oneme.app'),
        isTrue,
      );
      expect(store.saveCalls, 0);
    });

    test('без сохранённых данных остаются стартовые значения', () async {
      await initialize();

      final settings = controller.notificationSettings;
      expect(settings.enabled, isTrue);
      expect(settings.incomingCalls, isFalse);
      expect(settings.sms, isFalse);
      expect(settings.messengers, isFalse);
      expect(settings.vibration, isTrue);
      expect(settings, const NotificationSettings.initial());
      // Defaults не считаются изменением пользователя и не пишутся на диск.
      expect(store.saveCalls, 0);
    });

    test('ошибка загрузки не ломает приложение и не пишет defaults', () async {
      store.loadError = const FormatException('повреждённый JSON');

      await initialize();

      expect(
        controller.notificationSettings,
        const NotificationSettings.initial(),
      );
      expect(store.saveCalls, 0);
    });

    test('загрузка завершается раньше изменения — изменение применяется '
        'поверх сохранённых', () async {
      store.saved = stored;
      await initialize(connectWatch: true);

      final ok = await controller.updateNotificationSettings(
        controller.notificationSettings.copyWith(messengers: false),
      );

      expect(ok, isTrue);
      expect(controller.notificationSettings.incomingCalls, isTrue);
      expect(controller.notificationSettings.messengers, isFalse);
      expect(store.saved, controller.notificationSettings);
    });
  });

  group('сохранение', () {
    test('updateNotificationSettings сохраняет все поля', () async {
      await initialize(connectWatch: true);
      const updated = NotificationSettings(
        enabled: false,
        incomingCalls: true,
        sms: false,
        messengers: true,
        otherApps: true,
        vibration: false,
      );

      final ok = await controller.updateNotificationSettings(updated);

      expect(ok, isTrue);
      expect(store.saved, updated);
      expect(store.saveCalls, 1);
      expect(
        transport.sentCommands.whereType<SetNotificationSettingsCommand>(),
        isNotEmpty,
      );
    });

    test('setIncomingCallsEnabled сохраняет изменение', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.phone: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      await initialize(connectWatch: true);

      final ok = await controller.setIncomingCallsEnabled(true);

      expect(ok, isTrue);
      expect(store.saved, isNotNull);
      expect(store.saved!.incomingCalls, isTrue);
      expect(store.saved!.sms, isFalse);
    });

    test('setSmsEnabled сохраняет изменение', () async {
      gateway = FakeNotificationPermissionsGateway(
        statuses: {
          Permission.sms: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
        },
      );
      await initialize(connectWatch: true);

      final ok = await controller.setSmsEnabled(true);

      expect(ok, isTrue);
      expect(store.saved, isNotNull);
      expect(store.saved!.sms, isTrue);
      expect(store.saved!.incomingCalls, isFalse);
    });

    test('изменение без подключения не сохраняется', () async {
      await initialize();

      final ok = await controller.updateNotificationSettings(
        controller.notificationSettings.copyWith(messengers: true),
      );

      expect(ok, isFalse);
      expect(store.saveCalls, 0);
      expect(store.saved, isNull);
    });

    test(
      'ошибка сохранения не отменяет BLE-команду и видна в lastError',
      () async {
        await initialize(connectWatch: true);
        store.saveError = StateError('диск недоступен');

        final ok = await controller.updateNotificationSettings(
          controller.notificationSettings.copyWith(messengers: true),
        );

        // Настройка применилась локально и команда ушла на часы.
        expect(ok, isTrue);
        expect(controller.notificationSettings.messengers, isTrue);
        expect(
          transport.sentCommands.whereType<SetNotificationSettingsCommand>(),
          isNotEmpty,
        );
        expect(controller.lastError, contains('не сохранены'));

        // Нативный результат доставки журналируется без повторной отправки.
        bridge.emit(systemNotification(dispatchStatus: 'sent'));
        await pumpEventQueue();
        expect(transport.sentNotifications, isEmpty);
        expect(controller.log.first.message, contains('отправлено на часы'));
      },
    );
  });

  group('гонка load vs user change', () {
    test('завершившаяся позже загрузка не затирает изменение пользователя '
        'и сохраняет остальные поля', () async {
      final saved = const NotificationSettings(
        enabled: true,
        incomingCalls: false,
        sms: false,
        messengers: true,
        otherApps: false,
        vibration: false,
      );
      store.saved = saved;
      store.loadGate = Completer<void>();

      controller = buildController();
      final initialization = controller.initialize();
      await pumpEventQueue();
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      // Пользователь включает звонки до того, как хранилище ответило.
      final ok = await controller.updateNotificationSettings(
        controller.notificationSettings.copyWith(incomingCalls: true),
      );
      expect(ok, isTrue);
      expect(store.saved!.incomingCalls, isTrue);

      store.loadGate!.complete();
      await initialization;

      // Изменение пользователя победило, а нетронутые поля восстановлены.
      expect(controller.notificationSettings.incomingCalls, isTrue);
      expect(controller.notificationSettings.messengers, isTrue);
      expect(controller.notificationSettings.vibration, isFalse);
      expect(store.saved, controller.notificationSettings);

      // Повторный запуск получит согласованное состояние.
      controller.dispose();
      await bridge.close();
      transport = FakeTransport();
      bridge = FakeNotificationBridge();
      controller = buildController();
      await controller.initialize();
      expect(controller.notificationSettings, store.saved);
    });

    test('загрузка null не откатывает изменение пользователя', () async {
      store.loadGate = Completer<void>();

      controller = buildController();
      final initialization = controller.initialize();
      await pumpEventQueue();
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      final changed = controller.notificationSettings.copyWith(
        enabled: false,
        messengers: true,
      );
      await controller.updateNotificationSettings(changed);
      store.loadGate!.complete();
      await initialization;

      expect(controller.notificationSettings, changed);
      expect(store.saved, changed);
    });

    test('поздняя загрузка не затирает выбор пакета «прочих»', () async {
      store.saved = const NotificationSettings(
        enabled: true,
        incomingCalls: false,
        sms: false,
        messengers: true,
        otherApps: true,
        vibration: false,
        enabledOtherPackages: {'old.example.app'},
      );
      store.loadGate = Completer<void>();

      controller = buildController();
      final initialization = controller.initialize();
      await pumpEventQueue();
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      final ok = await controller.setOtherPackageEnabled(
        'new.example.app',
        true,
        availablePackages: <String>{},
      );
      expect(ok, isTrue);
      expect(store.saved!.enabledOtherPackages, {'new.example.app'});

      store.loadGate!.complete();
      await initialization;

      // Выбор пользователя победил, а остальные сохранённые поля вернулись.
      final settings = controller.notificationSettings;
      expect(settings.enabledOtherPackages, {'new.example.app'});
      expect(settings.messengers, isTrue);
      expect(settings.vibration, isFalse);
      expect(store.saved, settings);
    });

    test('поздняя загрузка не затирает режим «все прочие»', () async {
      store.saved = const NotificationSettings(
        enabled: true,
        incomingCalls: false,
        sms: false,
        messengers: true,
        otherApps: true,
        vibration: true,
        enabledOtherPackages: {'old.example.app'},
      );
      store.loadGate = Completer<void>();

      controller = buildController();
      final initialization = controller.initialize();
      await pumpEventQueue();
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      // Пользователь выбирает пакет, затем возвращается к режиму «все».
      await controller.setOtherPackageEnabled(
        'new.example.app',
        true,
        availablePackages: <String>{},
      );
      await controller.setOtherPackagesSelection(null);
      store.loadGate!.complete();
      await initialization;

      expect(controller.notificationSettings.enabledOtherPackages, isNull);
      expect(store.saved!.enabledOtherPackages, isNull);
    });
  });
}
