import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/protocol/frame.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

/// Hex-дамп кадра в одну строку для сравнения с эталоном.
String hex(List<int> frame) => frame
    .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(' ');

/// Склейка payload всех кадров (b[2..14] до первого нуля) в строку UTF-8.
String reassemble(List<Uint8List> frames) {
  final bytes = <int>[];
  for (final frame in frames) {
    final payload = frame.sublist(2, 15);
    final zero = payload.indexOf(0);
    bytes.addAll(zero < 0 ? payload : payload.sublist(0, zero));
  }
  return utf8.decode(bytes);
}

void main() {
  group('notifyEvent 0x4D (m1/e.java:55–62)', () {
    test('полные кадры для appId 0 (звонок) и 1 (SMS)', () {
      expect(
        hex(PushMessages.notifyEvent(PushAppId.incomingCall)),
        '4D 00 00 00 00 00 00 00 00 00 00 00 00 00 00 4D',
      );
      expect(
        hex(PushMessages.notifyEvent(PushAppId.sms)),
        '4D 01 00 00 00 00 00 00 00 00 00 00 00 00 00 4E',
      );
    });

    test('appId 16 («прочие»): b[1] = 0x10, checksum 0x5D', () {
      expect(
        hex(PushMessages.notifyEvent(PushAppId.other)),
        '4D 10 00 00 00 00 00 00 00 00 00 00 00 00 00 5D',
      );
    });

    test('все appId 0..16 попадают в b[1]', () {
      for (var appId = 0; appId <= 16; appId++) {
        final frame = PushMessages.notifyEvent(appId);
        expect(frame[0], 0x4D);
        expect(frame[1], appId);
        expect(hasValidChecksum(frame), isTrue);
      }
    });

    test('отклоняет appId вне 0..16', () {
      expect(() => PushMessages.notifyEvent(-1), throwsArgumentError);
      expect(() => PushMessages.notifyEvent(17), throwsArgumentError);
      expect(
        () => PushMessages.textFrames(-1, body: 'x'),
        throwsArgumentError,
      );
      expect(
        () => PushMessages.textFrames(17, body: 'x'),
        throwsArgumentError,
      );
    });
  });

  group('opcode = 0x70 + appId (y1/b.java:68)', () {
    test('таблица 0x70..0x80 для appId 0..16', () {
      for (var appId = 0; appId <= 16; appId++) {
        expect(PushMessages.textOpcode(appId), 0x70 + appId);
        expect(PushMessages.textFrames(appId, body: 'x').first[0],
            0x70 + appId);
      }
      expect(PushMessages.textOpcode(0), 0x70); // звонок
      expect(PushMessages.textOpcode(16), 0x80); // «прочие»
    });
  });

  group('однокадровые сообщения: кадр b[1]=0 + терминатор 0x13', () {
    test('WeChat, body «Hi» — пример из outgoing.md §6.2', () {
      final frames = PushMessages.textFrames(PushAppId.weChat, body: 'Hi');
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '73 00 48 69 00 00 00 00 00 00 00 00 00 00 00 24');
      expect(hex(frames[1]),
          '73 13 00 00 00 00 00 00 00 00 00 00 00 00 00 86');
    });

    test('звонок: title «Ann», body «123» → «Ann:123»', () {
      final frames = PushMessages.textFrames(
        PushAppId.incomingCall,
        title: 'Ann',
        body: '123',
      );
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '70 00 41 6E 6E 3A 31 32 33 00 00 00 00 00 00 5D');
      expect(hex(frames[1]),
          '70 13 00 00 00 00 00 00 00 00 00 00 00 00 00 83');
    });

    test('ровно 13 байт — всё ещё один кадр + терминатор', () {
      final frames = PushMessages.textFrames(
        PushAppId.sms,
        body: 'ABCDEFGHIJKLM',
      );
      expect(frames.length, 2);
      expect(frames[0][1], 0x00);
      expect(frames[1][1], 0x13);
      expect(frames[1].sublist(2, 15), List.filled(13, 0));
    });

    test('пустой body отбрасывает сообщение (y1/b.java:209–211)', () {
      expect(PushMessages.textFrames(PushAppId.sms, body: ''), isEmpty);
      expect(
        PushMessages.textFrames(PushAppId.sms, title: 'Ann', body: ''),
        isEmpty,
      );
    });

    test('строка «-:-» превращается в один терминатор (y1/a.java:61)', () {
      final frames = PushMessages.textFrames(PushAppId.other, body: '-:-');
      expect(frames.length, 1);
      expect(hex(frames[0]),
          '80 13 00 00 00 00 00 00 00 00 00 00 00 00 00 93');
    });
  });

  group('фрагментация по 13 байт (v0.java:77–90, y1/a.java:83–93)', () {
    test('20 байт → 2 кадра, последний с b[1]=0x13 и без терминатора', () {
      final frames = PushMessages.textFrames(
        PushAppId.sms,
        body: 'ABCDEFGHIJKLMNOPQRST',
      );
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '71 00 41 42 43 44 45 46 47 48 49 4A 4B 4C 4D 0C');
      expect(hex(frames[1]),
          '71 13 4E 4F 50 51 52 53 54 00 00 00 00 00 00 BB');
    });

    test('14 байт → 2 кадра (не один + терминатор)', () {
      final frames = PushMessages.textFrames(
        PushAppId.sms,
        body: 'ABCDEFGHIJKLMN',
      );
      expect(frames.length, 2);
      expect(frames[0][1], 0x00);
      expect(frames[1][1], 0x13);
      expect(reassemble(frames), 'ABCDEFGHIJKLMN');
    });

    test('259 байт (title 48 + «:» + body 210) → ровно 20 кадров', () {
      final frames = PushMessages.textFrames(
        PushAppId.other,
        title: 'A' * 48,
        body: 'B' * 210,
      );
      expect(frames.length, kPushMaxFrames);
      for (var i = 0; i < 19; i++) {
        expect(frames[i][1], i);
      }
      expect(frames[19][1], 0x13);
      // Кадр 19: байты 247..258 строки — 12 × 'B', хвост добит нулём.
      expect(hex(frames[19]),
          '80 13 42 42 42 42 42 42 42 42 42 42 42 42 00 AB');
      expect(hex(frames[0]),
          '80 00 41 41 41 41 41 41 41 41 41 41 41 41 41 CD');
      expect(reassemble(frames), '${'A' * 48}:${'B' * 210}');
    });

    test('все кадры — 16 байт с валидной checksum', () {
      final frames = PushMessages.textFrames(
        PushAppId.telegram,
        title: 'Заголовок уведомления',
        body: 'Длинное тело сообщения, которое гарантированно '
            'не помещается в один кадр протокола',
      );
      expect(frames.length, greaterThan(1));
      for (final frame in frames) {
        expect(frame.length, kFrameLength);
        expect(hasValidChecksum(frame), isTrue);
      }
    });
  });

  group('усечение title/body (y1/b.java:216–250)', () {
    test('title усекается до 48 байт, символ на границе не режется', () {
      final frames = PushMessages.textFrames(
        PushAppId.email,
        title: 'C' * 60,
        body: 'DDDDD',
      );
      expect(reassemble(frames), '${'C' * 48}:DDDDD');
    });

    test('title из кириллицы: 30 символов (60 байт) → 24 символа (48 байт)',
        () {
      final frames = PushMessages.textFrames(
        PushAppId.weChat,
        title: 'я' * 30,
        body: 'q',
      );
      expect(reassemble(frames), '${'я' * 24}:q');
    });

    test('title ровно 48 байт не усекается', () {
      final frames = PushMessages.textFrames(
        PushAppId.sms,
        title: 'T' * 48,
        body: 'x',
      );
      expect(reassemble(frames), '${'T' * 48}:x');
    });

    test('body усекается до 258 − len(title) байт', () {
      final frames = PushMessages.textFrames(
        PushAppId.sms,
        body: 'B' * 300,
      );
      expect(frames.length, kPushMaxFrames);
      expect(reassemble(frames), 'B' * 258);
    });

    test('лимит считается по байтам, а не символам', () {
      // 24 китайских иероглифа = 72 байта > 48 → остаётся 16 (48 байт).
      final frames = PushMessages.textFrames(
        PushAppId.qq,
        title: '通' * 24,
        body: 'x',
      );
      expect(reassemble(frames), '${'通' * 16}:x');
    });
  });

  group('Unicode', () {
    test('кириллица режется между кадрами посередине символа', () {
      // «приветмир» = 18 байт UTF-8; граница кадра (13) — внутри «м».
      final frames = PushMessages.textFrames(
        PushAppId.telegram,
        body: 'приветмир',
      );
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '7D 00 D0 BF D1 80 D0 B8 D0 B2 D0 B5 D1 82 D0 0F');
      expect(hex(frames[1]),
          '7D 13 BC D0 B8 D1 80 00 00 00 00 00 00 00 00 25');
      // Склейка payload до декодирования восстанавливает строку.
      expect(reassemble(frames), 'приветмир');
    });

    test('emoji (суррогатная пара) кодируется 4 байтами UTF-8', () {
      final frames = PushMessages.textFrames(
        PushAppId.whatsapp,
        body: 'a😀b',
      );
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '76 00 61 F0 9F 98 80 62 00 00 00 00 00 00 00 E0');
      expect(hex(frames[1]),
          '76 13 00 00 00 00 00 00 00 00 00 00 00 00 00 89');
    });

    test('одиночный суррогат кодируется как «?», как getBytes() на Android',
        () {
      final frames = PushMessages.textFrames(
        PushAppId.qq,
        body: 'a${String.fromCharCode(0xD800)}b',
      );
      expect(frames.length, 2);
      expect(hex(frames[0]),
          '72 00 61 3F 62 00 00 00 00 00 00 00 00 00 00 74');
    });

    test('одиночный суррогат в title не падает и не ломает лимит', () {
      final frames = PushMessages.textFrames(
        PushAppId.other,
        title: String.fromCharCode(0xDC00),
        body: 'x',
      );
      expect(reassemble(frames), '?:x');
      for (final frame in frames) {
        expect(hasValidChecksum(frame), isTrue);
      }
    });
  });
}
