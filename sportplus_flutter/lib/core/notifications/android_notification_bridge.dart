/// Мост системных уведомлений Android → часы Sports+/Skmei.
///
/// Android-сторона — `NotificationBridgeService`
/// (`android/app/src/main/kotlin/com/sportplus/sportplus/NotificationBridgeService.kt`):
/// NotificationListenerService извлекает `android.title`/`android.text` и
/// package name и маппит пакет на appId 0..16 по таблице оригинала
/// (`reverse/protocol/notifications.md` §3). Здесь appId уже совпадает с
/// [PushAppId], так что событие можно напрямую передавать в
/// `PushMessages.notifyEvent` / `PushMessages.textFrames`.
///
/// Ограничения:
/// - уведомления до подписки Dart буферизуются в памяти процесса
///   (до 100 штук, при переполнении старые отбрасываются); после сворачивания
///   процесс удерживает WatchConnectionService, при принудительной остановке
///   буфер и BLE-соединение теряются;
/// - appId 0 (входящий звонок) публикует [NotificationBridgeService] через
///   PhoneStateListener (регистрация — после выдачи READ_PHONE_STATE /
///   READ_CALL_LOG, см. `refreshCallStateListener` и
///   `NotificationPermissions.ensureCallPermissions`), appId 1 (SMS) —
///   манифестный `SmsReceiver`; у обоих `packageName` синтетический
///   (`sportplus.telephony.call` / `sportplus.telephony.sms`);
/// - отправка на часы (0x4D + текстовые кадры) — забота вызывающего кода,
///   мост только доставляет события.
library;

import 'package:flutter/services.dart';

import '../protocol/push_messages.dart';

/// Одно системное уведомление, отображённое на appId Sports+.
class AndroidNotification {
  const AndroidNotification({
    required this.appId,
    required this.title,
    required this.text,
    required this.packageName,
    required this.postedAt,
  });

  /// Код приложения-источника, 0..16 — константы [PushAppId].
  final int appId;

  /// `android.title`; может быть пустым (кроме WhatsApp — там фильтруется).
  final String title;

  /// `android.text`; пустым не бывает — такие уведомления отфильтрованы.
  final String text;

  /// Пакет-источник уведомления.
  final String packageName;

  /// Время публикации уведомления системой.
  final DateTime postedAt;

  factory AndroidNotification.fromMap(Map<Object?, Object?> map) {
    return AndroidNotification(
      appId: map['appId'] as int,
      title: map['title'] as String? ?? '',
      text: map['text'] as String? ?? '',
      packageName: map['packageName'] as String? ?? '',
      postedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['postedAtMillis'] as int?) ?? 0,
      ),
    );
  }

  @override
  String toString() =>
      'AndroidNotification(appId: $appId, package: $packageName, '
      'title: $title)';
}

/// Typed-контракт источника системных уведомлений для контроллера.
///
/// Позволяет подставлять fake-реализацию в тестах и не создавать
/// platform-каналы на десктопе, где их нет.
abstract interface class NotificationBridge {
  /// Поток системных уведомлений, отображённых на appId Sports+.
  Stream<AndroidNotification> get notifications;

  /// Выдан ли приложению доступ к уведомлениям (Notification access).
  Future<bool> isNotificationAccessEnabled();

  /// Открывает системный экран «Доступ к уведомлениям».
  Future<void> openNotificationAccessSettings();
}

/// Каналы к [NotificationBridgeService] и проверка доступа к уведомлениям.
class AndroidNotificationBridge implements NotificationBridge {
  AndroidNotificationBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _method = methodChannel ?? const MethodChannel(kAccessChannelName),
       _events = eventChannel ?? const EventChannel(kEventsChannelName);

  static const String kAccessChannelName =
      'com.sportplus.sportplus/notification_access';
  static const String kEventsChannelName =
      'com.sportplus.sportplus/notification_events';

  final MethodChannel _method;
  final EventChannel _events;

  Stream<AndroidNotification>? _notifications;

  /// Поток уведомлений. Широковещательный; подписка запускает сброс
  /// буфера, накопленного на нативной стороне до первого слушателя.
  @override
  Stream<AndroidNotification> get notifications => _notifications ??= _events
      .receiveBroadcastStream()
      .map((event) => AndroidNotification.fromMap(event as Map));

  /// Выдан ли приложению доступ к уведомлениям (Notification access).
  @override
  Future<bool> isNotificationAccessEnabled() async =>
      await _method.invokeMethod<bool>('isNotificationAccessEnabled') ?? false;

  /// Открывает системный экран «Доступ к уведомлениям».
  @override
  Future<void> openNotificationAccessSettings() =>
      _method.invokeMethod<void>('openNotificationAccessSettings');

  /// Просит нативную сторону перепроверить READ_PHONE_STATE/READ_CALL_LOG
  /// и включить прослушку входящих звонков (appId 0).
  ///
  /// Нужен после выдачи разрешений звонков в рантайме (баг: UI оставался
  /// disabled, потому что listener регистрировался только при создании
  /// сервиса). `false` — сервис не поднят системой (нет notification
  /// access) или разрешений всё ещё нет; регистрация тогда произойдёт сама
  /// при следующем подключении сервиса.
  Future<bool> refreshCallStateListener() async =>
      await _method.invokeMethod<bool>('refreshCallStateListener') ?? false;
}
