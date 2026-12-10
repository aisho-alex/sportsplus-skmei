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
    this.enabledOtherPackages,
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
      enabledAppIds = null,
      enabledOtherPackages = null;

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

  /// Разрешённые пакеты для «прочих» приложений (appId 16).
  ///
  /// `null` — режим «все прочие» (совместимость со старыми настройками);
  /// пустой набор — категория включена, но ни один пакет не разрешён;
  /// непустой набор — allowlist конкретных Android package name.
  final Set<String>? enabledOtherPackages;

  bool isAppEnabled(int appId) {
    final selected = enabledAppIds;
    if (selected != null) return selected.contains(appId);
    return appId == 16 ? otherApps : messengers;
  }

  /// Разрешена ли доставка уведомления из [packageName] с кодом [appId].
  ///
  /// Категория должна быть включена в любом случае, поэтому выключение
  /// «прочих» не обходится сохранённым выбором пакетов. Для appId 16 при
  /// явном [enabledOtherPackages] пакет должен входить в набор; `null`
  /// разрешает любой пакет.
  bool isPackageEnabled(int appId, String packageName) {
    if (!isAppEnabled(appId)) return false;
    if (appId != 16) return true;
    final allowed = enabledOtherPackages;
    return allowed == null || allowed.contains(packageName);
  }

  /// Копия с изменёнными полями.
  ///
  /// Nullable-поля [enabledAppIds] и [enabledOtherPackages] по умолчанию не
  /// меняются: `null` в качестве аргумента означает «оставить как есть».
  /// Для явного сброса в `null` (режимы «все приложения»/«все прочие»)
  /// используйте [clearEnabledAppIds] и [clearEnabledOtherPackages].
  NotificationSettings copyWith({
    bool? enabled,
    bool? incomingCalls,
    bool? sms,
    bool? messengers,
    bool? otherApps,
    bool? vibration,
    Set<int>? enabledAppIds,
    Set<String>? enabledOtherPackages,
    bool clearEnabledAppIds = false,
    bool clearEnabledOtherPackages = false,
  }) {
    assert(
      !(clearEnabledAppIds && enabledAppIds != null),
      'Укажите либо enabledAppIds, либо clearEnabledAppIds',
    );
    assert(
      !(clearEnabledOtherPackages && enabledOtherPackages != null),
      'Укажите либо enabledOtherPackages, либо clearEnabledOtherPackages',
    );
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      incomingCalls: incomingCalls ?? this.incomingCalls,
      sms: sms ?? this.sms,
      messengers: messengers ?? this.messengers,
      otherApps: otherApps ?? this.otherApps,
      vibration: vibration ?? this.vibration,
      enabledAppIds: clearEnabledAppIds
          ? null
          : (enabledAppIds ?? this.enabledAppIds),
      enabledOtherPackages: clearEnabledOtherPackages
          ? null
          : (enabledOtherPackages ?? this.enabledOtherPackages),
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
        _sameSet(other.enabledAppIds, enabledAppIds) &&
        _sameSet(other.enabledOtherPackages, enabledOtherPackages);
  }

  static bool _sameSet<T>(Set<T>? left, Set<T>? right) {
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
    enabledOtherPackages == null
        ? null
        : Object.hashAllUnordered(enabledOtherPackages!),
  );
}
