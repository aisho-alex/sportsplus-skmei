import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/protocol/commands.dart';
import 'package:sportplus/core/protocol/frame.dart';

void main() {
  void expectWellFormed(List<int> frame, int opcode) {
    expect(frame.length, kFrameLength);
    expect(frame[0], opcode);
    expect(hasValidChecksum(frame), isTrue);
  }

  group('WatchCommands (m1/e.java, g1/f.java, m1/a.java)', () {
    test('setTime 0x01: BCD год-2000/мес/день/ч/м/с в байтах 1..6', () {
      final frame =
          WatchCommands.setTime(DateTime(2024, 8, 23, 12, 34, 56));
      expectWellFormed(frame, 0x01);
      expect(frame.sublist(1, 7), [0x24, 0x08, 0x23, 0x12, 0x34, 0x56]);
      expect(frame.sublist(7, 15), List.filled(8, 0));
      expect(frame[15], 0xEC); // контрольный вектор суммы
    });

    test('setUserProfile 0x02: sex/age/height/weight/lang в байтах 1..5 '
        '(m1/e.java:195–233)', () {
      final frame = WatchCommands.setUserProfile(
          sex: 1, age: 26, heightCm: 175, weightKg: 65);
      expectWellFormed(frame, 0x02);
      expect(frame.sublist(1, 6), [1, 26, 175, 65, WatchLanguage.english]);
      expect(frame[5], 2); // язык по умолчанию в оригинале — 2
      final ru = WatchCommands.setUserProfile(
          sex: 0,
          age: 30,
          heightCm: 170,
          weightKg: 70,
          language: WatchLanguage.russian);
      expect(ru[5], 5);
    });

    test('requestSportSummary 0x07: номер дня в байте 1 (g1/f.java:301–304)',
        () {
      final frame = WatchCommands.requestSportSummary(3);
      expectWellFormed(frame, 0x07);
      expect(frame[1], 3);
      expect(frame[15], 0x07 + 3);
    });

    test('setStepGoal 0x0B: big-endian 32 бита в байтах 2..5, байт 1 = 0 '
        '(m1/e.java:123–137)', () {
      final frame = WatchCommands.setStepGoal(10000);
      expectWellFormed(frame, 0x0B);
      expect(frame[1], 0);
      expect(frame.sublist(2, 6), [0x00, 0x00, 0x27, 0x10]);
      expect(frame[15], 0x0B + 0x27 + 0x10);
      final max = WatchCommands.setStepGoal(0xFFFFFFFF);
      expect(max.sublist(2, 6), [0xFF, 0xFF, 0xFF, 0xFF]);
      expect(() => WatchCommands.setStepGoal(-1), throwsArgumentError);
    });

    test('setDistanceUnit 0x0F', () {
      final frame = WatchCommands.setDistanceUnit(1);
      expectWellFormed(frame, 0x0F);
      expect(frame[1], 1);
    });

    test('setAlarm 0x23: id-1, BCD время, побитовая маска дней '
        '(m1/e.java:64–85)', () {
      final frame = WatchCommands.setAlarm(
          id: 3, weekMask: 0xD5, hour: 7, minute: 30);
      expectWellFormed(frame, 0x23);
      expect(frame[1], 2); // id - 1
      expect(frame[3], 0x07); // BCD час
      expect(frame[4], 0x30); // BCD минута
      // 0xD5 = 1101 0101: bit7→b2, bit6→b5, bit5→b11, bit4→b10,
      // bit3→b9, bit2→b8, bit1→b7, bit0→b6
      expect(frame[2], 1);
      expect(frame[5], 1);
      expect(frame[11], 0);
      expect(frame[10], 1);
      expect(frame[9], 0);
      expect(frame[8], 1);
      expect(frame[7], 0);
      expect(frame[6], 1);
      expect(frame.sublist(12, 15), [0, 0, 0]);
      expect(() => WatchCommands.setAlarm(id: 0, weekMask: 0, hour: 0, minute: 0),
          throwsArgumentError);
    });

    test('временные окна 0x25/0x32/0x51: вкл + 4 BCD-байта '
        '(m1/e.java:96–110,139–169)', () {
      for (final (builder, opcode) in [
        (WatchCommands.setSedentaryReminder, 0x25),
        (WatchCommands.setSleepWindow, 0x32),
        (WatchCommands.setHeartRateWindow, 0x51),
      ]) {
        final frame = builder(
            enabled: true,
            startHour: 8,
            startMinute: 30,
            endHour: 22,
            endMinute: 15);
        expectWellFormed(frame, opcode);
        expect(frame.sublist(1, 6), [1, 0x08, 0x30, 0x22, 0x15]);
        expect(frame.sublist(6, 15), List.filled(9, 0));
      }
    });

    test('requestSleepParams 0x33: пустой кадр (m1/a.java:162–166)', () {
      final frame = WatchCommands.requestSleepParams();
      expectWellFormed(frame, 0x33);
      expect(frame.sublist(1, 15), List.filled(14, 0));
      expect(frame[15], 0x33);
    });

    test('setTimeFormat 0x37', () {
      final frame = WatchCommands.setTimeFormat(1);
      expectWellFormed(frame, 0x37);
      expect(frame[1], 1);
    });

    test('requestDetailSport 0x43 (g1/f.java:263–266)', () {
      final frame = WatchCommands.requestDetailSport(14);
      expectWellFormed(frame, 0x43);
      expect(frame[1], 14);
    });

    test('requestDetailHeart 0x50 (g1/f.java:229–232)', () {
      final frame = WatchCommands.requestDetailHeart(6);
      expectWellFormed(frame, 0x50);
      expect(frame[1], 6);
    });

    test('requestDeviceConfig 0x62: пустой кадр (m1/a.java:57–60)', () {
      final frame = WatchCommands.requestDeviceConfig();
      expectWellFormed(frame, 0x62);
      expect(frame.sublist(1, 15), List.filled(14, 0));
      expect(frame[15], 0x62);
    });
  });

  group('независимые hex-векторы (литералы, не через buildFrame)', () {
    // Векторы пересчитаны вручную по алгоритму m1.e.u() (sum b[0..14] & 0xFF)
    // и сверены с примерами reverse/protocol/outgoing.md.
    void expectFrame(Uint8List actual, List<int> expected) {
      expect(actual, orderedEquals(expected));
    }

    test('setTime 0x01: пример из outgoing.md §4.1 (2026-12-02 14:30:45)', () {
      expectFrame(
          WatchCommands.setTime(DateTime(2026, 12, 2, 14, 30, 45)),
          const [
            0x01, 0x26, 0x12, 0x02, 0x14, 0x30, 0x45, 0x00, //
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC4,
          ]);
    });

    test('requestBattery 0x13 (MainActivity.java:3687–3691)', () {
      expectFrame(WatchCommands.requestBattery(), const [
        0x13, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x13,
      ]);
    });

    test('requestAlarm 0x24: индекс 0-based (m1/e.java:21–28)', () {
      expectFrame(WatchCommands.requestAlarm(0), const [
        0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24,
      ]);
      expectFrame(WatchCommands.requestAlarm(2), const [
        0x24, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x26,
      ]);
      expect(() => WatchCommands.requestAlarm(-1), throwsArgumentError);
    });

    test('пустые запросы 0x26/0x27/0x52/0x56/0x61', () {
      final cases = [
        (WatchCommands.requestSedentaryParams, 0x26),
        (WatchCommands.requestFirmwareVersion, 0x27),
        (WatchCommands.requestHeartRateWindow, 0x52),
        (WatchCommands.requestHeartHistory, 0x56),
        (WatchCommands.requestNotificationSwitches, 0x61),
      ];
      for (final (builder, opcode) in cases) {
        final expected = List.filled(16, 0)
          ..[0] = opcode
          ..[15] = opcode;
        expectFrame(builder(), expected);
      }
    });

    test('setNotificationSwitches 0x60: пример из outgoing.md §4.9 '
        '(звонок+SMS+WeChat; Email+TikTok; «прочие»)', () {
      expectFrame(
          WatchCommands.setNotificationSwitches(
              defaultMask: 0x0B, extendMask: 0x03, otherMask: 0x02),
          const [
            0x60, 0x0B, 0x03, 0x02, 0x00, 0x00, 0x00, 0x00, //
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x70,
          ]);
      expect(
          () => WatchCommands.setNotificationSwitches(
              defaultMask: 256, extendMask: 0),
          throwsArgumentError);
    });

    test('setAlarm 0x23: пример из outgoing.md §4.6 '
        '(будильник 0, вкл, 07:30, Пн–Пт = маска 0x9F)', () {
      expectFrame(
          WatchCommands.setAlarm(
              id: 1, weekMask: 0x9F, hour: 7, minute: 30),
          const [
            0x23, 0x00, 0x01, 0x07, 0x30, 0x00, 0x01, 0x01, //
            0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x60,
          ]);
    });
  });
}
