/// Модели входящих пакетов протокола Sports+.
///
/// Типизированные пакеты создаются для полей с известной семантикой;
/// остальное возвращается как [UnknownPacket], повреждённые кадры —
/// [InvalidPacket].
library;

import 'frame.dart';

/// Результат разбора входящих данных.
sealed class IncomingPacket {
  const IncomingPacket();
}

/// Кадр повреждён: неверная длина или checksum (`m1/d.java:118–145`).
final class InvalidPacket extends IncomingPacket {
  const InvalidPacket(this.bytes, this.reason);

  final List<int> bytes;
  final String reason;

  @override
  String toString() => 'InvalidPacket($reason, ${frameToHex(bytes)})';
}

/// Кадр с валидной checksum, но без подтверждённой семантики полезной
/// нагрузки (opcode не разбирается в оригинале либо разбор не подтверждён).
final class UnknownPacket extends IncomingPacket {
  const UnknownPacket(this.opcode, this.frame);

  final int opcode;
  final List<int> frame;

  @override
  String toString() =>
      'UnknownPacket(0x${opcode.toRadixString(16)}, ${frameToHex(frame)})';
}

/// Подтверждение настройки без полезной нагрузки.
///
/// Подтверждённые opcode: 0x01 (время), 0x02 (профиль), 0x0B (цель шагов),
/// 0x0F (единица расстояния), 0x37 (формат времени) — `m1/d.java:225–282,335`.
final class AckPacket extends IncomingPacket {
  const AckPacket(this.opcode);

  final int opcode;

  @override
  String toString() => 'AckPacket(0x${opcode.toRadixString(16)})';
}

/// Realtime-данные, opcode 0x09 (`m1/c.java:388–397`, `e(byte[])`).
final class RealtimePacket extends IncomingPacket {
  const RealtimePacket({
    required this.steps,
    required this.heartRate,
    required this.calorie,
    required this.distance,
    required this.sportTime,
  });

  /// Шаги, байты 1..3 (24 бита BE).
  final int steps;

  /// Пульс, байт 6.
  final int heartRate;

  /// Калории, байты 7..9 (24 бита BE).
  final int calorie;

  /// Дистанция, байты 10..12 (24 бита BE). Единица не подтверждена.
  final int distance;

  /// Время спорта, байты 13..14 (16 бит BE). Единица не подтверждена.
  final int sportTime;

  @override
  String toString() => 'RealtimePacket(steps=$steps, hr=$heartRate, '
      'cal=$calorie, dist=$distance, time=$sportTime)';
}

/// Уровень заряда, opcode 0x13 (`m1/d.java:283–290`).
final class BatteryPacket extends IncomingPacket {
  const BatteryPacket(this.rawLevel, {this.isRequestEcho = false});

  /// Сырое значение байта 1. Оригинал показывает `rawLevel * 10`
  /// (`g1.f.H = b[1] * 10`).
  final int rawLevel;

  /// Нулевой payload совпадает с запросом и не содержит измерения заряда.
  final bool isRequestEcho;

  /// Процент заряда, как в оригинальном приложении.
  int get percent => rawLevel * 10;

  @override
  String toString() => isRequestEcho
      ? 'BatteryPacket(эхо запроса, заряд неизвестен)'
      : 'BatteryPacket($percent%)';
}

/// Одна часть сводки спорта, opcode 0x07 (`m1/c.java:328–386`, `d(byte[])`).
///
/// Сводка приходит двумя кадрами: часть 0 (дата, шаги, калории) и часть 1
/// (дистанция, время). Сборка — [SumSportAssembler] в `assemblers.dart`.
final class SumSportPartPacket extends IncomingPacket {
  const SumSportPartPacket({
    required this.partIndex,
    required this.dayIndex,
    required this.frame,
  });

  /// 0 — первая часть, 1 — вторая (`b[1]`).
  final int partIndex;

  /// «День назад», байт 2. Используется для даты, когда байты 3..5 нулевые
  /// (оригинал берёт `сегодня - dayIndex`, `a2.a.t`).
  final int dayIndex;

  /// Сырой кадр (для сборки второй части).
  final List<int> frame;

  bool get _hasExplicitDate =>
      frame[3] != 0 || frame[4] != 0 || frame[5] != 0;

  /// Год (20YY, BCD из байта 3) или null, если дата не задана явно.
  int? get year => _hasExplicitDate ? 2000 + bcdDecode(frame[3]) : null;
  int? get month => _hasExplicitDate ? bcdDecode(frame[4]) : null;
  int? get day => _hasExplicitDate ? bcdDecode(frame[5]) : null;

  /// Часть 0: шаги, байты 6..8 (24 бита BE).
  int get steps => readUint24BE(frame, 6);

  /// Часть 0: байты 9..11. Оригинал читает их (`a2.a.t0`), но результат
  /// отбрасывает (`m1/c.java:354`) — назначение не подтверждено.
  int get reserved => readUint24BE(frame, 9);

  /// Часть 0: калории, байты 12..14 (24 бита BE).
  int get calorie => readUint24BE(frame, 12);

  /// Часть 1: дистанция, байты 6..8 (24 бита BE).
  int get distance => readUint24BE(frame, 6);

  /// Часть 1: время спорта, байты 9..10 (16 бит BE; оригинал вызывает
  /// `t0(new byte[]{0, b[9], b[10]})`).
  int get sportTime => readUint16BE(frame, 9);

  @override
  String toString() => 'SumSportPartPacket(part=$partIndex, day=$dayIndex)';
}

/// Прочитанный с часов будильник, opcode 0x24 (`m1/c.java:30–38`, `a(byte[])`).
final class AlarmPacket extends IncomingPacket {
  const AlarmPacket({
    required this.id,
    required this.hour,
    required this.minute,
    required this.weekMask,
  });

  /// Байт 1 как есть. При записи (`m1.e.h`) в байт 1 пишется `id - 1`,
  /// поэтому id из ответа на единицу меньше id, переданного в
  /// `WatchCommands.setAlarm`.
  final int id;

  /// BCD из байта 3.
  final int hour;

  /// BCD из байта 4.
  final int minute;

  /// 8-битная маска дней, собранная из байтов 2, 5, 11, 10, 9, 8, 7, 6
  /// (MSB-first, каждый байт 0/1) — та же раскладка, что в
  /// `WatchCommands.setAlarm`.
  final int weekMask;

  @override
  String toString() =>
      'AlarmPacket(id=$id, $hour:$minute, weekMask=0x${weekMask.toRadixString(16)})';
}

/// Пять параметров настройки, opcode 0x26 / 0x33 / 0x52
/// (`m1/c.java:323–326`, `c(byte[])`, вызовы в `m1/d.java:297–305,321–334,
/// 1206–1212`).
///
/// 0x26 — ответ на 0x25 (малоподвижность), 0x33 — параметры сна,
/// 0x52 — ответ на 0x51 (окно пульса). Значения — байты 1..5; оригинал
/// передаёт их дальше как hex-строки, точная семантика не подтверждена.
final class ParamsPacket extends IncomingPacket {
  const ParamsPacket(this.opcode, this.values);

  final int opcode;

  /// Байты 1..5 кадра.
  final List<int> values;

  /// Те же значения как двузначные hex-строки (формат оригинала).
  List<String> get hexValues => values
      .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase())
      .toList();

  @override
  String toString() =>
      'ParamsPacket(0x${opcode.toRadixString(16)}, $hexValues)';
}

/// Профиль пользователя с часов, opcode 0x42 (`m1/d.java:368–409`).
final class UserProfilePacket extends IncomingPacket {
  const UserProfilePacket({
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
  });

  /// Байт 1 (в оригинале знаковый, `setSex(bArr[1])`).
  final int sex;

  /// Байт 2.
  final int age;

  /// Байт 3, см.
  final int heightCm;

  /// Байт 4, кг.
  final int weightKg;

  @override
  String toString() =>
      'UserProfilePacket(sex=$sex, age=$age, $heightCm cm, $weightKg kg)';
}

/// Текущее время часов, opcode 0x41 (`m1/d.java:359–367`): строка
/// «20YY-MM-DD HH:MM:SS» из BCD-байтов 1..6.
final class DeviceTimePacket extends IncomingPacket {
  const DeviceTimePacket(this.time);

  final DateTime time;

  @override
  String toString() => 'DeviceTimePacket($time)';
}

/// Один 15-минутный слот детальной спортивной истории, opcode 0x43
/// (`m1/c.java:44–321`, `b(byte[])`).
///
/// Один день = 96 слотов; кадр со слотом 95 (`b[5] == 0x5F`) — последний.
/// Сборка дня — `Slot96Accumulator` в `assemblers.dart`.
final class DetailSportPacket extends IncomingPacket {
  const DetailSportPacket._({
    required this.hasData,
    this.slotIndex = -1,
    this.year = 0,
    this.month = 0,
    this.day = 0,
    this.steps = 0,
    this.sleepType = '',
    this.deepSleepMinutes = 0,
    this.normalSleepMinutes = 0,
    this.lightSleepMinutes = 0,
  });

  /// Кадр «нет данных за день» (`b[1] != 0xF0`, `m1/c.java:57–70`).
  const DetailSportPacket.noData()
      : this._(hasData: false);

  factory DetailSportPacket.data(List<int> frame) {
    final slot = frame[5] & 0xFF;
    // Шаги: байты 9..10 little-endian (`m1/c.java:107–112`).
    final steps = readUint16LE(frame, 9);
    // Сон: 8 нибблов байтов 11..14 (`m1/c.java:113–284`). Ниббл:
    // 0 — глубокий, 1 — нормальный, 2 — лёгкий, 3/0xF — нет данных.
    // Первые 7 нибблов весят 2 минуты, последний — 1 минуту.
    var deep = 0, normal = 0, light = 0;
    final type = StringBuffer();
    for (var nibbleIndex = 0; nibbleIndex < 8; nibbleIndex++) {
      final byte = frame[11 + nibbleIndex ~/ 2];
      final nibble =
          nibbleIndex.isEven ? (byte >> 4) & 0xF : byte & 0xF;
      final weight = nibbleIndex == 7 ? 1 : 2;
      switch (nibble) {
        case 0:
          deep += weight;
          type.write('0');
        case 1:
          normal += weight;
          type.write('1');
        case 2:
          light += weight;
          type.write('2');
        case 3:
          type.write('3');
        default:
          type.write('F');
      }
    }
    return DetailSportPacket._(
      hasData: true,
      slotIndex: slot,
      year: 2000 + bcdDecode(frame[2]),
      month: bcdDecode(frame[3]),
      day: bcdDecode(frame[4]),
      steps: steps,
      sleepType: type.toString(),
      deepSleepMinutes: deep,
      normalSleepMinutes: normal,
      lightSleepMinutes: light,
    );
  }

  /// false — за запрошенный день данных нет.
  final bool hasData;

  /// Номер 15-минутного слота 0..95 (байт 5).
  final int slotIndex;

  /// Дата слота (BCD из байтов 2..4, год 20YY).
  final int year;
  final int month;
  final int day;

  /// Шаги за слот (байты 9..10 LE).
  final int steps;

  /// 8 символов стадий сна ('0'/'1'/'2'/'3'/'F'), как `sleep_type` оригинала.
  final String sleepType;

  /// Минуты сна по стадиям (глубокий/нормальный/лёгкий). В оригинале
  /// считаются только при поддержке сна устройством (`g1.a.f6483b`);
  /// здесь декодируются всегда — вызывающий код решает, использовать ли их.
  final int deepSleepMinutes;
  final int normalSleepMinutes;
  final int lightSleepMinutes;

  /// Суммарные минуты сна.
  int get totalSleepMinutes =>
      deepSleepMinutes + normalSleepMinutes + lightSleepMinutes;

  /// Начало слота в минутах от полуночи (`slot * 15`).
  int get startMinutes => slotIndex * 15;

  @override
  String toString() => hasData
      ? 'DetailSportPacket(slot=$slotIndex, steps=$steps, '
          'sleep=$deepSleepMinutes/$normalSleepMinutes/$lightSleepMinutes)'
      : 'DetailSportPacket(noData)';
}

/// Один 15-минутный слот детального пульса, opcode 0x50
/// (`m1/d.java:453–1205`).
///
/// Один день = 96 слотов; кадр со слотом 95 — последний.
final class DetailHeartPacket extends IncomingPacket {
  const DetailHeartPacket._({
    required this.hasData,
    this.slotIndex = -1,
    this.year = 0,
    this.month = 0,
    this.day = 0,
    this.triplets = const [],
  });

  /// Кадр «нет данных за день» (`b[1] != 0xF0`).
  const DetailHeartPacket.noData() : this._(hasData: false);

  factory DetailHeartPacket.data(List<int> frame) => DetailHeartPacket._(
        hasData: true,
        slotIndex: frame[5] & 0xFF,
        year: 2000 + bcdDecode(frame[2]),
        month: bcdDecode(frame[3]),
        day: bcdDecode(frame[4]),
        triplets: [
          (avg: frame[6] & 0xFF, min: frame[7] & 0xFF, max: frame[8] & 0xFF),
          (avg: frame[9] & 0xFF, min: frame[10] & 0xFF, max: frame[11] & 0xFF),
          (
            avg: frame[12] & 0xFF,
            min: frame[13] & 0xFF,
            max: frame[14] & 0xFF
          ),
        ],
      );

  final bool hasData;

  /// Номер 15-минутного слота 0..95 (байт 5).
  final int slotIndex;

  final int year;
  final int month;
  final int day;

  /// Три тройки (avg, min, max) — измерения каждые 5 минут внутри слота
  /// (байты 6..14).
  final List<({int avg, int min, int max})> triplets;

  /// Начало слота в минутах от полуночи.
  int get startMinutes => slotIndex * 15;

  /// Сводка слота по правилам оригинала (`m1/d.java:491–589`):
  /// тройка валидна, если min >= 25 и max <= [maxHr] (иначе её avg
  /// отбрасывается); итог — среднее валидных avg, общий min и max
  /// (0, если валидных нет). [maxHr] — `g1.f.f6508l` оригинала
  /// (220 - возраст, по умолчанию 200).
  ///
  /// Зональная разбивка (rest/warmUp/fat/cardio/extreme) сознательно не
  /// реализована: соответствующий фрагмент `m1/d.java` декомпилирован
  /// с ошибками и требует сверки с байткодом.
  ({double avg, int min, int max}) summarize({int maxHr = 200}) {
    var min = 0;
    var max = 0;
    var sum = 0;
    var count = 0;
    for (final t in triplets) {
      if (t.min < 25 || t.max > maxHr) {
        continue;
      }
      sum += t.avg;
      count++;
      min = min == 0 ? t.min : (t.min < min ? t.min : min);
      max = t.max > max ? t.max : max;
    }
    return (avg: count == 0 ? 0.0 : sum / count, min: min, max: max);
  }

  @override
  String toString() => hasData
      ? 'DetailHeartPacket(slot=$slotIndex, ${summarize()})'
      : 'DetailHeartPacket(noData)';
}

/// Запись истории пульса (до двух на кадр), opcode 0x56
/// (`m1/d.java:1225–1293`).
///
/// Кадры нумеруются `b[1]` = 0..14; кадр 0 очищает накопитель, кадр 14
/// завершает день — см. `HeartHistoryAccumulator`.
final class HeartHistoryPacket extends IncomingPacket {
  const HeartHistoryPacket({
    required this.sequence,
    required this.records,
    required this.frame,
  });

  /// Номер кадра в серии 0..14 (байт 1).
  final int sequence;

  /// Валидные записи этого кадра (0..2).
  final List<HeartHistoryRecord> records;

  /// Сырой кадр (для накопителя).
  final List<int> frame;

  @override
  String toString() =>
      'HeartHistoryPacket(seq=$sequence, records=${records.length})';
}

/// Одна запись истории пульса: дата (BCD), время (BCD), значение пульса.
final class HeartHistoryRecord {
  const HeartHistoryRecord({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    required this.heartRate,
  });

  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int heartRate;

  DateTime get dateTime =>
      DateTime(year, month, day, hour, minute);

  @override
  String toString() =>
      'HeartHistoryRecord($year-$month-$day $hour:$minute, hr=$heartRate)';
}

/// Конфигурация устройства, opcode 0x62 (`m1/d.java:1298–1352`).
final class DeviceConfigPacket extends IncomingPacket {
  const DeviceConfigPacket({
    required this.deviceType,
    required this.messagePush,
    required this.sportUi,
    required this.sleepUi,
    required this.heartRateUi,
    required this.outsitRemind,
    required this.brightSwitch,
    required this.messageExtension,
    required this.findDevice,
    this.isRequestEcho = false,
  });

  /// Байт 1 как знаковое значение; оригинал сохраняет 0 при отрицательном.
  final int deviceType;

  /// Байт 2 == 1.
  final bool messagePush;

  /// Байты 3..5 (варианты UI экранов; семантика значений не подтверждена).
  final int sportUi;
  final int sleepUi;
  final int heartRateUi;

  /// Нулевой payload совпадает с запросом и не описывает возможности часов.
  final bool isRequestEcho;

  /// Байт 6, биты 0..3 (в оригинале — символы 7..4 8-битной двоичной
  /// строки `a2.a.K`, т.е. LSB-first).
  final bool outsitRemind;
  final bool brightSwitch;
  final bool messageExtension;
  final bool findDevice;

  @override
  String toString() => 'DeviceConfigPacket(type=$deviceType, '
      'push=$messagePush, ui=$sportUi/$sleepUi/$heartRateUi)';
}
