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

  test('initialize подписывается на мост и читает статус доступа', () async {
    bridge.accessGranted = true;
    await controller.refreshNotificationAccess();
    expect(controller.hasNotificationSource, isTrue);
    expect(controller.notificationAccessGranted, isTrue);
  });

  test('openNotificationAccessSettings проксируется в мост', () async {
    await controller.openNotificationAccessSettings();
    expect(bridge.openSettingsCalls, 1);
  });

  test('ошибка проверки доступа попадает в lastError', () async {
    bridge.accessError = StateError('канал недоступен');
    await controller.refreshNotificationAccess();
    expect(controller.lastError, contains('Не удалось проверить доступ'));
  });

  test('native sent журналируется без повторной отправки из Dart', () async {
    await connect();
    bridge.emit(
      systemNotification(
        dispatchStatus: 'sent',
        notificationKey: '0|org.telegram.messenger|42',
        contentHash: '0123abcd',
      ),
    );
    await pumpEventQueue();

    expect(transport.sentNotifications, isEmpty);
    expect(controller.log.first.message, contains('отправлено на часы'));
    expect(
      controller.log.first.detail,
      contains('0|org.telegram.messenger|42'),
    );
    expect(controller.log.first.detail, contains('hash 0123abcd'));
    expect(controller.log.first.detail, isNot(contains('Привет')));
  });

  test('native filtered журналируется без текста сообщения', () async {
    await connect();
    bridge.emit(
      systemNotification(
        appId: PushAppId.other,
        title: 'MAX',
        dispatchStatus: 'filtered',
      ),
    );
    await pumpEventQueue();

    expect(transport.sentNotifications, isEmpty);
    expect(controller.log.first.message, contains('категория выключена'));
    expect(controller.log.first.message, isNot(contains('MAX')));
    expect(controller.log.first.detail, contains('appId 16'));
  });

  test('dropped-событие моста журналируется и не уходит на часы', () async {
    await connect();
    bridge.emit(systemNotification(dropped: true, dropReason: 'blank_text'));
    await pumpEventQueue();

    expect(transport.sentNotifications, isEmpty);
    expect(controller.log.first.message, contains('отброшено мостом'));
    expect(controller.log.first.message, contains('blank_text'));
    expect(controller.log.first.message, isNot(contains('Привет')));
  });

  test('native error попадает в lastError, а не в зону', () async {
    await connect();
    bridge.emit(
      systemNotification(dispatchStatus: 'error', error: 'GATT закрыт'),
    );
    await pumpEventQueue();

    expect(controller.lastError, contains('не доставлено'));
    expect(controller.lastError, contains('GATT закрыт'));
  });

  test(
    'событие без диагностического статуса не отправляется повторно',
    () async {
      await connect();
      bridge.emit(systemNotification());
      await pumpEventQueue();

      expect(transport.sentNotifications, isEmpty);
    },
  );

  test('настройки категорий синхронизируются с нативным мостом', () async {
    await connect();
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(
        incomingCalls: true,
        sms: true,
        messengers: true,
        otherApps: true,
      ),
    );
    await pumpEventQueue();

    final synced = bridge.syncedSettings.last;
    expect(synced.incomingCalls, isTrue);
    expect(synced.sms, isTrue);
    expect(synced.messengers, isTrue);
    expect(synced.otherApps, isTrue);
  });

  test('Telegram включается отдельно и синхронизируется с Android', () async {
    await connect();

    expect(
      await controller.setNotificationAppEnabled(PushAppId.telegram, true),
      isTrue,
    );

    final settings = controller.notificationSettings;
    expect(settings.enabledAppIds, {PushAppId.telegram});
    expect(settings.isAppEnabled(PushAppId.telegram), isTrue);
    expect(settings.isAppEnabled(PushAppId.whatsapp), isFalse);
    await pumpEventQueue();
    expect(bridge.syncedSettings.last.enabledAppIds, {PushAppId.telegram});
    final command = transport.sentCommands
        .whereType<SetNotificationSettingsCommand>()
        .single;
    expect(command.settings.enabledAppIds, {PushAppId.telegram});
  });

  test('начальные настройки: звонки и SMS выключены', () {
    final initial = controller.notificationSettings;
    expect(initial.incomingCalls, isFalse);
    expect(initial.sms, isFalse);
  });

  test('updateNotificationSettings применяет настройки и шлёт 0x60', () async {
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
  });

  test('dispose отписывается от моста', () async {
    controller.dispose();
    controllerDisposed = true;
    bridge.emit(systemNotification(dispatchStatus: 'sent'));
    await pumpEventQueue();

    expect(transport.sentNotifications, isEmpty);
  });
}
