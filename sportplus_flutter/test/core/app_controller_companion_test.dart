import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';

import '../helpers/test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'companion status обновляется и association запускается для часов',
    () async {
      final transport = FakeTransport();
      final bridge = FakeWatchConnectionBridge()
        ..companionSupported = true
        ..companionAssociated = false;
      final controller = AppController(
        transport: transport,
        watchConnectionBridge: bridge,
      )..initialize();
      addTearDown(controller.dispose);

      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      expect(controller.companionDeviceSupported, isTrue);
      expect(controller.companionDeviceAssociated, isFalse);

      await controller.associateCompanionDevice();

      expect(bridge.associatedDevices, [FakeTransport.device]);
      expect(controller.companionDeviceAssociated, isTrue);
    },
  );

  test('отмена системного диалога не разрывает обычное подключение', () async {
    final transport = FakeTransport();
    final bridge = FakeWatchConnectionBridge()
      ..companionSupported = true
      ..associationResult = false;
    final controller = AppController(
      transport: transport,
      watchConnectionBridge: bridge,
    )..initialize();
    addTearDown(controller.dispose);
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();

    await controller.associateCompanionDevice();

    expect(controller.companionDeviceAssociated, isFalse);
    expect(controller.isConnected, isTrue);
    expect(controller.lastError, isNull);
  });
}
