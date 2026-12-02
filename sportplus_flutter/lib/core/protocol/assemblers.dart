/// Сборка многочастных ответов протокола Sports+.
///
/// Воспроизводит накопители оригинала:
/// - двухчастная сводка спорта — `m1/c.java:d(byte[])` (статическое
///   поле `f6985a`);
/// - 96-слотовые истории (детальный спорт 0x43, детальный пульс 0x50) —
///   `m1/c.java:b(byte[])`, нормализация `m1/c.java:f(ArrayList)`;
/// - история пульса 0x56 — `m1/d.java:1225–1293` (15 кадров, seq 0..14).
library;

import 'packets.dart';

/// Собранная сводка спорта за день (части 0 + 1 кадра 0x07).
final class SportSummary {
  const SportSummary({
    required this.dayIndex,
    required this.year,
    required this.month,
    required this.day,
    required this.steps,
    required this.calorie,
    required this.distance,
    required this.sportTime,
  });

  /// «День назад» из запроса (байт 2 части 0).
  final int dayIndex;

  /// Дата; null-компоненты, если часы вернули дату нулями (тогда дата —
  /// `сегодня - dayIndex`, как `a2.a.t(b[2])` в оригинале).
  final int? year;
  final int? month;
  final int? day;

  final int steps;
  final int calorie;
  final int distance;
  final int sportTime;

  @override
  String toString() =>
      'SportSummary(day=$dayIndex, $year-$month-$day, '
      'steps=$steps, cal=$calorie, dist=$distance, time=$sportTime)';
}

/// Собирает сводку спорта из двух частей (0x07).
///
/// Как в оригинале: часть 1 без предшествующей части 0 игнорируется
/// (`f6985a == null`), новая часть 0 заменяет незавершённую.
class SumSportAssembler {
  SumSportPartPacket? _part0;

  /// Сбрасывает незавершённую сводку.
  void reset() => _part0 = null;

  /// Принимает часть; возвращает [SportSummary], когда собраны обе части.
  SportSummary? add(SumSportPartPacket part) {
    if (part.partIndex == 0) {
      _part0 = part;
      return null;
    }
    final first = _part0;
    if (first == null) {
      return null;
    }
    _part0 = null;
    return SportSummary(
      dayIndex: first.dayIndex,
      year: first.year,
      month: first.month,
      day: first.day,
      steps: first.steps,
      calorie: first.calorie,
      distance: part.distance,
      sportTime: part.sportTime,
    );
  }
}

/// Собирает 96 15-минутных слотов одного дня (opcode 0x43 или 0x50).
///
/// Как в оригинале: завершение — по кадру со слотом 95 (`b[5] == 0x5F`);
/// если накоплено не ровно 96 кадров, выполняется нормализация
/// `m1.c.f` — по одному кадру на индекс 0..95 (первый встречный),
/// пропущенные индексы отсутствуют в результате.
class Slot96Accumulator<T> {
  factory Slot96Accumulator({
    required int Function(T) slotIndexOf,
    required bool Function(T) isCompleteMarker,
  }) => Slot96Accumulator._(slotIndexOf, isCompleteMarker);

  Slot96Accumulator._(this._slotIndexOf, this._isCompleteMarker);

  final int Function(T) _slotIndexOf;
  final bool Function(T) _isCompleteMarker;
  final List<T> _frames = [];

  /// Сколько слотов накоплено.
  int get length => _frames.length;

  /// Сбрасывает накопитель.
  void reset() => _frames.clear();

  /// Принимает слот; при кадре-маркере завершения возвращает список
  /// (и очищает накопитель), иначе null.
  List<T>? add(T slot) {
    _frames.add(slot);
    if (!_isCompleteMarker(slot)) {
      return null;
    }
    final result = _normalize(_frames, _slotIndexOf);
    _frames.clear();
    return result;
  }

  /// Копия `m1.c.f`: если накоплено не больше 96 кадров, порядок
  /// сохраняется; иначе для каждого индекса 0..95 берётся первый кадр
  /// с таким индексом, пропущенные индексы отсутствуют.
  static List<T> _normalize<T>(List<T> frames, int Function(T) slotOf) {
    if (frames.length <= 96) {
      return List.of(frames);
    }
    final result = <T>[];
    for (var i = 0; i < 96; i++) {
      for (final frame in frames) {
        if (slotOf(frame) == i) {
          result.add(frame);
          break;
        }
      }
    }
    return result;
  }
}

/// Собирает историю пульса 0x56: кадры с seq 0..14, завершение по seq 14
/// (`m1/d.java:1229–1287`). Кадр с seq 0 очищает накопитель.
class HeartHistoryAccumulator {
  final List<HeartHistoryPacket> _frames = [];

  /// Сбрасывает накопитель.
  void reset() => _frames.clear();

  /// Принимает кадр; по кадру с seq 14 возвращает все записи дня
  /// (и очищает накопитель), иначе null.
  List<HeartHistoryRecord>? add(HeartHistoryPacket packet) {
    if (packet.sequence == 0) {
      _frames.clear();
    }
    _frames.add(packet);
    if (packet.sequence != 14) {
      return null;
    }
    final records = [for (final frame in _frames) ...frame.records];
    _frames.clear();
    return records;
  }
}
