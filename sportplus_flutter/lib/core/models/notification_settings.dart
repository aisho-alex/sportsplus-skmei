/// Настройки уведомлений, которые отправляются на часы.
class NotificationSettings {
  const NotificationSettings({
    required this.enabled,
    required this.incomingCalls,
    required this.sms,
    required this.messengers,
    required this.vibration,
  });

  /// Стартовое состояние: звонки и SMS выключены, пока пользователь не
  /// выдал телефонные разрешения и не включил их явно — иначе UI и маска
  /// часов обещали бы неработающую пересылку.
  const NotificationSettings.initial()
    : enabled = true,
      incomingCalls = false,
      sms = false,
      messengers = false,
      vibration = true;

  final bool enabled;
  final bool incomingCalls;
  final bool sms;
  final bool messengers;
  final bool vibration;

  NotificationSettings copyWith({
    bool? enabled,
    bool? incomingCalls,
    bool? sms,
    bool? messengers,
    bool? vibration,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      incomingCalls: incomingCalls ?? this.incomingCalls,
      sms: sms ?? this.sms,
      messengers: messengers ?? this.messengers,
      vibration: vibration ?? this.vibration,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NotificationSettings &&
        other.enabled == enabled &&
        other.incomingCalls == incomingCalls &&
        other.sms == sms &&
        other.messengers == messengers &&
        other.vibration == vibration;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, incomingCalls, sms, messengers, vibration);
}
