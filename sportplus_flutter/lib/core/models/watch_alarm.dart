/// Будильник на часах. Дни недели — ISO: 1 — понедельник, 7 — воскресенье.
class WatchAlarm {
  const WatchAlarm({
    required this.id,
    required this.hour,
    required this.minute,
    required this.enabled,
    required this.weekdays,
    this.oneTimeAt,
  });

  final String id;
  final int hour;
  final int minute;
  final bool enabled;
  final Set<int> weekdays;

  /// Дата и время единственного срабатывания; `null` — повтор по дням недели.
  final DateTime? oneTimeAt;

  bool get isOneTime => oneTimeAt != null;

  WatchAlarm copyWith({
    int? hour,
    int? minute,
    bool? enabled,
    Set<int>? weekdays,
  }) {
    return WatchAlarm(
      id: id,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      enabled: enabled ?? this.enabled,
      weekdays: weekdays ?? this.weekdays,
      oneTimeAt: oneTimeAt,
    );
  }
}
