import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

import '../helpers/test_fakes.dart';

void main() {
  late FakeTransport transport;
  late AppController controller;
  var controllerDisposed = false;

  setUp(() {
    controllerDisposed = false;
    transport = FakeTransport();
    controller = AppController(
      transport: transport,
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
  });

  tearDown(() {
    if (!controllerDisposed) controller.dispose();
  });

  Future<void> connect() async {
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
  }

  test(
    'sendTestNotification отправляет выбранный appId и возвращает true',
    () async {
      await connect();

      final sent = await controller.sendTestNotification(PushAppId.weChat);

      expect(sent, isTrue);
      final notification = transport.sentNotifications.single;
      expect(notification.appId, PushAppId.weChat);
      expect(notification.title, 'Sports+');
      expect(notification.body, 'Test');
    },
  );

  test('граничные appId 0 и 16 допустимы', () async {
    await connect();

    expect(await controller.sendTestNotification(kPushMinAppId), isTrue);
    expect(await controller.sendTestNotification(kPushMaxAppId), isTrue);

    expect(transport.sentNotifications.map((n) => n.appId), [
      kPushMinAppId,
      kPushMaxAppId,
    ]);
  });

  test('диагностика обходит фильтры категорий и мастер-выключатель', () async {
    await connect();
    // Все переключатели выключены: обычный путь уведомление отбросил бы,
    // диагностический — нет.
    await controller.updateNotificationSettings(
      controller.notificationSettings.copyWith(
        enabled: false,
        incomingCalls: false,
        sms: false,
        messengers: false,
      ),
    );
    expect(controller.notificationSettings.enabled, isFalse);
    expect(controller.notificationSettings.incomingCalls, isFalse);
    expect(controller.notificationSettings.sms, isFalse);
    expect(controller.notificationSettings.messengers, isFalse);

    for (final appId in [
      PushAppId.incomingCall,
      PushAppId.sms,
      PushAppId.weChat,
      PushAppId.other,
    ]) {
      expect(await controller.sendTestNotification(appId), isTrue);
    }

    expect(transport.sentNotifications.map((n) => n.appId), [
      PushAppId.incomingCall,
      PushAppId.sms,
      PushAppId.weChat,
      PushAppId.other,
    ]);
  });

  test('без подключения отправки нет, ошибка в lastError', () async {
    final sent = await controller.sendTestNotification(PushAppId.weChat);

    expect(sent, isFalse);
    expect(transport.sentNotifications, isEmpty);
    expect(controller.lastError, contains('Сначала подключите часы'));
  });

  test('appId вне 0..16 отклоняется без отправки', () async {
    await connect();

    for (final appId in [-1, 17]) {
      final sent = await controller.sendTestNotification(appId);
      expect(sent, isFalse, reason: 'appId $appId');
      expect(controller.lastError, contains('appId: $appId'));
    }
    expect(transport.sentNotifications, isEmpty);
  });

  test('ошибка транспорта возвращает false и попадает в lastError', () async {
    await connect();
    transport.sendError = StateError('канал записи закрыт');

    final sent = await controller.sendTestNotification(PushAppId.sms);

    expect(sent, isFalse);
    expect(controller.lastError, contains('appId ${PushAppId.sms}'));
    expect(controller.lastError, contains('не доставлено'));
  });

  test('после disconnect диагностика не отправляется', () async {
    await connect();
    await controller.disconnect();
    await pumpEventQueue();

    final sent = await controller.sendTestNotification(PushAppId.weChat);

    expect(sent, isFalse);
    expect(transport.sentNotifications, isEmpty);
  });
}
