import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/transport/mock_ble_transport.dart';
import 'package:sportplus/core/transport/transport_factory.dart';

void main() {
  // Тесты выполняются на Linux-хосте: реальный BLE-транспорт должен
  // выбираться только на Android, здесь — mock.
  test('на не-Android платформе фабрика возвращает mock-транспорт', () {
    final transport = createPlatformTransport();
    expect(transport, isA<MockBleTransport>());
    expect(transport.isMock, isTrue);
  });
}
