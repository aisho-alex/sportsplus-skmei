import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

void main() {
  test('временный разрыв показывает reconnect и не создаёт ошибку', () async {
    final transport = FakeTransport();
    final controller = AppController(transport: transport);
    addTearDown(controller.dispose);
    await controller.initialize();
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();

    transport.emit(
      const WatchDisconnected(
        reason: 'Соединение с часами разорвано',
        reconnectScheduled: true,
      ),
    );
    await pumpEventQueue();

    expect(controller.linkState, WatchLinkState.reconnecting);
    expect(controller.isConnecting, isTrue);
    expect(controller.isConnected, isFalse);
    expect(controller.lastError, isNull);
    expect(controller.lastDevice, FakeTransport.device);
    expect(
      controller.log.any(
        (entry) =>
            entry.message.contains('переподключение') &&
            entry.detail == 'Соединение с часами разорвано',
      ),
      isTrue,
    );

    await controller.disconnect();
    await pumpEventQueue();

    expect(controller.linkState, WatchLinkState.disconnected);
    expect(controller.lastDevice, isNull);
  });
}
