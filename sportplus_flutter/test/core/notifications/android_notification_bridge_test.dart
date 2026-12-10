import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/notifications/android_notification_bridge.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const accessChannel = MethodChannel(
    AndroidNotificationBridge.kAccessChannelName,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  const settings = NotificationSettings(
    enabled: true,
    incomingCalls: false,
    sms: false,
    messengers: true,
    otherApps: true,
    vibration: true,
  );

  tearDown(() {
    messenger.setMockMethodCallHandler(accessChannel, null);
  });

  group('AndroidNotificationBridge', () {
    test(
      'isNotificationAccessEnabled и openSettings идут через MethodChannel',
      () async {
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(accessChannel, (call) async {
          calls.add(call);
          return call.method == 'isNotificationAccessEnabled' ? true : null;
        });

        final bridge = AndroidNotificationBridge();
        expect(await bridge.isNotificationAccessEnabled(), isTrue);
        await bridge.openNotificationAccessSettings();
        expect(calls.map((c) => c.method), [
          'isNotificationAccessEnabled',
          'openNotificationAccessSettings',
        ]);
      },
    );

    test(
      'без нативного ответа isNotificationAccessEnabled даёт false',
      () async {
        messenger.setMockMethodCallHandler(accessChannel, (call) async => null);
        expect(
          await AndroidNotificationBridge().isNotificationAccessEnabled(),
          isFalse,
        );
      },
    );

    test('refreshCallStateListener возвращает ответ платформы', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        calls.add(call);
        return call.method == 'refreshCallStateListener' ? true : null;
      });

      expect(
        await AndroidNotificationBridge().refreshCallStateListener(),
        isTrue,
      );
      expect(calls.single.method, 'refreshCallStateListener');
    });

    test('без нативного ответа refreshCallStateListener даёт false', () async {
      messenger.setMockMethodCallHandler(accessChannel, (call) async => null);
      expect(
        await AndroidNotificationBridge().refreshCallStateListener(),
        isFalse,
      );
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
      expect(
        event.postedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );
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
      expect(event.filterReason, isNull);
    });

    test('filterReason декодируется, у старых событий остаётся null', () {
      expect(
        AndroidNotification.fromMap(const {
          'appId': 16,
          'dispatchStatus': 'filtered',
          'filterReason': 'package',
        }).filterReason,
        'package',
      );
      expect(
        AndroidNotification.fromMap(const {
          'appId': 16,
          'dispatchStatus': 'filtered',
        }).filterReason,
        isNull,
      );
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

    test('syncSettings передаёт allowlist «прочих» отсортированным', () async {
      MethodCall? received;
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        received = call;
        return null;
      });

      await AndroidNotificationBridge().syncSettings(
        settings.copyWith(
          enabledOtherPackages: {'ru.oneme.app', 'com.example.bank'},
        ),
      );

      expect(received!.method, 'syncNotificationSettings');
      final args = received!.arguments as Map<Object?, Object?>;
      expect(args['otherApps'], isTrue);
      expect(args['enabledOtherPackages'], <String>[
        'com.example.bank',
        'ru.oneme.app',
      ]);
    });

    test('syncSettings различает null и пустой набор пакетов', () async {
      final payloads = <Map<Object?, Object?>>[];
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        if (call.method == 'syncNotificationSettings') {
          payloads.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      });
      final bridge = AndroidNotificationBridge();

      await bridge.syncSettings(settings);
      await bridge.syncSettings(
        settings.copyWith(enabledOtherPackages: <String>{}),
      );

      expect(payloads[0]['enabledOtherPackages'], isNull);
      expect(payloads[1]['enabledOtherPackages'], isEmpty);
    });

    test('listNotificationApps декодирует ответ нативного канала', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(accessChannel, (call) async {
        calls.add(call);
        if (call.method == 'listNotificationApps') {
          return <Map<String, Object?>>[
            {
              'packageName': 'ru.oneme.app',
              'label': 'MAX',
              'appId': PushAppId.other,
            },
            {
              'packageName': 'com.example.bank',
              'label': 'Банк',
              'appId': PushAppId.other,
            },
          ];
        }
        return null;
      });

      final apps = await AndroidNotificationBridge().listNotificationApps();

      expect(calls.single.method, 'listNotificationApps');
      expect(apps, hasLength(2));
      expect(apps.first.packageName, 'ru.oneme.app');
      expect(apps.first.label, 'MAX');
      expect(apps.first.appId, PushAppId.other);
      expect(apps.last.packageName, 'com.example.bank');
    });

    test('listNotificationApps без ответа даёт пустой список', () async {
      messenger.setMockMethodCallHandler(accessChannel, (call) async => null);

      expect(await AndroidNotificationBridge().listNotificationApps(), isEmpty);
    });

    test('NotificationAppInfo.fromMap допускает неполную запись', () {
      final app = NotificationAppInfo.fromMap(const {
        'packageName': 'ru.oneme.app',
      });

      expect(app.packageName, 'ru.oneme.app');
      expect(app.label, 'ru.oneme.app');
      expect(app.appId, PushAppId.other);
    });
  });
}
