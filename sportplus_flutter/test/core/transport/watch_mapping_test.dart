import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/models.dart';
import 'package:sportplus/core/protocol/protocol.dart';
import 'package:sportplus/core/transport/watch_mapping.dart';

void main() {
  WatchAlarm alarm({
    String id = 'watch-1',
    int hour = 7,
    int minute = 30,
    bool enabled = true,
    Set<int> weekdays = const {1, 2, 3, 4, 5},
  }) => WatchAlarm(
    id: id,
    hour: hour,
    minute: minute,
    enabled: enabled,
    weekdays: weekdays,
  );

  group('alarmWeekMask / watchAlarmFromPacket (m1/e.java:64–85)', () {
    test('бит 7 — включён, биты 0..6 — Пн..Вс', () {
      expect(alarmWeekMask(alarm()), 0x80 | 0x1F);
      expect(
        alarmWeekMask(alarm(enabled: false, weekdays: {6, 7})),
        0x20 | 0x40,
      );
      expect(alarmWeekMask(alarm(enabled: false, weekdays: const {})), 0);
    });

    test('некорректные дни (вне 1..7) игнорируются', () {
      expect(alarmWeekMask(alarm(weekdays: {0, 1, 8})), 0x80 | 0x01);
    });

    test('roundtrip через кадр 0x23 → парсер 0x24 → модель', () {
      final source = alarm(
        id: 'watch-2',
        hour: 6,
        minute: 45,
        weekdays: {1, 3, 5, 7},
      );
      final written = WatchCommands.setAlarm(
        id: 2,
        weekMask: alarmWeekMask(source),
        hour: source.hour,
        minute: source.minute,
      );
      // Ответ часов 0x24 использует ту же раскладку байт, что запись 0x23
      // (m1/c.java:30–38), отличается только opcode.
      final response = List<int>.of(written)..[0] = 0x24;
      response[15] = frameChecksum(response);
      final packet = ProtocolParser().parseFrame(response);
      expect(packet, isA<AlarmPacket>());
      final restored = watchAlarmFromPacket(packet as AlarmPacket);
      // id из ответа на единицу меньше записанного — восстанавливается.
      expect(restored.id, 'watch-2');
      expect(restored.hour, 6);
      expect(restored.minute, 45);
      expect(restored.enabled, isTrue);
      expect(restored.weekdays, {1, 3, 5, 7});
    });

    test('выключенный будильник декодируется с enabled=false', () {
      const packet = AlarmPacket(id: 0, hour: 8, minute: 0, weekMask: 0x7F);
      final decoded = watchAlarmFromPacket(packet);
      expect(decoded.id, 'watch-1');
      expect(decoded.enabled, isFalse);
      expect(decoded.weekdays, {1, 2, 3, 4, 5, 6, 7});
    });
  });

  group('resolveAlarmSlot / freeAlarmSlot', () {
    final slots = <int, WatchAlarm>{
      1: alarm(id: 'watch-1'),
      3: alarm(id: 'alarm-1717000000000000'),
    };

    test('id вида watch-N', () {
      expect(resolveAlarmSlot('watch-2', slots), 2);
      expect(resolveAlarmSlot('watch-9', slots), isNull);
    });

    test('id, ранее выданный транспортом для слота', () {
      expect(resolveAlarmSlot('alarm-1717000000000000', slots), 3);
    });

    test('числовой id 1..3', () {
      expect(resolveAlarmSlot('2', slots), 2);
      expect(resolveAlarmSlot('7', slots), isNull);
    });

    test('новый id без привязки — null', () {
      expect(resolveAlarmSlot('alarm-42', slots), isNull);
    });

    test('первый свободный слот', () {
      expect(freeAlarmSlot(slots), 2);
      expect(freeAlarmSlot({1: alarm(), 2: alarm(), 3: alarm()}), isNull);
    });

    test('отключённый слот переиспользуется (add-after-delete)', () {
      expect(
        freeAlarmSlot({1: alarm(), 2: alarm(enabled: false), 3: alarm()}),
        2,
      );
      // Все три слота заняты «удалёнными» (выключенными) будильниками —
      // добавление всё равно возможно.
      expect(
        freeAlarmSlot({
          1: alarm(enabled: false),
          2: alarm(enabled: false),
          3: alarm(enabled: false),
        }),
        1,
      );
    });

    test('отсутствующий слот предпочтительнее отключённого дальше', () {
      expect(freeAlarmSlot({2: alarm(enabled: false)}), 1);
    });

    test('три включённых будильника — свободных слотов нет', () {
      expect(
        freeAlarmSlot({
          1: alarm(id: 'watch-1'),
          2: alarm(id: 'watch-2'),
          3: alarm(id: 'watch-3'),
        }),
        isNull,
      );
    });
  });

  group('disabledAlarmWeekMask (отключение без потери дней)', () {
    test('бит включения снимается, дни сохраняются', () {
      final source = alarm(weekdays: {1, 3, 5, 7});
      expect(alarmWeekMask(source) & 0x80, 0x80);
      expect(disabledAlarmWeekMask(source), 0x55); // Пн+Ср+Пт+Вс без 0x80
    });

    test('будильник без дней остаётся с нулевой маской', () {
      expect(disabledAlarmWeekMask(alarm(weekdays: const {})), 0);
      expect(
        disabledAlarmWeekMask(alarm(enabled: false, weekdays: {6, 7})),
        0x60,
      );
    });
  });

  group('notificationMasks (RemindActivity.java:610–716)', () {
    test('всё выключено — нулевые маски', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: false,
          incomingCalls: true,
          sms: true,
          messengers: true,
          otherApps: true,
          vibration: true,
        ),
      );
      expect((masks.defaultMask, masks.extendMask, masks.otherMask), (0, 0, 0));
    });

    test('звонок + SMS без мессенджеров', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: true,
          sms: true,
          messengers: false,
          otherApps: false,
          vibration: true,
        ),
      );
      expect(
        (masks.defaultMask, masks.extendMask, masks.otherMask),
        (0x03, 0, 0),
      );
    });

    test('мессенджеры поднимают биты 2..7 и extend, кроме Telegram', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: false,
          sms: false,
          messengers: true,
          otherApps: false,
          vibration: false,
        ),
      );
      expect(
        (masks.defaultMask, masks.extendMask, masks.otherMask),
        (0xFC, 0xDF, 0),
      );
    });

    test('Telegram использует бит WeChat (appId 3, default bit 3)', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: false,
          sms: false,
          messengers: true,
          otherApps: true,
          vibration: true,
          enabledAppIds: {13},
        ),
      );
      expect(masks.defaultMask, 0x08);
      expect(masks.extendMask, 0);
      expect(masks.otherMask, 0);
    });

    test('прочие (otherApps) поднимают бит WeChat без otherMask', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: false,
          sms: false,
          messengers: false,
          otherApps: true,
          vibration: true,
        ),
      );
      expect(
        (masks.defaultMask, masks.extendMask, masks.otherMask),
        (0x08, 0, 0),
      );
    });

    test('только звонки — бит 0 без extend/other', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: true,
          sms: false,
          messengers: false,
          otherApps: false,
          vibration: true,
        ),
      );
      expect(
        (masks.defaultMask, masks.extendMask, masks.otherMask),
        (0x01, 0, 0),
      );
    });

    test('только SMS — бит 1 без extend/other', () {
      final masks = notificationMasks(
        const NotificationSettings(
          enabled: true,
          incomingCalls: false,
          sms: true,
          messengers: false,
          otherApps: false,
          vibration: true,
        ),
      );
      expect(
        (masks.defaultMask, masks.extendMask, masks.otherMask),
        (0x02, 0, 0),
      );
    });
  });

  group('маппинг данных (data_semantics.md §1–2)', () {
    test('realtime 0x09: ккал ×0.01, дистанция ×10 м', () {
      final data = watchDataFromRealtime(
        const RealtimePacket(
          steps: 4321,
          heartRate: 77,
          calorie: 12345, // 123.45 ккал
          distance: 321, // 3.21 км
          sportTime: 0,
        ),
        DateTime(2026, 12, 2, 12),
      );
      expect(data.steps, 4321);
      expect(data.calories, 123);
      expect(data.distanceMeters, closeTo(3210.0, 1e-9));
      expect(data.heartRate, 77);
      expect(data.recordedAt, DateTime(2026, 12, 2, 12));
    });

    test('сводка 0x07 → WatchData с последним известным пульсом', () {
      const summary = SportSummary(
        dayIndex: 0,
        year: 2026,
        month: 12,
        day: 2,
        steps: 9000,
        calorie: 40050, // 400.5 ккал
        distance: 650, // 6.5 км
        sportTime: 0,
      );
      final data = watchDataFromSummary(
        summary,
        heartRate: 65,
        recordedAt: DateTime(2026, 12, 2, 18),
      );
      expect(data.steps, 9000);
      expect(data.calories, 401); // 400.5 округляется
      expect(data.distanceMeters, closeTo(6500.0, 1e-9));
      expect(data.heartRate, 65);
    });
  });

  group('история активности из сводки 0x07', () {
    test('использует дату из ответа и переводит калории в ккал', () {
      const summary = SportSummary(
        dayIndex: 3,
        year: 2026,
        month: 11,
        day: 29,
        steps: 7654,
        calorie: 31490,
        distance: 0,
        sportTime: 0,
      );

      final day = activityDayFromSummary(
        summary,
        today: DateTime(2026, 12, 3, 18),
      );

      expect(day.date, DateTime(2026, 11, 29));
      expect(day.steps, 7654);
      expect(day.calories, 315);
    });

    test('при нулевой дате вычисляет её по индексу дня', () {
      const summary = SportSummary(
        dayIndex: 3,
        year: null,
        month: null,
        day: null,
        steps: 100,
        calorie: 500,
        distance: 0,
        sportTime: 0,
      );

      final day = activityDayFromSummary(
        summary,
        today: DateTime(2026, 12, 3, 18),
      );

      expect(day.date, DateTime(2026, 11, 30));
    });
  });

  group('describeBleError', () {
    test('BleTransportException не добавляет префиксов в UI-строки', () {
      const error = BleTransportException('Bluetooth выключен');
      expect('$error', 'Bluetooth выключен');
      expect(error.toString(), isNot(contains('Bad state')));
    });

    test('таймаут', () {
      expect(describeBleError(TimeoutException('x')), contains('не отвечают'));
    });

    test('разрешения', () {
      expect(
        describeBleError(StateError('need permission granted')),
        contains('разрешен'),
      );
    });

    test('выключенный Bluetooth', () {
      expect(
        describeBleError(StateError('Bluetooth is off')),
        contains('Bluetooth выключен'),
      );
    });

    test('GATT 133 распознаётся как потеря связи', () {
      final error = StateError(
        'FlutterBluePlusException | writeCharacteristic | '
        'android-code: 133 | GATT_ERROR',
      );

      expect(isGatt133Error(error), isTrue);
      expect(describeBleError(error), contains('потеряна'));
      expect(describeBleError(error), isNot(contains('StateError')));
    });

    test('другие ошибки не принимаются за GATT 133', () {
      expect(isGatt133Error(StateError('GATT_ERROR 8')), isFalse);
      expect(isGatt133Error(StateError('код 133 без GATT')), isFalse);
    });

    test('прочее — fallback с исходным текстом', () {
      expect(
        describeBleError(StateError('weird'), fallback: 'Сбой'),
        'Сбой: Bad state: weird',
      );
    });
  });
}
