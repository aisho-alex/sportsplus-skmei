import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/push_notification.dart';
import 'package:sportplus/core/protocol/frame.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

void main() {
  group('PushNotification — валидация', () {
    test('значения по умолчанию: appId «прочие», пустой title', () {
      final notification = PushNotification(body: 'Привет');
      expect(notification.appId, PushAppId.other);
      expect(notification.title, isEmpty);
      expect(notification.body, 'Привет');
    });

    test('label — title, а при пустом title — body', () {
      expect(
        PushNotification(title: 'Банк', body: 'Код 1234').label,
        'Банк',
      );
      expect(PushNotification(body: 'Код 1234').label, 'Код 1234');
    });

    test('отклоняет appId вне 0..16', () {
      expect(() => PushNotification(appId: -1, body: 'x'),
          throwsArgumentError);
      expect(() => PushNotification(appId: 17, body: 'x'),
          throwsArgumentError);
      expect(PushNotification(appId: 0, body: 'x').appId, 0);
      expect(PushNotification(appId: 16, body: 'x').appId, 16);
    });

    test('отклоняет пустой body', () {
      expect(() => PushNotification(body: ''), throwsArgumentError);
      expect(() => PushNotification(title: 't', body: ''), throwsArgumentError);
    });
  });

  group('PushNotification — кадры', () {
    test('eventFrame — 0x4D с appId в b[1]', () {
      final notification =
          PushNotification(appId: PushAppId.sms, body: 'Текст');
      final frame = notification.eventFrame();
      expect(frame[0], 0x4D);
      expect(frame[1], PushAppId.sms);
      expect(hasValidChecksum(frame), isTrue);
    });

    test('textFrames — opcode 0x70 + appId, валидный checksum', () {
      final notification = PushNotification(
        appId: PushAppId.telegram,
        title: 'TG',
        body: 'Привет',
      );
      final frames = notification.textFrames();
      expect(frames, isNotEmpty);
      for (final frame in frames) {
        expect(frame[0], 0x70 + PushAppId.telegram);
        expect(frame.length, kFrameLength);
        expect(hasValidChecksum(frame), isTrue);
      }
      // Однокадровое сообщение: кадр с b[1]=0 + терминатор 0x13.
      expect(frames.length, 2);
      expect(frames[0][1], 0);
      expect(frames[1][1], kPushLastFragmentMarker);
    });

    test('textFrames совпадают с прямым вызовом кодека', () {
      final notification =
          PushNotification(appId: 3, title: 'WeChat', body: '你好');
      expect(
        notification.textFrames(),
        PushMessages.textFrames(3, title: 'WeChat', body: '你好'),
      );
    });

    test('длинное сообщение: последний кадр с маркером 0x13', () {
      final notification =
          PushNotification(body: 'a' * 100); // 8 кадров по 13 байт
      final frames = notification.textFrames();
      expect(frames.length, greaterThan(2));
      expect(frames.last[1], kPushLastFragmentMarker);
      for (final Uint8List frame in frames.sublist(0, frames.length - 1)) {
        expect(frame[1], isNot(kPushLastFragmentMarker));
      }
    });
  });
}
