import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/protocol/frame.dart';

void main() {
  group('frameChecksum (m1/e.java:235–241)', () {
    test('сумма байт 0..14 по модулю 256', () {
      // 0x01 + BCD(2024-08-23 12:34:56): 01 24 08 23 12 34 56
      final frame = buildFrame(0x01, [0x24, 0x08, 0x23, 0x12, 0x34, 0x56]);
      // 1+36+8+35+18+52+86 = 236 = 0xEC
      expect(frame[kChecksumIndex], 0xEC);
      expect(frameChecksum(frame), 0xEC);
    });

    test('переполнение обрезается до байта', () {
      final frame = buildFrame(0xFF, List.filled(14, 0xFF));
      expect(frame[kChecksumIndex], (0xFF * 15) & 0xFF);
    });
  });

  group('buildFrame', () {
    test('opcode в байте 0, payload с байта 1, остальное — нули', () {
      final frame = buildFrame(0x0B, [0, 0, 0x27, 0x10]);
      expect(frame.length, kFrameLength);
      expect(frame[0], 0x0B);
      expect(frame.sublist(1, 5), [0, 0, 0x27, 0x10]);
      expect(frame.sublist(5, 15), List.filled(10, 0));
    });

    test('отклоняет opcode и payload вне диапазона', () {
      expect(() => buildFrame(0x100), throwsArgumentError);
      expect(() => buildFrame(-1), throwsArgumentError);
      expect(() => buildFrame(0x01, [256]), throwsArgumentError);
      expect(() => buildFrame(0x01, List.filled(15, 0)), throwsArgumentError);
    });
  });

  group('hasValidChecksum (m1/d.java:126–142)', () {
    test('принимает собранный кадр', () {
      expect(hasValidChecksum(buildFrame(0x62)), isTrue);
    });

    test('отклоняет битую checksum', () {
      final frame = buildFrame(0x62);
      frame[1] = 1; // checksum не пересчитана
      expect(hasValidChecksum(frame), isFalse);
    });

    test('отклоняет неверную длину', () {
      expect(hasValidChecksum(List.filled(15, 0)), isFalse);
    });
  });

  group('BCD (a2.a.o0 + a2.a.J)', () {
    test('кодирование', () {
      expect(bcdEncode(0), 0x00);
      expect(bcdEncode(9), 0x09);
      expect(bcdEncode(10), 0x10);
      expect(bcdEncode(24), 0x24);
      expect(bcdEncode(59), 0x59);
      expect(bcdEncode(99), 0x99);
      expect(() => bcdEncode(100), throwsArgumentError);
      expect(() => bcdEncode(-1), throwsArgumentError);
    });

    test('декодирование — обратное', () {
      for (var v = 0; v <= 99; v++) {
        expect(bcdDecode(bcdEncode(v)), v);
      }
    });
  });

  group('endianness helpers', () {
    test('readUint24BE (a2.a.t0)', () {
      expect(readUint24BE([0x01, 0x02, 0x03], 0), 0x010203);
      expect(readUint24BE([0x00, 0x00, 0x00, 0x27, 0x10], 2), 0x002710);
    });

    test('readUint16BE / readUint16LE', () {
      expect(readUint16BE([0x12, 0x34], 0), 0x1234);
      expect(readUint16LE([0x12, 0x34], 0), 0x3412);
    });
  });
}
