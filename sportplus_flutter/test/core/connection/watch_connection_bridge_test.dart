import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/connection/watch_connection_bridge.dart';
import 'package:sportplus/core/models/watch_device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(AndroidWatchConnectionBridge.kChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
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

  test('companion status и association используют нативный канал', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'isCompanionDeviceSupported' => true,
        'isCompanionDeviceAssociated' => false,
        'associateCompanionDevice' => true,
        _ => null,
      };
    });
    final bridge = AndroidWatchConnectionBridge();

    expect(await bridge.isCompanionDeviceSupported(), isTrue);
    expect(await bridge.isCompanionDeviceAssociated(), isFalse);
    expect(
      await bridge.associateCompanionDevice(
        const WatchDevice(id: 'AA:BB', name: 'XWatch'),
      ),
      isTrue,
    );
    expect(calls.last.arguments, {'deviceId': 'AA:BB', 'deviceName': 'XWatch'});
  });

  test('отсутствие нативного ответа даёт безопасные значения', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    final bridge = AndroidWatchConnectionBridge();

    expect(await bridge.isIgnoringBatteryOptimizations(), isTrue);
    expect(await bridge.isCompanionDeviceSupported(), isFalse);
    expect(await bridge.isCompanionDeviceAssociated(), isFalse);
  });
}
