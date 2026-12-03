import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/push_notification.dart';
import 'package:sportplus/core/protocol/packets.dart';
import 'package:sportplus/core/protocol/push_messages.dart';
import 'package:sportplus/core/transport/push_delivery.dart';

const _configWithText = DeviceConfigPacket(
  deviceType: 1,
  messagePush: true,
  sportUi: 0,
  sleepUi: 0,
  heartRateUi: 0,
  outsitRemind: false,
  brightSwitch: false,
  messageExtension: false,
  findDevice: false,
);

const _configSoundOnly = DeviceConfigPacket(
  deviceType: 1,
  messagePush: false,
  sportUi: 0,
  sleepUi: 0,
  heartRateUi: 0,
  outsitRemind: false,
  brightSwitch: false,
  messageExtension: false,
  findDevice: false,
);

const _configEcho = DeviceConfigPacket(
  deviceType: 0,
  messagePush: false,
  sportUi: 0,
  sleepUi: 0,
  heartRateUi: 0,
  outsitRemind: false,
  brightSwitch: false,
  messageExtension: false,
  findDevice: false,
  isRequestEcho: true,
);

void main() {
  group('WatchPushSupport', () {
    test('по умолчанию текст отключён (безопасный режим)', () {
      expect(WatchPushSupport().textEnabled, isFalse);
    });

    test('сохраняет messagePush из конфигурации часов', () {
      final support = WatchPushSupport();

      support.apply(_configWithText);
      expect(support.messagePush, isTrue);

      support.apply(_configSoundOnly);
      expect(support.messagePush, isFalse);
    });

    test('нулевое эхо включает режим совместимости с текстом', () {
      final support = WatchPushSupport()..apply(_configEcho);

      expect(support.messagePush, isFalse);
      expect(support.isEchoCompatibility, isTrue);
      expect(support.textEnabled, isTrue);
    });

    test('отсутствие конфигурации оставляет только звук', () {
      final support = WatchPushSupport()..apply(_configWithText);

      support.apply(null);

      expect(support.messagePush, isFalse);
    });

    test('reset возвращает режим только звука', () {
      final support = WatchPushSupport()..apply(_configWithText);

      support.reset();

      expect(support.messagePush, isFalse);
    });
  });

  group('PushDeliveryPlan', () {
    final notification = PushNotification(
      appId: PushAppId.telegram,
      title: 'Чат',
      body: 'Привет',
    );

    test('messagePush=false: кадр 0x4D есть, текстовых кадров нет', () {
      final plan = PushDeliveryPlan.forNotification(
        notification,
        messagePush: false,
      );

      expect(
        plan.eventFrame,
        orderedEquals(PushMessages.notifyEvent(notification.appId)),
      );
      expect(plan.eventFrame.first, kPushEventOpcode);
      expect(plan.textFrames, isEmpty);
      expect(plan.textEnabled, isFalse);
      expect(plan.soundOnly, isTrue);
    });

    test('messagePush=true: кадр 0x4D и текстовые кадры сообщения', () {
      final plan = PushDeliveryPlan.forNotification(
        notification,
        messagePush: true,
      );
      final expected = PushMessages.textFrames(
        notification.appId,
        title: notification.title,
        body: notification.body,
      );

      expect(
        plan.eventFrame,
        orderedEquals(PushMessages.notifyEvent(notification.appId)),
      );
      expect(plan.textFrames, hasLength(expected.length));
      for (var i = 0; i < expected.length; i++) {
        expect(plan.textFrames[i], orderedEquals(expected[i]));
      }
      expect(plan.textEnabled, isTrue);
      expect(plan.soundOnly, isFalse);
    });

    test('кадр события не зависит от режима текста', () {
      final soundOnly = PushDeliveryPlan.forNotification(
        notification,
        messagePush: false,
      );
      final withText = PushDeliveryPlan.forNotification(
        notification,
        messagePush: true,
      );

      expect(soundOnly.eventFrame, orderedEquals(withText.eventFrame));
    });
  });
}
