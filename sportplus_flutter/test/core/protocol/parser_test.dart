import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/protocol/commands.dart';
import 'package:sportplus/core/protocol/frame.dart';
import 'package:sportplus/core/protocol/packets.dart';
import 'package:sportplus/core/protocol/parser.dart';

/// Собирает входящий кадр (payload занимает байты 1..14).
List<int> frame(int opcode, [List<int> payload = const []]) =>
    buildFrame(opcode, payload);

void main() {
  late ProtocolParser parser;

  setUp(() => parser = ProtocolParser());

  group('realtime 0x09 (m1/c.java:388–397)', () {
    test('offsets и endianness: шаги/калории/дистанция 24 бита BE, '
        'время 16 бит BE', () {
      final packet = parser.parseFrame(frame(0x09, [
        0x01, 0x02, 0x03, // steps = 0x010203
        0x00, 0x00, // байты 4..5 не используются
        72, // пульс
        0x00, 0x01, 0x00, // калории = 256
        0x00, 0x10, 0x00, // дистанция = 4096
        0x00, 0x3C, // время = 60
      ]));
      final rt = packet as RealtimePacket;
      expect(rt.steps, 0x010203);
      expect(rt.heartRate, 72);
      expect(rt.calorie, 256);
      expect(rt.distance, 4096);
      expect(rt.sportTime, 60);
    });
  });

  group('battery 0x13 (m1/d.java:283–290)', () {
    test('сырой уровень и процент = raw * 10', () {
      final packet = parser.parseFrame(frame(0x13, [10])) as BatteryPacket;
      expect(packet.rawLevel, 10);
      expect(packet.percent, 100);
      expect(packet.isRequestEcho, isFalse);
    });

    test('нулевой ответ помечается как эхо без измерения', () {
      final packet = parser.parseFrame(frame(0x13)) as BatteryPacket;

      expect(packet.isRequestEcho, isTrue);
      expect(packet.toString(), contains('заряд неизвестен'));
    });
  });

  group('подтверждения настроек (m1/d.java case 1,2,11,15,55)', () {
    test('0x01, 0x02, 0x0B, 0x0F, 0x37 → AckPacket', () {
      for (final opcode in [0x01, 0x02, 0x0B, 0x0F, 0x37]) {
        final packet = parser.parseFrame(frame(opcode));
        expect(packet, isA<AckPacket>(), reason: 'opcode $opcode');
        expect((packet as AckPacket).opcode, opcode);
      }
    });
  });

  group('сводка спорта 0x07 (m1/c.java:328–386)', () {
    List<int> part0() => frame(0x07, [
          0, // часть 0
          2, // день назад
          0x25, 0x08, 0x15, // дата 2025-08-15 (BCD)
          0x00, 0x27, 0x10, // шаги 10000
          0x00, 0x00, 0x63, // байты 9..11 — оригинал читает и отбрасывает
          0x00, 0x01, 0xF4, // калории 500
        ]);

    List<int> part1() => frame(0x07, [
          1, // часть 1
          2,
          0x25, 0x08, 0x15,
          0x00, 0x1B, 0x58, // дистанция 7000
          0x0E, 0x10, // время 3600 (16 бит BE)
        ]);

    test('часть 0: дата, шаги, калории', () {
      final p = parser.parseFrame(part0()) as SumSportPartPacket;
      expect(p.partIndex, 0);
      expect(p.dayIndex, 2);
      expect((p.year, p.month, p.day), (2025, 8, 15));
      expect(p.steps, 10000);
      expect(p.reserved, 0x63);
      expect(p.calorie, 500);
    });

    test('часть 1: дистанция и время', () {
      final p = parser.parseFrame(part1()) as SumSportPartPacket;
      expect(p.partIndex, 1);
      expect(p.distance, 7000);
      expect(p.sportTime, 3600);
    });

    test('часть с индексом вне {0,1} → UnknownPacket', () {
      expect(parser.parseFrame(frame(0x07, [7])), isA<UnknownPacket>());
    });

    test('нулевая дата в части 0 → компоненты даты null', () {
      final p = parser.parseFrame(frame(0x07, [0, 5])) as SumSportPartPacket;
      expect(p.year, isNull);
      expect(p.month, isNull);
      expect(p.day, isNull);
      expect(p.dayIndex, 5);
    });
  });

  group('будильник 0x24 (m1/c.java:30–38) — roundtrip с 0x23', () {
    test('раскладка дней и BCD совпадают с WatchCommands.setAlarm', () {
      final outgoing = WatchCommands.setAlarm(
          id: 4, weekMask: 0xA6, hour: 6, minute: 45);
      // Ответ 0x24 имеет ту же раскладку байтов 1..11.
      final incoming = List<int>.of(outgoing)..[0] = 0x24;
      incoming[15] = frameChecksum(incoming);
      final alarm = parser.parseFrame(incoming) as AlarmPacket;
      expect(alarm.id, 3); // в кадре id - 1
      expect(alarm.hour, 6);
      expect(alarm.minute, 45);
      expect(alarm.weekMask, 0xA6);
    });
  });

  group('параметры 0x26/0x33/0x52 (m1/c.java:323–326)', () {
    test('5 байтов 1..5 и hex-строки', () {
      for (final opcode in [0x26, 0x33, 0x52]) {
        final p = parser.parseFrame(frame(opcode, [0x08, 0x30, 0x22, 0x15, 0xAB]))
            as ParamsPacket;
        expect(p.opcode, opcode);
        expect(p.values, [0x08, 0x30, 0x22, 0x15, 0xAB]);
        expect(p.hexValues, ['08', '30', '22', '15', 'AB']);
      }
    });
  });

  group('время часов 0x41 (m1/d.java:359–367)', () {
    test('BCD → DateTime', () {
      final p = parser.parseFrame(
          frame(0x41, [0x25, 0x08, 0x15, 0x12, 0x34, 0x56])) as DeviceTimePacket;
      expect(p.time, DateTime(2025, 8, 15, 12, 34, 56));
    });
  });

  group('профиль 0x42 (m1/d.java:368–409)', () {
    test('sex/age/height/weight из байтов 1..4', () {
      final p = parser.parseFrame(frame(0x42, [1, 26, 175, 65]))
          as UserProfilePacket;
      expect((p.sex, p.age, p.heightCm, p.weightKg), (1, 26, 175, 65));
    });
  });

  group('детальный спорт 0x43 (m1/c.java:44–321)', () {
    test('b[1] != 0xF0 → «нет данных»', () {
      final p = parser.parseFrame(frame(0x43, [0]));
      expect(p, isA<DetailSportPacket>());
      expect((p as DetailSportPacket).hasData, isFalse);
    });

    test('слот: дата BCD, шаги 16 бит LE (байты 9..10)', () {
      final p = parser.parseFrame(frame(0x43, [
        0xF0,
        0x25, 0x08, 0x15, // дата
        7, // слот
        0, 0, 0,
        0x39, 0x30, // шаги 0x3039 = 12345 LE
        0, 0, 0, 0,
      ])) as DetailSportPacket;
      expect(p.hasData, isTrue);
      expect(p.slotIndex, 7);
      expect(p.startMinutes, 105);
      expect((p.year, p.month, p.day), (2025, 8, 15));
      expect(p.steps, 12345);
    });

    test('сон: 8 нибблов байтов 11..14, веса 2 мин × 7 + 1 мин '
        '(m1/c.java:113–284)', () {
      final p = parser.parseFrame(frame(0x43, [
        0xF0, 0x25, 0x08, 0x15, 0, 0, 0, 0, 0, 0,
        0x01, 0x23, 0xFF, 0x12, // нибблы: 0,1,2,3,F,F,1,2
      ])) as DetailSportPacket;
      expect(p.sleepType, '0123FF12');
      expect(p.deepSleepMinutes, 2); // ниббл 0 → 2
      expect(p.normalSleepMinutes, 4); // нибблы 1 и 6 → 2+2
      expect(p.lightSleepMinutes, 3); // нибблы 2 (+2) и 7 (+1)
      expect(p.totalSleepMinutes, 9);
    });
  });

  group('детальный пульс 0x50 (m1/d.java:453–1205)', () {
    DetailHeartPacket slot(List<int> triplets) => parser.parseFrame(frame(0x50, [
          0xF0, 0x25, 0x08, 0x15, 3, ...triplets,
        ])) as DetailHeartPacket;

    test('b[1] != 0xF0 → «нет данных»', () {
      expect((parser.parseFrame(frame(0x50, [1])) as DetailHeartPacket).hasData,
          isFalse);
    });

    test('три тройки (avg, min, max) из байтов 6..14', () {
      final p = slot([100, 60, 120, 90, 55, 110, 80, 50, 100]);
      expect(p.slotIndex, 3);
      expect(p.triplets, [
        (avg: 100, min: 60, max: 120),
        (avg: 90, min: 55, max: 110),
        (avg: 80, min: 50, max: 100),
      ]);
      expect((p.year, p.month, p.day), (2025, 8, 15));
    });

    test('summarize: среднее валидных, min/max; min < 25 или max > maxHr '
        'отбрасываются', () {
      final p = slot([100, 60, 120, 90, 20, 110, 80, 50, 250]);
      final s = p.summarize();
      expect(s.avg, 100.0); // только первая тройка валидна
      expect(s.min, 60);
      expect(s.max, 120);
    });

    test('summarize: все невалидны → нули', () {
      final p = slot([0, 0, 0, 0, 0, 0, 0, 0, 0]);
      final s = p.summarize();
      expect((s.avg, s.min, s.max), (0.0, 0, 0));
    });

    test('summarize: граница maxHr настраивается (220 - возраст)', () {
      final p = slot([100, 60, 210, 90, 55, 110, 80, 50, 100]);
      expect(p.summarize().avg, (90 + 80) / 2); // 210 > 200
      expect(p.summarize(maxHr: 220).avg, (100 + 90 + 80) / 3);
    });
  });

  group('история пульса 0x56 (m1/d.java:1225–1293)', () {
    test('до двух записей на кадр, BCD дата/время', () {
      final p = parser.parseFrame(frame(0x56, [
        0, // seq
        0x25, 0x08, 0x15, 0x07, 0x30, 72, // запись 1: 2025-08-15 07:30, пульс 72
        0x25, 0x08, 0x15, 0x07, 0x45, 80, // запись 2: 07:45, пульс 80
      ])) as HeartHistoryPacket;
      expect(p.sequence, 0);
      expect(p.records.length, 2);
      expect(p.records[0].dateTime, DateTime(2025, 8, 15, 7, 30));
      expect(p.records[0].heartRate, 72);
      expect(p.records[1].heartRate, 80);
    });

    test('нулевые поля → запись отбрасывается', () {
      final p = parser.parseFrame(frame(0x56, [
        3,
        0x25, 0x08, 0x15, 0x07, 0x30, 0, // пульс 0 → невалидна
        0, 0, 0, 0, 0, 0, // вся вторая половина нулевая
      ])) as HeartHistoryPacket;
      expect(p.records, isEmpty);
    });
  });

  group('конфигурация устройства 0x62 (m1/d.java:1298–1352)', () {
    test('тип, флаги UI, биты байта 6 (LSB-first)', () {
      final p = parser.parseFrame(frame(0x62, [5, 1, 2, 3, 4, 0x0B]))
          as DeviceConfigPacket;
      expect(p.deviceType, 5);
      expect(p.messagePush, isTrue);
      expect((p.sportUi, p.sleepUi, p.heartRateUi), (2, 3, 4));
      expect(p.outsitRemind, isTrue); // бит 0
      expect(p.brightSwitch, isTrue); // бит 1
      expect(p.messageExtension, isFalse); // бит 2
      expect(p.findDevice, isTrue); // бит 3
      expect(p.isRequestEcho, isFalse);
    });

    test('нулевой ответ помечается как эхо без описания возможностей', () {
      final p = parser.parseFrame(frame(0x62)) as DeviceConfigPacket;

      expect(p.isRequestEcho, isTrue);
      expect(p.messagePush, isFalse);
    });

    test('отрицательный тип — знаковый байт 1', () {
      final p = parser.parseFrame(frame(0x62, [0xFE])) as DeviceConfigPacket;
      expect(p.deviceType, -2);
      expect(p.messagePush, isFalse);
    });
  });

  group('unknown / invalid', () {
    test('валидная checksum + неподтверждённый opcode → UnknownPacket '
        'с сырым кадром', () {
      // 0x39, 0x4B, 0x61, 0x65 и т.п. обрабатываются оригиналом без
      // подтверждённой семантики; 0x7F не встречается вовсе.
      for (final opcode in [0x27, 0x39, 0x4B, 0x61, 0x65, 0x7F, 0x81]) {
        final f = frame(opcode, [1, 2, 3]);
        final packet = parser.parseFrame(f);
        expect(packet, isA<UnknownPacket>(), reason: 'opcode $opcode');
        expect((packet as UnknownPacket).frame, f);
      }
    });

    test('битая checksum → InvalidPacket', () {
      final f = frame(0x09, [1, 2, 3]);
      f[5] = 0x55;
      final packet = parser.parseFrame(f);
      expect(packet, isA<InvalidPacket>());
      expect((packet as InvalidPacket).reason, 'checksum');
    });

    test('неверная длина → InvalidPacket', () {
      final packet = parser.parseFrame(List.filled(15, 0));
      expect(packet, isA<InvalidPacket>());
      expect((packet as InvalidPacket).reason, contains('length'));
    });
  });

  group('независимые hex-векторы (литеральные кадры, checksum не от buildFrame)',
      () {
    // Кадры записаны литералами; checksum пересчитана вручную по m1.e.u()
    // (sum b[0..14] & 0xFF) и не зависит от кода buildFrame, поэтому системная
    // ошибка в builder'е не может «сократиться» с ошибкой парсера.
    test('realtime 0x09: 24-бит BE счётчики, 16-бит BE sportTime', () {
      final packet = parser.parseFrame(const [
        0x09, 0x01, 0x02, 0x03, 0x00, 0x00, 0x48, 0x00, //
        0x01, 0x00, 0x00, 0x10, 0x00, 0x00, 0x3C, 0xA4,
      ]) as RealtimePacket;
      expect(packet.steps, 0x010203);
      expect(packet.heartRate, 72);
      expect(packet.calorie, 0x000100);
      expect(packet.distance, 0x001000);
      expect(packet.sportTime, 0x003C);
    });

    test('battery 0x13', () {
      final packet = parser.parseFrame(const [
        0x13, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1D,
      ]) as BatteryPacket;
      expect(packet.percent, 100);
    });

    test('сводка 0x07: обе части, 24-бит BE', () {
      final p0 = parser.parseFrame(const [
        0x07, 0x00, 0x02, 0x25, 0x08, 0x15, 0x00, 0x27, //
        0x10, 0x00, 0x00, 0x63, 0x00, 0x01, 0xF4, 0xDA,
      ]) as SumSportPartPacket;
      expect((p0.partIndex, p0.dayIndex), (0, 2));
      expect((p0.year, p0.month, p0.day), (2025, 8, 15));
      expect(p0.steps, 10000);
      expect(p0.reserved, 0x63);
      expect(p0.calorie, 500);
      final p1 = parser.parseFrame(const [
        0x07, 0x01, 0x02, 0x25, 0x08, 0x15, 0x00, 0x1B, //
        0x58, 0x0E, 0x10, 0x00, 0x00, 0x00, 0x00, 0xDD,
      ]) as SumSportPartPacket;
      expect(p1.distance, 7000);
      expect(p1.sportTime, 3600);
    });

    test('будильник 0x24: вкл + Пн–Пт (маска 0x9F), 07:30', () {
      final alarm = parser.parseFrame(const [
        0x24, 0x03, 0x01, 0x07, 0x30, 0x00, 0x01, 0x01, //
        0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x64,
      ]) as AlarmPacket;
      expect(alarm.id, 3);
      expect((alarm.hour, alarm.minute), (7, 30));
      expect(alarm.weekMask, 0x9F);
    });

    test('детальный спорт 0x43: шаги 16-бит LE, нибблы сна', () {
      final p = parser.parseFrame(const [
        0x43, 0xF0, 0x25, 0x08, 0x15, 0x07, 0x00, 0x00, //
        0x00, 0x39, 0x30, 0x01, 0x23, 0xFF, 0x12, 0x1A,
      ]) as DetailSportPacket;
      expect(p.slotIndex, 7);
      expect(p.steps, 12345); // 0x39 0x30 → 0x3039 LE
      expect(p.sleepType, '0123FF12');
      expect(
          (p.deepSleepMinutes, p.normalSleepMinutes, p.lightSleepMinutes),
          (2, 4, 3));
    });

    test('история пульса 0x56: две BCD-записи', () {
      final p = parser.parseFrame(const [
        0x56, 0x00, 0x25, 0x08, 0x15, 0x07, 0x30, 0x48, //
        0x25, 0x08, 0x15, 0x07, 0x45, 0x50, 0x00, 0xF5,
      ]) as HeartHistoryPacket;
      expect(p.records, hasLength(2));
      expect(p.records[0].dateTime, DateTime(2025, 8, 15, 7, 30));
      expect(p.records[0].heartRate, 72);
      expect(p.records[1].heartRate, 80);
    });

    test('конфигурация 0x62', () {
      final p = parser.parseFrame(const [
        0x62, 0x05, 0x01, 0x02, 0x03, 0x04, 0x0B, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x7C,
      ]) as DeviceConfigPacket;
      expect(p.deviceType, 5);
      expect(p.messagePush, isTrue);
      expect((p.sportUi, p.sleepUi, p.heartRateUi), (2, 3, 4));
      expect(
          (p.outsitRemind, p.brightSwitch, p.messageExtension, p.findDevice),
          (true, true, false, true));
    });

    test('время часов 0x41 и профиль 0x42', () {
      final t = parser.parseFrame(const [
        0x41, 0x25, 0x08, 0x15, 0x12, 0x34, 0x56, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F,
      ]) as DeviceTimePacket;
      expect(t.time, DateTime(2025, 8, 15, 12, 34, 56));
      final u = parser.parseFrame(const [
        0x42, 0x01, 0x1A, 0xAF, 0x41, 0x00, 0x00, 0x00, //
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4D,
      ]) as UserProfilePacket;
      expect((u.sex, u.age, u.heightCm, u.weightKg), (1, 26, 175, 65));
    });
  });

  group('инкрементальный разбор потока', () {
    test('побайтовая подача собирает кадр', () {
      final f = frame(0x13, [8]);
      final results = <IncomingPacket>[];
      for (final byte in f) {
        results.addAll(parser.feed([byte]));
      }
      expect(results, hasLength(1));
      expect((results.single as BatteryPacket).percent, 80);
    });

    test('несколько кадров одним куском + неполный хвост', () {
      final chunk = [
        ...frame(0x13, [5]),
        ...frame(0x37),
        ...frame(0x09, [0, 0, 1]).sublist(0, 10),
      ];
      final results = parser.feed(chunk);
      expect(results, hasLength(2));
      expect(results[0], isA<BatteryPacket>());
      expect(results[1], isA<AckPacket>());
      expect(parser.pendingBytes, 10);
      // хвост доприходит
      final rest = parser.feed(frame(0x09, [0, 0, 1]).sublist(10));
      expect(rest.single, isA<RealtimePacket>());
      expect((rest.single as RealtimePacket).steps, 1);
      expect(parser.pendingBytes, 0);
    });

    test('reset очищает буфер', () {
      parser.feed([1, 2, 3]);
      expect(parser.pendingBytes, 3);
      parser.reset();
      expect(parser.pendingBytes, 0);
    });
  });
}
