/// Мост системных уведомлений Android → часы Sports+/Skmei.
///
/// Android-сторона — `NotificationBridgeService`
/// (`android/app/src/main/kotlin/com/sportplus/sportplus/NotificationBridgeService.kt`):
/// NotificationListenerService извлекает `android.title` и текст каскадом
/// (`android.text` → `android.bigText` → MessagingStyle →
/// `android.textLines` → `android.subText` → title) и маппит пакет на appId
/// 0..16 по таблице Sports+;
/// MAX (`ru.oneme.app`) явно отображён на appId 16 («прочие»). Здесь appId
/// уже совпадает с [PushAppId], поэтому исходная категория сохраняется для
/// фильтров и журнала; при доставке на Skmei 1301 appId 16 заменяется на WeChat.
///
/// Доставка выполняется нативным `WatchNotificationDispatcher`: Flutter
/// получает только диагностические события sent/filtered/error. До подписки
/// UI буферизуются до 100 диагностических записей; сами уведомления на часы
/// в Dart не буферизуются и не отправляются повторно.
library;

import 'package:flutter/services.dart';

import '../models/notification_settings.dart';
import '../protocol/push_messages.dart';

/// Одно системное уведомление, отображённое на appId Sports+.
class AndroidNotification {
  const AndroidNotification({
    required this.appId,
    required this.title,
    required this.text,
    required this.packageName,
    required this.postedAt,
    this.dropped = false,
    this.dropReason,
    this.notificationKey,
    this.contentHash,
    this.dispatchStatus,
    this.error,
    this.filterReason,
  });

  /// Код приложения-источника, 0..16 — константы [PushAppId].
  final int appId;

  /// `android.title`; может быть пустым (кроме WhatsApp — там фильтруется).
  final String title;

  /// Текст уведомления, извлечённый каскадом (EXTRA_TEXT → EXTRA_BIG_TEXT →
  /// MessagingStyle → EXTRA_TEXT_LINES → EXTRA_SUB_TEXT → title). У
  /// доставляемых событий пустым не бывает — такие отфильтрованы мостом;
  /// у [dropped]-событий пуст.
  final String text;

  /// Пакет-источник уведомления.
  final String packageName;

  /// Время публикации уведомления системой.
  final DateTime postedAt;

  /// `true` — мост отбросил уведомление (см. [dropReason]). Такие события
  /// только журналируются и на часы не отправляются.
  final bool dropped;

  /// Причина отброса: `ongoing`, `group_summary` или `blank_text`.
  final String? dropReason;

  /// Стабильный ключ Android-уведомления для диагностики повторных публикаций.
  final String? notificationKey;

  /// Первые 32 бита SHA-256 содержимого; сам текст в диагностику не входит.
  final String? contentHash;
  final String? dispatchStatus;
  final String? error;

  /// Причина фильтрации для [dispatchStatus] `filtered`: `category` —
  /// выключена категория, `package` — пакет не выбран в «Прочих».
  /// У старых событий причины может не быть.
  final String? filterReason;

  factory AndroidNotification.fromMap(Map<Object?, Object?> map) {
    return AndroidNotification(
      appId: map['appId'] as int,
      title: map['title'] as String? ?? '',
      text: map['text'] as String? ?? '',
      packageName: map['packageName'] as String? ?? '',
      postedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['postedAtMillis'] as int?) ?? 0,
      ),
      dropped: map['dropped'] as bool? ?? false,
      dropReason: map['dropReason'] as String?,
      notificationKey: map['notificationKey'] as String?,
      contentHash: map['contentHash'] as String?,
      dispatchStatus: map['dispatchStatus'] as String?,
      error: map['error'] as String?,
      filterReason: map['filterReason'] as String?,
    );
  }

  @override
  String toString() =>
      'AndroidNotification(appId: $appId, package: $packageName, '
      'title: $title, dropped: $dropped)';
}

/// Приложение, доступное для выбора в категории «Прочие».
class NotificationAppInfo {
  const NotificationAppInfo({
    required this.packageName,
    required this.label,
    required this.appId,
  });

  factory NotificationAppInfo.fromMap(Map<Object?, Object?> map) {
    final packageName = map['packageName'] as String? ?? '';
    return NotificationAppInfo(
      packageName: packageName,
      label: map['label'] as String? ?? packageName,
      appId: map['appId'] as int? ?? PushAppId.other,
    );
  }

  /// Android package name источника уведомлений.
  final String packageName;

  /// Человекочитаемое название приложения из PackageManager.
  final String label;

  /// Код Sports+, в который мост отображает пакет; для «прочих» — 16.
  final int appId;

  @override
  String toString() =>
      'NotificationAppInfo(package: $packageName, label: $label, '
      'appId: $appId)';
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

  /// Приложения с launcher-активностью для выбора в «Прочих».
  Future<List<NotificationAppInfo>> listNotificationApps();

  Future<void> syncSettings(NotificationSettings settings);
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

  /// Загружает launchable-приложения, сгруппированные нативным мостом.
  ///
  /// Пустой ответ (и `null` от платформы) означает, что список недоступен.
  @override
  Future<List<NotificationAppInfo>> listNotificationApps() async {
    final raw = await _method.invokeMethod<List<Object?>>(
      'listNotificationApps',
    );
    if (raw == null) return const <NotificationAppInfo>[];
    return <NotificationAppInfo>[
      for (final item in raw)
        if (item is Map) NotificationAppInfo.fromMap(item),
    ];
  }

  @override
  Future<void> syncSettings(NotificationSettings settings) =>
      _method.invokeMethod<void>('syncNotificationSettings', <String, Object?>{
        'enabled': settings.enabled,
        'incomingCalls': settings.incomingCalls,
        'sms': settings.sms,
        'messengers': settings.messengers,
        'otherApps': settings.otherApps,
        'enabledAppIds': settings.enabledAppIds == null
            ? null
            : (settings.enabledAppIds!.toList()..sort()),
        'enabledOtherPackages': settings.enabledOtherPackages == null
            ? null
            : (settings.enabledOtherPackages!.toList()..sort()),
      });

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
