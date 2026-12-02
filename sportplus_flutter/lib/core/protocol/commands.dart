/// Исходящие команды протокола Sports+ (16-байтные кадры в характеристику
/// `fff6`).
///
/// Каждый builder воспроизводит конкретный метод оригинала:
/// - `reverse/jadx-1.93.240823/sources/m1/e.java` — команды настроек;
/// - `reverse/jadx-1.93.240823/sources/g1/f.java` — запросы истории
///   (inline-сборка в методах `e()`, `f()`, `h()`);
/// - `reverse/jadx-1.93.240823/sources/m1/a.java` — пустые служебные кадры
///   0x33 и 0x62;
/// - inline-сборка в Activity (`MainActivity`, `OutsitRemidnActivity`,
///   `AboutActivity`, `HeartrateMonitorActivity`, `RemindActivity`) —
///   пустые запросы 0x13/0x26/0x27/0x52/0x56/0x61 и маски 0x60.
///
/// Push-кадры уведомлений (событие 0x4D и тексты 0x70–0x80) реализованы
/// отдельно — см. `push_messages.dart` (`reverse/protocol/outgoing.md` §6,
/// `notifications.md` §2). Не реализованы команды калибровки стрелок
/// (0x63/0x65/0x66, `outgoing.md` §4.10–4.12) и кадры координат 0x54/0xD4
/// (`outgoing.md` §7): они подтверждены в оригинале, но не нужны для
/// чтения данных и требуют отдельной инфраструктуры (UI калибровки).
library;

import 'dart:typed_data';

import 'frame.dart';

/// Коды языка для [WatchCommands.setUserProfile] (`m1/e.java:203–228`).
/// Значение по умолчанию в оригинале — 2 (английский и все прочие языки).
abstract final class WatchLanguage {
  static const int simplifiedChinese = 0;
  static const int traditionalChinese = 1;
  static const int english = 2;
  static const int arabic = 3;
  static const int german = 4;
  static const int russian = 5;
  static const int french = 6;
  static const int korean = 7;
  static const int portuguese = 8;
  static const int japanese = 9;
  static const int spanish = 10;
  static const int italian = 11;
}

/// Статические builders исходящих команд.
abstract final class WatchCommands {
  /// 0x01 — установка времени (`m1/e.java:171–184`, `r(int[])`).
  ///
  /// Байты 1..6: BCD (год-2000, месяц, день, часы, минуты, секунды).
  static Uint8List setTime(DateTime time) => buildFrame(0x01, [
        bcdEncode(time.year - 2000),
        bcdEncode(time.month),
        bcdEncode(time.day),
        bcdEncode(time.hour),
        bcdEncode(time.minute),
        bcdEncode(time.second),
      ]);

  /// 0x02 — профиль пользователя (`m1/e.java:195–233`, `t(...)`).
  ///
  /// Байты: 1 — пол, 2 — возраст, 3 — рост (см), 4 — вес (кг),
  /// 5 — код языка ([WatchLanguage]).
  static Uint8List setUserProfile({
    required int sex,
    required int age,
    required int heightCm,
    required int weightKg,
    int language = WatchLanguage.english,
  }) =>
      buildFrame(0x02, [sex, age, heightCm, weightKg, language]);

  /// 0x07 — запрос сводки спорта за «день назад» (`g1/f.java:275–310`).
  ///
  /// [dayIndex]: 0 — сегодня; приложение перебирает 0..14.
  static Uint8List requestSportSummary(int dayIndex) =>
      buildFrame(0x07, [dayIndex]);

  /// 0x0B — цель по шагам (`m1/e.java:123–137`, `o(int)`).
  ///
  /// Байты 2..5: значение big-endian 32 бит; байт 1 не используется.
  static Uint8List setStepGoal(int steps) {
    if (steps < 0 || steps > 0xFFFFFFFF) {
      throw ArgumentError.value(steps, 'steps', 'должен быть 0..0xFFFFFFFF');
    }
    return buildFrame(0x0B, [
      0,
      (steps >> 24) & 0xFF,
      (steps >> 16) & 0xFF,
      (steps >> 8) & 0xFF,
      steps & 0xFF,
    ]);
  }

  /// 0x0F — единица расстояния (`m1/e.java:87–94`, `k(int)`).
  static Uint8List setDistanceUnit(int unit) => buildFrame(0x0F, [unit]);

  /// 0x13 — запрос заряда батареи (inline, `MainActivity.java:3687–3691`).
  /// Ответ — кадр 0x13: процент = `b[1] * 10` (`m1/d.java:283–290`).
  static Uint8List requestBattery() => buildFrame(0x13);

  /// 0x23 — установка будильника (`m1/e.java:64–85`, `h(ClockInfo)`).
  ///
  /// [id] — 1-based (в кадр пишется `id - 1`, байт 1).
  /// [weekMask] — 8-битная маска: бит 7 (MSB) = вкл/выкл будильника,
  /// биты 0..6 = дни недели (бит 0 = Пн, бит 1 = Вт, бит 2 = Ср, бит 3 = Чт,
  /// бит 4 = Пт, бит 5 = Сб, бит 6 = Вс). Раскладка по байтам кадра:
  /// бит 7 → байт 2, бит 6 (Вс) → байт 5, биты 5..0 (Сб..Пн) → байты 11..6
  /// (побитово, значения 0/1). Привязка дней подтверждена
  /// `ClockInfoActivity.java:67–96` + `strings.xml` clockinfo_week1..7.
  /// Байты 3/4 — BCD часы/минуты.
  static Uint8List setAlarm({
    required int id,
    required int weekMask,
    required int hour,
    required int minute,
  }) {
    if (id < 1 || id > 256) {
      throw ArgumentError.value(id, 'id', 'должен быть 1..256');
    }
    if (weekMask < 0 || weekMask > 0xFF) {
      throw ArgumentError.value(weekMask, 'weekMask', 'должен быть 0..255');
    }
    final frame = Uint8List(kFrameLength);
    frame[0] = 0x23;
    frame[1] = (id - 1) & 0xFF;
    frame[2] = (weekMask >> 7) & 1;
    frame[3] = bcdEncode(hour);
    frame[4] = bcdEncode(minute);
    frame[5] = (weekMask >> 6) & 1;
    frame[6] = weekMask & 1;
    frame[7] = (weekMask >> 1) & 1;
    frame[8] = (weekMask >> 2) & 1;
    frame[9] = (weekMask >> 3) & 1;
    frame[10] = (weekMask >> 4) & 1;
    frame[11] = (weekMask >> 5) & 1;
    frame[kChecksumIndex] = frameChecksum(frame);
    return frame;
  }

  /// 0x24 — чтение будильника (`m1/e.java:21–28`, `b(int)`).
  ///
  /// [index] — 0-based индекс будильника (0..2); ответ — кадр 0x24,
  /// разбирается в [AlarmPacket]. `ClockListActivity` читает 0→1→2
  /// (`ClockListActivity.java:89–96, 168–177`).
  static Uint8List requestAlarm(int index) {
    if (index < 0 || index > 0xFF) {
      throw ArgumentError.value(index, 'index', 'должен быть 0..255');
    }
    return buildFrame(0x24, [index]);
  }

  /// 0x25 — напоминание о малоподвижности (`m1/e.java:139–153`, `p(...)`).
  ///
  /// Байт 1 — вкл (0/1), байты 2..5 — BCD: час/минута начала, час/минута конца.
  static Uint8List setSedentaryReminder({
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) =>
      _timeWindow(0x25, enabled, startHour, startMinute, endHour, endMinute);

  /// 0x26 — чтение настроек малоподвижности (inline,
  /// `OutsitRemidnActivity.java:150–153`). Ответ — кадр 0x26 с 5 параметрами
  /// (`m1/d.java:297–305` → [ParamsPacket]).
  static Uint8List requestSedentaryParams() => buildFrame(0x26);

  /// 0x27 — запрос версии прошивки (inline, `AboutActivity.java:191–194`).
  /// Ответ — кадр 0x27: строка «20»+hex(b[1..4]) (`m1/d.java:306–314`).
  static Uint8List requestFirmwareVersion() => buildFrame(0x27);

  /// 0x32 — окно сна (`m1/e.java:155–169`, `q(...)`). Раскладка как у 0x25.
  static Uint8List setSleepWindow({
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) =>
      _timeWindow(0x32, enabled, startHour, startMinute, endHour, endMinute);

  /// 0x33 — запрос параметров сна (`m1/a.java`, ветка default, строки 158–171).
  /// Ответ приходит кадром 0x33 с 5 параметрами (`m1/d.java:321–334`).
  static Uint8List requestSleepParams() => buildFrame(0x33);

  /// 0x37 — 12/24-часовой формат (`m1/e.java:186–193`, `s(int)`).
  static Uint8List setTimeFormat(int format) => buildFrame(0x37, [format]);

  /// 0x43 — запрос детальной спортивной истории (`g1/f.java:241–274`).
  ///
  /// [dayIndex]: 0 — сегодня; приложение перебирает 0..14.
  static Uint8List requestDetailSport(int dayIndex) =>
      buildFrame(0x43, [dayIndex]);

  /// 0x50 — запрос детального пульса (`g1/f.java:213–240`).
  ///
  /// [dayIndex]: 0 — сегодня; приложение перебирает 0..6.
  static Uint8List requestDetailHeart(int dayIndex) =>
      buildFrame(0x50, [dayIndex]);

  /// 0x51 — окно измерения пульса (`m1/e.java:96–110`, `l(...)`).
  /// Раскладка как у 0x25.
  static Uint8List setHeartRateWindow({
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) =>
      _timeWindow(0x51, enabled, startHour, startMinute, endHour, endMinute);

  /// 0x52 — чтение окна измерения пульса (inline,
  /// `HeartrateMonitorActivity.java:150–153`). Ответ — кадр 0x52 с 5
  /// параметрами (`m1/d.java:1206–1212` → [ParamsPacket]).
  static Uint8List requestHeartRateWindow() => buildFrame(0x52);

  /// 0x56 — запрос краткой истории пульса (inline,
  /// `MainActivity.java:4021–4024`). Ответ — до 15 кадров 0x56
  /// (по 2 записи, см. `HeartHistoryAccumulator`).
  static Uint8List requestHeartHistory() => buildFrame(0x56);

  /// 0x60 — переключатели уведомлений (inline, `RemindActivity.java:710–716`).
  ///
  /// Три 8-битные маски (`RemindActivity.java:610–698`, фильтр
  /// `g1/a.java:60–82`): [defaultMask] — биты 0..7 = appId 0..7 (звонок, SMS,
  /// QQ, WeChat, Twitter, Facebook, WhatsApp, Skype); [extendMask] — биты
  /// 0..7 = appId 8..15 (Mail, TikTok, Instagram, LINE, KakaoTalk, Telegram,
  /// Viber, LinkedIn); [otherMask] — используется только бит 1 («прочие»,
  /// appId 16).
  static Uint8List setNotificationSwitches({
    required int defaultMask,
    required int extendMask,
    int otherMask = 0,
  }) {
    for (final (name, v) in [
      ('defaultMask', defaultMask),
      ('extendMask', extendMask),
      ('otherMask', otherMask),
    ]) {
      if (v < 0 || v > 0xFF) {
        throw ArgumentError.value(v, name, 'должен быть 0..255');
      }
    }
    return buildFrame(0x60, [defaultMask, extendMask, otherMask]);
  }

  /// 0x61 — чтение переключателей уведомлений (inline,
  /// `RemindActivity.java:427–430`). Ответ — кадр 0x61: маски в b[1..3]
  /// (`m1/d.java:1294–1297`).
  static Uint8List requestNotificationSwitches() => buildFrame(0x61);

  /// 0x62 — запрос конфигурации устройства (`m1/a.java:50–76`, case 2).
  /// Ответ — кадр 0x62 (`m1/d.java:1298–1352`).
  static Uint8List requestDeviceConfig() => buildFrame(0x62);

  static Uint8List _timeWindow(int opcode, bool enabled, int startHour,
      int startMinute, int endHour, int endMinute) {
    return buildFrame(opcode, [
      enabled ? 1 : 0,
      bcdEncode(startHour),
      bcdEncode(startMinute),
      bcdEncode(endHour),
      bcdEncode(endMinute),
    ]);
  }
}
