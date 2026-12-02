import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/protocol/assemblers.dart';
import 'package:sportplus/core/protocol/frame.dart';
import 'package:sportplus/core/protocol/packets.dart';
import 'package:sportplus/core/protocol/parser.dart';

void main() {
  final parser = ProtocolParser();

  group('SumSportAssembler (m1/c.java:d, поле f6985a)', () {
    SumSportPartPacket part(int index,
            {int day = 2,
            List<int> date = const [0x25, 0x08, 0x15],
            List<int> tail = const []}) =>
        parser.parseFrame(buildFrame(0x07, [index, day, ...date, ...tail]))
            as SumSportPartPacket;

    test('roundtrip: часть 0 + часть 1 → полная сводка', () {
      final asm = SumSportAssembler();
      expect(
          asm.add(part(0, tail: [
            0x00, 0x27, 0x10, // шаги 10000
            0, 0, 0,
            0x00, 0x01, 0xF4, // калории 500
          ])),
          isNull);
      final summary = asm.add(part(1, tail: [
        0x00, 0x1B, 0x58, // дистанция 7000
        0x0E, 0x10, // время 3600
        0, 0, 0,
      ]));
      expect(summary, isNotNull);
      expect(summary!.dayIndex, 2);
      expect((summary.year, summary.month, summary.day), (2025, 8, 15));
      expect(summary.steps, 10000);
      expect(summary.calorie, 500);
      expect(summary.distance, 7000);
      expect(summary.sportTime, 3600);
    });

    test('часть 1 без части 0 игнорируется (f6985a == null)', () {
      final asm = SumSportAssembler();
      expect(asm.add(part(1)), isNull);
    });

    test('новая часть 0 заменяет незавершённую', () {
      final asm = SumSportAssembler();
      asm.add(part(0, day: 1, tail: List.filled(9, 0)));
      asm.add(part(0, day: 7, tail: [
        0, 0, 5, // шаги 5
        0, 0, 0,
        0, 0, 9, // калории 9
      ]));
      final summary = asm.add(part(1, tail: List.filled(9, 0)));
      expect(summary!.dayIndex, 7);
      expect(summary.steps, 5);
    });
  });

  group('Slot96Accumulator (m1/c.java:b + f)', () {
    Slot96Accumulator<DetailSportPacket> makeAcc() =>
        Slot96Accumulator<DetailSportPacket>(
          slotIndexOf: (p) => p.slotIndex,
          isCompleteMarker: (p) => p.slotIndex == 95,
        );

    DetailSportPacket sportSlot(int slot) => parser.parseFrame(buildFrame(
        0x43,
        [0xF0, 0x25, 0x08, 0x15, slot, 0, 0, 0, slot, 0, 0, 0, 0, 0])) as DetailSportPacket;

    test('96 слотов, завершение по слоту 95', () {
      final acc = makeAcc();
      for (var i = 0; i < 95; i++) {
        expect(acc.add(sportSlot(i)), isNull);
      }
      final day = acc.add(sportSlot(95));
      expect(day, hasLength(96));
      expect(day!.map((p) => p.slotIndex), List.generate(96, (i) => i));
      expect(day[10].steps, 10);
      expect(acc.length, 0); // накопитель очищен
    });

    test('дубликаты (> 96 кадров) нормализуются по индексу слота '
        '(m1.c.f)', () {
      final acc = makeAcc();
      acc.add(sportSlot(0));
      expect(acc.add(sportSlot(0)), isNull); // дубликат по BLE
      for (var i = 1; i < 95; i++) {
        expect(acc.add(sportSlot(i)), isNull);
      }
      // 97 кадров → нормализация: первый кадр каждого индекса, по порядку.
      final day = acc.add(sportSlot(95));
      expect(day, hasLength(96));
      expect(day!.map((p) => p.slotIndex), List.generate(96, (i) => i));
      expect(day[0].steps, 0);
      expect(day[10].steps, 10);
    });
  });

  group('HeartHistoryAccumulator (m1/d.java:1225–1293)', () {
    HeartHistoryPacket seq(int n, {bool valid = true}) => parser.parseFrame(
        buildFrame(0x56, [
          n,
          if (valid) ...[0x25, 0x08, 0x15, 0x07, 0x30, 60 + n] else ...List.filled(6, 0),
          0, 0, 0, 0, 0, 0,
        ])) as HeartHistoryPacket;

    test('15 кадров seq 0..14 → все записи дня', () {
      final acc = HeartHistoryAccumulator();
      for (var i = 0; i < 14; i++) {
        expect(acc.add(seq(i)), isNull);
      }
      final records = acc.add(seq(14));
      expect(records, hasLength(15)); // по одной валидной записи на кадр
      expect(records![0].heartRate, 60);
      expect(records[14].heartRate, 74);
    });

    test('кадр seq 0 очищает накопитель', () {
      final acc = HeartHistoryAccumulator();
      acc.add(seq(0));
      acc.add(seq(1));
      acc.add(seq(0)); // пересинхронизация
      for (var i = 1; i < 14; i++) {
        acc.add(seq(i));
      }
      final records = acc.add(seq(14));
      expect(records, hasLength(15));
    });
  });
}
