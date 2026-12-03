import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

import '../helpers/test_fakes.dart';

void main() {
  late FakeNotificationBridge bridge;
  late FakeTransport transport;
  late AppController controller;
  var controllerDisposed = false;

  setUp(() {
    controllerDisposed = false;
    bridge = FakeNotificationBridge();
    transport = FakeTransport();
    controller = AppController(
      transport: transport,
      notificationBridge: bridge,
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
  });

  tearDown(() async {
    if (!controllerDisposed) controller.dispose();
    await bridge.close();
  });

  Future<void> connect() async {
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
  }

  Future<void> enableMessengers() async {
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(messengers: true),
    );
  }

  test('initialize подписывается на мост и читает статус доступа', () async {
    bridge.accessGranted = true;
    await controller.refreshNotificationAccess();
    expect(controller.hasNotificationSource, isTrue);
    expect(controller.notificationAccessGranted, isTrue);
  });

  test('статус доступа обновляется через refreshNotificationAccess', () async {
    bridge.accessGranted = false;
    await controller.refreshNotificationAccess();
    expect(controller.notificationAccessGranted, isFalse);

    bridge.accessGranted = true;
    await controller.refreshNotificationAccess();
    expect(controller.notificationAccessGranted, isTrue);
  });

  test('openNotificationAccessSettings проксируется в мост', () async {
    await controller.openNotificationAccessSettings();
    expect(bridge.openSettingsCalls, 1);
  });

  test('ошибка проверки доступа попадает в lastError', () async {
    // initialize() уже успел прочитать статус (false); ошибка не должна
    // ни затирать его, ни улетать в зону.
    await controller.refreshNotificationAccess();
    expect(controller.notificationAccessGranted, isFalse);

    bridge.accessError = StateError('канал недоступен');
    await controller.refreshNotificationAccess();
    expect(controller.notificationAccessGranted, isFalse);
    expect(controller.lastError, contains('Не удалось проверить доступ'));
  });

  test(
    'уведомление без подключения не отправляется и не буферизуется',
    () async {
      bridge.emit(systemNotification());
      await pumpEventQueue();
      expect(transport.sentNotifications, isEmpty);

      // Подключение позже не приводит к отправке отложенных событий.
      await connect();
      expect(transport.sentNotifications, isEmpty);
    },
  );

  test('при выключенных уведомлениях событие отбрасывается', () async {
    await connect();
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(enabled: false),
    );
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);
  });

  test('при выключенных мессенджерах событие отбрасывается', () async {
    await connect();
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);
  });

  test('мессенджер-уведомление уходит в transport.sendNotification', () async {
    await connect();
    await enableMessengers();
    bridge.emit(
      systemNotification(
        notificationKey: '0|org.telegram.messenger|42',
        contentHash: '0123abcd',
      ),
    );
    await pumpEventQueue();

    final sent = transport.sentNotifications.single;
    expect(sent.appId, PushAppId.telegram);
    expect(sent.title, 'Чат');
    expect(sent.body, 'Привет');
    expect(controller.log.first.detail, contains('0|org.telegram.messenger|42'));
    expect(controller.log.first.detail, contains('hash 0123abcd'));
    expect(controller.log.first.detail, isNot(contains('Привет')));
  });

  test(
    '«прочие» уведомления (appId 16, MAX) фильтруются переключателем '
    'otherApps, а не messengers',
    () async {
      await connect();
      // Включённые мессенджеры не пропускают «прочие».
      await enableMessengers();
      bridge.emit(systemNotification(appId: PushAppId.other, title: 'MAX'));
      await pumpEventQueue();
      expect(transport.sentNotifications, isEmpty);

      await controller.updateNotificationSettings(
        controller.notificationSettings.copyWith(otherApps: true),
      );
      bridge.emit(systemNotification(appId: PushAppId.other, title: 'MAX'));
      await pumpEventQueue();
      expect(transport.sentNotifications.single.appId, PushAppId.other);
    },
  );

  test('мессенджеры не зависят от переключателя otherApps', () async {
    await connect();
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(otherApps: true),
    );
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);

    await enableMessengers();
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications.single.appId, PushAppId.telegram);
  });

  test('dropped-событие моста журналируется и не уходит на часы', () async {
    await connect();
    await enableMessengers();
    bridge.emit(
      systemNotification(dropped: true, dropReason: 'blank_text'),
    );
    await pumpEventQueue();

    expect(transport.sentNotifications, isEmpty);
    final entry = controller.log.first;
    expect(entry.message, contains('отброшено мостом'));
    expect(entry.message, contains('blank_text'));
    expect(entry.message, isNot(contains('Привет')));
  });

  test('отправка и отброс фильтром оставляют записи в журнале', () async {
    await connect();
    await enableMessengers();

    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(
      controller.log.first.message,
      contains('отправлено на часы'),
    );

    bridge.emit(systemNotification(appId: PushAppId.other, title: 'MAX'));
    await pumpEventQueue();
    expect(
      controller.log.first.message,
      contains('категория выключена'),
    );
    // В журнал не попадает текст сообщения — только package/appId.
    expect(controller.log.first.message, isNot(contains('MAX')));
    expect(controller.log.first.detail, contains('appId'));
  });

  test('звонок (appId 0) фильтруется переключателем incomingCalls', () async {
    await connect();
    await enableMessengers();
    bridge.emit(systemNotification(appId: PushAppId.incomingCall));
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);

    // Мессенджеры при этом пересылать звонок не должны; включаем именно
    // incomingCalls (на не-Android разрешения считаются выданными).
    await controller.setIncomingCallsEnabled(true);
    bridge.emit(systemNotification(appId: PushAppId.incomingCall));
    await pumpEventQueue();
    expect(transport.sentNotifications.single.appId, PushAppId.incomingCall);
  });

  test('SMS (appId 1) фильтруется переключателем sms', () async {
    await connect();
    await enableMessengers();
    bridge.emit(systemNotification(appId: PushAppId.sms));
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);

    await controller.setSmsEnabled(true);
    bridge.emit(systemNotification(appId: PushAppId.sms));
    await pumpEventQueue();
    expect(transport.sentNotifications.single.appId, PushAppId.sms);
  });

  test('звонки и SMS не зависят от переключателя мессенджеров', () async {
    await connect();
    await controller.setIncomingCallsEnabled(true);
    await controller.setSmsEnabled(true);
    bridge.emit(systemNotification(appId: PushAppId.incomingCall));
    bridge.emit(systemNotification(appId: PushAppId.sms));
    bridge.emit(systemNotification());
    await pumpEventQueue();

    // Мессенджеры выключены — уходят только звонок и SMS.
    expect(transport.sentNotifications.map((n) => n.appId), [
      PushAppId.incomingCall,
      PushAppId.sms,
    ]);
  });

  test('мастер-выключатель блокирует и звонки, и SMS', () async {
    await connect();
    await controller.setIncomingCallsEnabled(true);
    await controller.setSmsEnabled(true);
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(enabled: false),
    );
    bridge.emit(systemNotification(appId: PushAppId.incomingCall));
    bridge.emit(systemNotification(appId: PushAppId.sms));
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);
  });

  test('ошибка sendNotification попадает в lastError, а не в зону', () async {
    await connect();
    await enableMessengers();
    transport.sendError = StateError('канал записи закрыт');
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(controller.lastError, contains('не доставлено'));
  });

  test('начальные настройки: звонки и SMS выключены до выдачи разрешений', () {
    final initial = controller.notificationSettings;
    expect(initial.incomingCalls, isFalse);
    expect(initial.sms, isFalse);
  });

  test(
    'updateNotificationSettings применяет звонки/SMS и шлёт их в команде',
    () async {
      await connect();
      await controller.updateNotificationSettings(
        controller.notificationSettings.copyWith(
          incomingCalls: true,
          sms: true,
          messengers: true,
        ),
      );
      final applied = controller.notificationSettings;
      expect(applied.incomingCalls, isTrue);
      expect(applied.sms, isTrue);
      expect(applied.messengers, isTrue);

      final command = transport.sentCommands
          .whereType<SetNotificationSettingsCommand>()
          .last;
      expect(command.settings.incomingCalls, isTrue);
      expect(command.settings.sms, isTrue);
      expect(command.settings.messengers, isTrue);
    },
  );

  test('после disconnect события снова отбрасываются', () async {
    await connect();
    await enableMessengers();
    await controller.disconnect();
    await pumpEventQueue();
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);
  });

  test('dispose отписывается от моста', () async {
    controller.dispose();
    controllerDisposed = true;
    bridge.emit(systemNotification());
    await pumpEventQueue();
    expect(transport.sentNotifications, isEmpty);
  });
}
