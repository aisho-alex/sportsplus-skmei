import 'dart:typed_data';

import '../protocol/push_messages.dart';

/// Одно push-уведомление телефон → часы (Sports+ 1.93.240823).
///
/// Соответствует тройке `(appId, title, text)` оригинала
/// (`NotificationService.java:29–77` → `y1.b.f(appId, title, text)`).
/// Кодирование кадров — [PushMessages]; очередь, пауза 50 мс между
/// текстовыми кадрами и отмена при разрыве — ответственность транспорта.
class PushNotification {
  /// appId по умолчанию — 16 («прочие»), как для неопознанных пакетов в
  /// оригинале (`notifications.md` §3). Нативная доставка на Skmei 1301
  /// заменяет этот исходный appId на WeChat; базовый кодек сохраняет 0x80.
  factory PushNotification({
    int appId = PushAppId.other,
    String title = '',
    required String body,
  }) {
    if (appId < kPushMinAppId || appId > kPushMaxAppId) {
      throw ArgumentError.value(
        appId,
        'appId',
        'должен быть $kPushMinAppId..$kPushMaxAppId',
      );
    }
    // Пустой body оригинал отбрасывает молча (`y1/b.java:209–211`) —
    // на уровне модели это ошибка вызывающего кода.
    if (body.isEmpty) {
      throw ArgumentError.value(body, 'body', 'не должен быть пустым');
    }
    return PushNotification._(appId: appId, title: title, body: body);
  }

  const PushNotification._({
    required this.appId,
    required this.title,
    required this.body,
  });

  /// Код приложения-источника, 0..16 (`PushAppId`).
  final int appId;

  /// Заголовок; пустая строка — уведомление без заголовка (шлётся только body).
  final String title;

  /// Текст уведомления; непустой.
  final String body;

  /// Короткая подпись для журнала: title, а при его отсутствии — body.
  String get label => title.isEmpty ? body : title;

  /// Кадр-событие `0x4D` — шлётся один раз перед текстовыми кадрами.
  Uint8List eventFrame() => PushMessages.notifyEvent(appId);

  /// Текстовые кадры `0x70 + appId` с маркировкой конца сообщения.
  List<Uint8List> textFrames() =>
      PushMessages.textFrames(appId, title: title, body: body);

  @override
  String toString() => 'PushNotification(appId: $appId, title: $title)';
}
