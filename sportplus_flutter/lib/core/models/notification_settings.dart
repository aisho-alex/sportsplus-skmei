/// Настройки уведомлений, которые отправляются на часы.
class NotificationSettings {
  const NotificationSettings({
    required this.enabled,
    required this.incomingCalls,
    required this.sms,
    required this.messengers,
    required this.otherApps,
    required this.vibration,
    this.enabledAppIds,
  });

  /// Стартовое состояние: звонки и SMS выключены, пока пользователь не
  /// выдал телефонные разрешения и не включил их явно — иначе UI и маска
  /// часов обещали бы неработающую пересылку.
  const NotificationSettings.initial()
    : enabled = true,
      incomingCalls = false,
      sms = false,
      messengers = false,
      otherApps = false,
      vibration = true,
      enabledAppIds = null;

  final bool enabled;
  final bool incomingCalls;
  final bool sms;

  /// Мессенджеры с собственной иконкой на часах (appId 2..15).
  final bool messengers;

  /// «Прочие» приложения без своей категории (appId 16) — MAX, банки и т.п.
  final bool otherApps;
  final bool vibration;

  /// Выбранные приложения (appId 2..16). `null` — старые настройки категориями;
  /// пустой набор — пользователь явно запретил уведомления всех приложений.
  final Set<int>? enabledAppIds;

  bool isAppEnabled(int appId) {
    final selected = enabledAppIds;
    if (selected != null) return selected.contains(appId);
    return appId == 16 ? otherApps : messengers;
  }

  NotificationSettings copyWith({
    bool? enabled,
    bool? incomingCalls,
    bool? sms,
    bool? messengers,
    bool? otherApps,
    bool? vibration,
    Set<int>? enabledAppIds,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      incomingCalls: incomingCalls ?? this.incomingCalls,
      sms: sms ?? this.sms,
      messengers: messengers ?? this.messengers,
      otherApps: otherApps ?? this.otherApps,
      vibration: vibration ?? this.vibration,
      enabledAppIds: enabledAppIds ?? this.enabledAppIds,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NotificationSettings &&
        other.enabled == enabled &&
        other.incomingCalls == incomingCalls &&
        other.sms == sms &&
        other.messengers == messengers &&
        other.otherApps == otherApps &&
        other.vibration == vibration &&
        _sameAppIds(other.enabledAppIds, enabledAppIds);
  }

  static bool _sameAppIds(Set<int>? left, Set<int>? right) {
    if (identical(left, right)) return true;
    if (left == null || right == null || left.length != right.length) {
      return false;
    }
    return left.containsAll(right);
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    incomingCalls,
    sms,
    messengers,
    otherApps,
    vibration,
    enabledAppIds == null ? null : Object.hashAllUnordered(enabledAppIds!),
  );
}
