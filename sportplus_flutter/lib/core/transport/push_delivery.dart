/// Режим push-уведомлений конкретных часов и план записи одного
/// уведомления.
///
/// Skmei 1301 (и, вероятно, другие простые модели) присылает в ответ на
/// 0x62 конфигурацию с `messagePush == false`: текст на такие часы не
/// принимается, поддерживается только звуковое/вибро-событие `0x4D`.
/// Поэтому событие отправляется всегда, а текстовые кадры `0x70 + appId` —
/// только при `messagePush == true` (`reverse/protocol/notifications.md` §2).
///
/// Логика вынесена из `AndroidBleTransport`, чтобы её можно было проверить
/// без BLE-платформы.
library;

import 'dart:typed_data';

import '../models/push_notification.dart';
import '../protocol/packets.dart';

/// Состояние поддержки текста, полученное из [DeviceConfigPacket] при
/// handshake.
///
/// По умолчанию текст выключен: если конфигурация не пришла или запрос
/// завершился ошибкой, транспорт обязан работать в режиме «только звук».
class WatchPushSupport {
  bool _messagePush = false;

  /// `DeviceConfigPacket.messagePush`; false, пока конфигурация не получена.
  bool get messagePush => _messagePush;

  /// Сбрасывает режим в безопасное значение перед новым handshake.
  void reset() => _messagePush = false;

  /// Применяет конфигурацию; `null` (нет ответа) оставляет режим выключенным.
  void apply(DeviceConfigPacket? config) {
    _messagePush = config?.messagePush ?? false;
  }
}

/// Кадры одного уведомления, подготовленные к записи в `0xFFF6`.
class PushDeliveryPlan {
  PushDeliveryPlan._({
    required this.eventFrame,
    required this.textFrames,
    required this.textEnabled,
  });

  /// Строит план: кадр-событие `0x4D` присутствует всегда, текстовые кадры —
  /// только при [messagePush]. Codec [PushMessages] не меняется.
  factory PushDeliveryPlan.forNotification(
    PushNotification notification, {
    required bool messagePush,
  }) {
    return PushDeliveryPlan._(
      eventFrame: notification.eventFrame(),
      textFrames: messagePush ? notification.textFrames() : const <Uint8List>[],
      textEnabled: messagePush,
    );
  }

  /// Кадр-событие `0x4D`; отправляется в любом режиме.
  final Uint8List eventFrame;

  /// Текстовые кадры `0x70 + appId`; пусто в режиме «только звук».
  final List<Uint8List> textFrames;

  /// `true`, если часы поддерживают текст (`messagePush == true`).
  final bool textEnabled;

  /// `true`, если будет отправлен только кадр-событие.
  bool get soundOnly => !textEnabled;
}
