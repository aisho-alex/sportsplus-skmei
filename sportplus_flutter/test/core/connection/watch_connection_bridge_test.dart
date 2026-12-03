import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/connection/watch_connection_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(AndroidWatchConnectionBridge.kChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('AndroidWatchConnectionBridge', () {
    test('start отправляет deviceName и возвращает ответ платформы', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });

      final bridge = AndroidWatchConnectionBridge();
      expect(await bridge.start(deviceName: 'SKMEI 1301'), isTrue);

      expect(calls.single.method, 'start');
      expect(calls.single.arguments, {'deviceName': 'SKMEI 1301'});
    });

    test('start без имени устройства передаёт null', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });

      await AndroidWatchConnectionBridge().start();
      expect(calls.single.arguments, {'deviceName': null});
    });

    test('stop вызывает нативный stop', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });

      await AndroidWatchConnectionBridge().stop();
      expect(calls.single.method, 'stop');
    });

    test('isRunning возвращает ответ платформы', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'isRunning');
        return true;
      });
      expect(await AndroidWatchConnectionBridge().isRunning(), isTrue);
    });

    test('проверка и запрос оптимизации используют нативный канал', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'isIgnoringBatteryOptimizations' ? false : null;
      });
      final bridge = AndroidWatchConnectionBridge();

      expect(await bridge.isIgnoringBatteryOptimizations(), isFalse);
      await bridge.requestIgnoreBatteryOptimizations();

      expect(calls.map((call) => call.method), [
        'isIgnoringBatteryOptimizations',
        'requestIgnoreBatteryOptimizations',
      ]);
    });

    test('без нативного ответа start/isRunning дают false', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      final bridge = AndroidWatchConnectionBridge();
      expect(await bridge.start(), isFalse);
      expect(await bridge.isRunning(), isFalse);
    });
  });
}
