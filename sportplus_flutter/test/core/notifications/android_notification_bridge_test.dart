import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/notifications/android_notification_bridge.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const accessChannel = MethodChannel(AndroidNotificationBridge.kAccessChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(accessChannel, null);
  });

  group('AndroidNotificationBridge', () {
    test('isNotificationAccessEnabled и openSettings идут через MethodChannel',
        () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        calls.add(call);
        return call.method == 'isNotificationAccessEnabled' ? true : null;
      });

      final bridge = AndroidNotificationBridge();
      expect(await bridge.isNotificationAccessEnabled(), isTrue);
      await bridge.openNotificationAccessSettings();
      expect(calls.map((c) => c.method),
          ['isNotificationAccessEnabled', 'openNotificationAccessSettings']);
    });

    test('без нативного ответа isNotificationAccessEnabled даёт false',
        () async {
      messenger.setMockMethodCallHandler(accessChannel, (call) async => null);
      expect(await AndroidNotificationBridge().isNotificationAccessEnabled(),
          isFalse);
    });

    test('refreshCallStateListener возвращает ответ платформы', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        calls.add(call);
        return call.method == 'refreshCallStateListener' ? true : null;
      });

      expect(await AndroidNotificationBridge().refreshCallStateListener(),
          isTrue);
      expect(calls.single.method, 'refreshCallStateListener');
    });

    test('без нативного ответа refreshCallStateListener даёт false', () async {
      messenger.setMockMethodCallHandler(accessChannel, (call) async => null);
      expect(await AndroidNotificationBridge().refreshCallStateListener(),
          isFalse);
    });

    test('notifications декодирует событие из EventChannel', () async {
      final bridge = AndroidNotificationBridge();
      final received = <AndroidNotification>[];
      final sub = bridge.notifications.listen(received.add);
      await pumpEventQueue();

      await messenger.handlePlatformMessage(
        AndroidNotificationBridge.kEventsChannelName,
        const StandardMethodCodec().encodeSuccessEnvelope(<String, Object?>{
          'appId': PushAppId.telegram,
          'title': 'Чат',
          'text': 'Привет',
          'packageName': 'org.telegram.messenger',
          'postedAtMillis': 1700000000000,
          'notificationKey': '0|org.telegram.messenger|42',
          'contentHash': '0123abcd',
        }),
        (_) {},
      );
      await pumpEventQueue();

      expect(received, hasLength(1));
      final event = received.single;
      expect(event.appId, PushAppId.telegram);
      expect(event.title, 'Чат');
      expect(event.text, 'Привет');
      expect(event.packageName, 'org.telegram.messenger');
      expect(event.postedAt,
          DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(event.notificationKey, '0|org.telegram.messenger|42');
      expect(event.contentHash, '0123abcd');
      await sub.cancel();
    });

    test('AndroidNotification.fromMap допускает отсутствующие поля', () {
      final event = AndroidNotification.fromMap(const {'appId': 16});
      expect(event.appId, PushAppId.other);
      expect(event.title, isEmpty);
      expect(event.text, isEmpty);
      expect(event.packageName, isEmpty);
      expect(event.postedAt, DateTime.fromMillisecondsSinceEpoch(0));
      expect(event.dropped, isFalse);
      expect(event.dropReason, isNull);
      expect(event.notificationKey, isNull);
      expect(event.contentHash, isNull);
    });

    test('dropped-событие декодируется с признаком и причиной', () async {
      final bridge = AndroidNotificationBridge();
      final received = <AndroidNotification>[];
      final sub = bridge.notifications.listen(received.add);
      await pumpEventQueue();

      await messenger.handlePlatformMessage(
        AndroidNotificationBridge.kEventsChannelName,
        const StandardMethodCodec().encodeSuccessEnvelope(<String, Object?>{
          'appId': PushAppId.other,
          'title': '',
          'text': '',
          'packageName': 'ru.oneme.app',
          'postedAtMillis': 1700000000000,
          'dropped': true,
          'dropReason': 'blank_text',
        }),
        (_) {},
      );
      await pumpEventQueue();

      final event = received.single;
      expect(event.dropped, isTrue);
      expect(event.dropReason, 'blank_text');
      expect(event.packageName, 'ru.oneme.app');
      await sub.cancel();
    });
  });
}
