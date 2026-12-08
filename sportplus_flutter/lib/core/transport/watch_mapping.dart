/// Чистые функции отображения между моделями приложения и протоколом Sports+.
///
/// Модуль не зависит от BLE-плагина, поэтому покрыт юнит-тестами.
library;

import 'dart:async' show TimeoutException;

import '../models/activity_day.dart';
import '../models/notification_settings.dart';
import '../models/watch_alarm.dart';
import '../models/watch_data.dart';
import '../protocol/protocol.dart';

/// Число слотов будильников в часах: приложение читает индексы 0..2
/// (`ClockListActivity.java:89–96`).
const int kAlarmSlotCount = 3;

/// Префикс id будильника, привязанного к слоту часов (`watch-1`..`watch-3`).
const String kWatchAlarmIdPrefix = 'watch-';

/// Маска недели протокола из [WatchAlarm]: бит 7 — вкл/выкл, биты 0..6 —
/// дни Пн..Вс (`m1/e.java:64–85`, `ClockInfoActivity.java:67–96`).
int alarmWeekMask(WatchAlarm alarm) {
  var mask = alarm.enabled ? 0x80 : 0;
  for (final day in alarm.weekdays) {
    if (day >= 1 && day <= 7) {
      mask |= 1 << (day - 1);
    }
  }
  return mask;
}

/// Будильник из кадра 0x24. [AlarmPacket.id] — 0-based индекс слота
/// (при записи в кадр идёт `id - 1`), поэтому стабильный id приложения —
/// `watch-<slot+1>`.
WatchAlarm watchAlarmFromPacket(AlarmPacket packet, {DateTime? oneTimeAt}) =>
    WatchAlarm(
      id: '$kWatchAlarmIdPrefix${packet.id + 1}',
      hour: packet.hour,
      minute: packet.minute,
      enabled: packet.weekMask & 0x80 != 0,
      weekdays: {
        for (var day = 1; day <= 7; day++)
          if (packet.weekMask & (1 << (day - 1)) != 0) day,
      },
      oneTimeAt: oneTimeAt,
    );

/// Ищет 1-based слот часов для id будильника из UI.
///
/// Возвращает null, если будильник ещё не привязан к слоту (новый).
/// Принимает id вида `watch-N`, ранее выданный транспортом id из [slots]
/// или чисто числовой id (1..3).
int? resolveAlarmSlot(String alarmId, Map<int, WatchAlarm> slots) {
  if (alarmId.startsWith(kWatchAlarmIdPrefix)) {
    final slot = int.tryParse(alarmId.substring(kWatchAlarmIdPrefix.length));
    if (slot != null && slot >= 1 && slot <= kAlarmSlotCount) return slot;
    return null;
  }
  for (final entry in slots.entries) {
    if (entry.value.id == alarmId) return entry.key;
  }
  final parsed = int.tryParse(alarmId);
  if (parsed != null && parsed >= 1 && parsed <= kAlarmSlotCount) {
    return parsed;
  }
  return null;
}

/// Маска отключения слота: бит включения (0x80) снимается, дни недели
/// сохраняются. Прошивка при weekMask = 0 обнуляет и дни, поэтому
/// «удаление» будильника шлёт дни исходного слота.
int disabledAlarmWeekMask(WatchAlarm alarm) => alarmWeekMask(alarm) & 0x7F;

/// Первый свободный слот (1..[kAlarmSlotCount]) или null, если все заняты
/// включёнными будильниками.
///
/// Свободным считается отсутствующий слот ИЛИ слот с отключённым
/// будильником: протокол не умеет удалять слоты, поэтому «удалённый»
/// будильник остаётся в часах выключенным, и его слот переиспользуется.
int? freeAlarmSlot(Map<int, WatchAlarm> slots) {
  for (var slot = 1; slot <= kAlarmSlotCount; slot++) {
    final alarm = slots[slot];
    if (alarm == null || !alarm.enabled) return slot;
  }
  return null;
}

/// Маски переключателей уведомлений (команда 0x60,
/// `RemindActivity.java:610–716`): [defaultMask] — appId 0..7 (бит 0 —
/// звонок, бит 1 — SMS, биты 2..7 — QQ/WeChat/Twitter/Facebook/WhatsApp/
/// Skype), [extendMask] — appId 8..15 (Mail/TikTok/Instagram/LINE/
/// KakaoTalk/Telegram/Viber/LinkedIn), [otherMask] — исходный бит «прочих»
/// не используется: на Skmei 1301 appId 16 доставляется через WeChat.
///
/// Вибрация в кадре 0x60 не передаётся (это настройка самих часов),
/// поэтому в маски не входит.
({int defaultMask, int extendMask, int otherMask}) notificationMasks(
  NotificationSettings settings,
) {
  if (!settings.enabled) {
    return (defaultMask: 0, extendMask: 0, otherMask: 0);
  }
  var defaultMask = 0;
  var extendMask = 0;
  if (settings.incomingCalls) defaultMask |= 0x01;
  if (settings.sms) defaultMask |= 0x02;
  for (var appId = 2; appId <= 15; appId++) {
    if (!settings.isAppEnabled(appId)) continue;
    // Прошивка Skmei 1301 не сигналит на appId 13: Telegram использует
    // подтверждённый канал WeChat, включая соответствующий бит в маске.
    final deliveryAppId = appId == PushAppId.telegram
        ? PushAppId.weChat
        : appId;
    if (deliveryAppId < 8) {
      defaultMask |= 1 << deliveryAppId;
    } else {
      extendMask |= 1 << (deliveryAppId - 8);
    }
  }
  if (settings.isAppEnabled(PushAppId.other)) {
    defaultMask |= 1 << PushAppId.weChat;
  }
  return (defaultMask: defaultMask, extendMask: extendMask, otherMask: 0);
}

/// Realtime-кадр 0x09 → снимок показателей.
///
/// Единицы Sports+: калории = сырое × 0.01 ккал,
/// дистанция = сырое × 0.01 км (1 ед. = 10 м).
WatchData watchDataFromRealtime(RealtimePacket packet, DateTime recordedAt) =>
    WatchData(
      steps: packet.steps,
      calories: (packet.calorie * 0.01).round(),
      distanceMeters: packet.distance * 10.0,
      heartRate: packet.heartRate,
      recordedAt: recordedAt,
    );

/// Сводка спорта за день (0x07) → снимок показателей. Пульса в сводке
/// нет — подставляется последнее известное значение [heartRate].
WatchData watchDataFromSummary(
  SportSummary summary, {
  required int heartRate,
  required DateTime recordedAt,
}) => WatchData(
  steps: summary.steps,
  calories: (summary.calorie * 0.01).round(),
  distanceMeters: summary.distance * 10.0,
  heartRate: heartRate,
  recordedAt: recordedAt,
);

ActivityDay activityDayFromSummary(
  SportSummary summary, {
  required DateTime today,
}) {
  final date =
      summary.year != null && summary.month != null && summary.day != null
      ? DateTime(summary.year!, summary.month!, summary.day!)
      : DateTime(
          today.year,
          today.month,
          today.day,
        ).subtract(Duration(days: summary.dayIndex));
  return ActivityDay(
    date: date,
    steps: summary.steps,
    calories: (summary.calorie * 0.01).round(),
  );
}

/// Ошибка BLE-транспорта с готовым пользовательским текстом.
///
/// В отличие от [StateError], `toString()` возвращает только сообщение —
/// `AppController` интерполирует ошибку напрямую в строки UI
/// (`'Не удалось подключиться: $error'`), без префикса «Bad state: ».
final class BleTransportException implements Exception {
  const BleTransportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Android иногда сообщает о разрыве только ошибкой записи GATT 133,
/// без предшествующего события disconnected.
bool isGatt133Error(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('133') &&
      (text.contains('gatt_error') || text.contains('gatt error'));
}

/// Понятное пользователю описание ошибки BLE (разрешения, выключенный
/// Bluetooth, таймауты).
String describeBleError(Object error, {String fallback = 'Ошибка Bluetooth'}) {
  if (error is TimeoutException) {
    return 'Часы не отвечают (таймаут). Убедитесь, что они рядом '
        'и не подключены к другому устройству.';
  }
  final text = error.toString().toLowerCase();
  if (text.contains('permission') || text.contains('unauthorized')) {
    return 'Нет разрешения на Bluetooth. Разрешите «Устройства поблизости» '
        'для приложения в настройках системы.';
  }
  if (text.contains('bluetooth is off') ||
      text.contains('adapter is off') ||
      text.contains('bluetoothadapterstate.off') ||
      text.contains('turned off')) {
    return 'Bluetooth выключен. Включите Bluetooth и повторите.';
  }
  if (text.contains('timed out') || text.contains('timeout')) {
    return 'Часы не отвечают (таймаут). Убедитесь, что они рядом '
        'и не подключены к другому устройству.';
  }
  if (isGatt133Error(error)) {
    return 'Связь с часами потеряна (GATT 133). Выполняется переподключение.';
  }
  if (text.contains('not supported') || text.contains('unsupported')) {
    return 'BLE не поддерживается на этом устройстве.';
  }
  return '$fallback: $error';
}
