import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/connection/watch_connection_backend.dart';
import 'package:sportplus/core/models/push_notification.dart';
import 'package:sportplus/core/models/watch_device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    AndroidWatchConnectionBackend.kChannelName,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(methodChannel, null);
  });

  test('connect и disconnect используют нативный канал', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      calls.add(call);
      return null;
    });
    final backend = AndroidWatchConnectionBackend();

    await backend.connect(const WatchDevice(id: 'AA:BB', name: 'XWatch'));
    await backend.disconnect();

    expect(calls[0].method, 'connect');
    expect(calls[0].arguments, {'deviceId': 'AA:BB', 'deviceName': 'XWatch'});
    expect(calls[1].method, 'disconnect');
  });

  test('snapshot преобразуется в typed map', () async {
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      expect(call.method, 'getState');
      return <String, Object?>{
        'type': 'connectionState',
        'state': 'reconnecting',
      };
    });

    expect(await AndroidWatchConnectionBackend().getState(), {
      'type': 'connectionState',
      'state': 'reconnecting',
    });
  });

  test('однократный будильник передаёт дату и кадр отключения', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      calls.add(call);
      if (call.method == 'getOneTimeAlarms') return <int, int>{1: 1000};
      return null;
    });
    final backend = AndroidWatchConnectionBackend();

    await backend.scheduleOneTimeAlarm(
      slot: 2,
      triggerAt: DateTime.fromMillisecondsSinceEpoch(123456),
      disableFrame: List<int>.filled(16, 0),
    );
    expect(await backend.getOneTimeAlarms(), {1: 1000});
    await backend.cancelOneTimeAlarm(2);

    expect(calls[0].method, 'scheduleOneTimeAlarm');
    expect(calls[0].arguments['slot'], 2);
    expect(calls[0].arguments['triggerAtMillis'], 123456);
    expect(calls[0].arguments['disableFrame'], isA<Uint8List>());
    expect(calls[1].method, 'getOneTimeAlarms');
    expect(calls[2].arguments, {'slot': 2});
  });

  test('кадр передаётся как bytes, push — как структура', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      calls.add(call);
      return null;
    });
    final backend = AndroidWatchConnectionBackend();

    await backend.writeFrame(List<int>.filled(16, 0));
    await backend.sendNotification(
      PushNotification(appId: 16, title: 'Sports+', body: 'Test'),
    );

    expect(calls[0].method, 'writeFrame');
    expect(calls[0].arguments['frame'], isA<Uint8List>());
    expect(calls[1].method, 'sendNotification');
    expect(calls[1].arguments, {
      'appId': 16,
      'title': 'Sports+',
      'body': 'Test',
    });
  });
}
