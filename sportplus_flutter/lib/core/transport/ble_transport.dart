import '../commands/watch_command.dart';
import '../models/push_notification.dart';
import '../models/watch_device.dart';
import 'ble_event.dart';

/// Абстракция BLE-транспорта.
///
/// UI и контроллер работают только с этими методами и [BleEvent].
/// Реальная реализация — `AndroidBleTransport`, использующая нативный
/// `WatchConnectionService`; кодирование команд — `core/protocol`.
abstract interface class BleTransport {
  Stream<BleEvent> get events;

  /// `true`, если транспорт имитирует обмен и не работает с реальными часами.
  bool get isMock;

  Future<void> startScan();

  Future<void> stopScan();

  Future<void> connect(WatchDevice device);

  Future<void> disconnect();

  Future<void> send(WatchCommand command);

  /// Передача одного push-уведомления на часы: кадр-событие `0x4D` —
  /// всегда, затем текстовые кадры `0x70 + appId` — если часы сообщили
  /// `messagePush=true` или вернули известное нулевое эхо конфигурации 0x62.
  /// Для совместимости Telegram и «прочие» доставляются через appId WeChat.
  ///
  /// Fire-and-forget: протокол не предусматривает подтверждения доставки,
  /// поэтому Future завершается после записи кадров в канал, а не после
  /// реакции часов. При разрыве соединения недоставленный хвост отменяется.
  Future<void> sendNotification(PushNotification notification);

  Future<void> dispose();
}
