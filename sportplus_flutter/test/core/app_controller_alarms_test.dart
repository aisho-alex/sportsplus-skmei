import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/models/watch_alarm.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

void main() {
  late FakeTransport transport;
  late AppController controller;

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

  setUp(() async {
    transport = FakeTransport();
    controller = AppController(
      transport: transport,
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
  });

  tearDown(() {
    controller.dispose();
  });

  group('saveAlarm (upsert)', () {
    test('добавляет новый будильник и отправляет SetAlarmCommand', () async {
      final added = alarm(id: 'alarm-new');
      expect(await controller.saveAlarm(added), isTrue);

      expect(controller.alarms, hasLength(1));
      expect(controller.alarms.single.id, 'alarm-new');
      expect(transport.sentCommands, hasLength(1));
      final command = transport.sentCommands.single;
      expect(command, isA<SetAlarmCommand>());
      expect((command as SetAlarmCommand).alarm.id, 'alarm-new');
    });

    test('редактирование с тем же id не создаёт дубликат', () async {
      await controller.saveAlarm(alarm(id: 'watch-2', hour: 7, minute: 30));
      final updated = alarm(
        id: 'watch-2',
        hour: 8,
        minute: 15,
        weekdays: const {6, 7},
      );
      expect(await controller.saveAlarm(updated), isTrue);

      expect(controller.alarms, hasLength(1));
      final stored = controller.alarms.single;
      expect(stored.id, 'watch-2');
      expect(stored.hour, 8);
      expect(stored.minute, 15);
      expect(stored.weekdays, {6, 7});
      expect(transport.sentCommands, hasLength(2));
    });

    test('список остаётся отсортированным по времени', () async {
      await controller.saveAlarm(alarm(id: 'watch-1', hour: 9));
      await controller.saveAlarm(alarm(id: 'watch-2', hour: 6, minute: 45));
      expect(controller.alarms.map((a) => a.id), ['watch-2', 'watch-1']);
    });
  });

  group('однократный будильник', () {
    test('сохраняет дату и отправляет только выбранный день недели', () async {
      final triggerAt = DateTime(2026, 12, 7, 6, 45);
      final oneTime = WatchAlarm(
        id: 'alarm-once',
        hour: 6,
        minute: 45,
        enabled: true,
        weekdays: {triggerAt.weekday},
        oneTimeAt: triggerAt,
      );

      expect(await controller.saveAlarm(oneTime), isTrue);
      expect(controller.alarms.single.oneTimeAt, triggerAt);
      expect(controller.alarms.single.isOneTime, isTrue);
      expect(controller.alarms.single.weekdays, {1});
      expect(
        (transport.sentCommands.single as SetAlarmCommand).alarm.oneTimeAt,
        triggerAt,
      );
    });

    test('прошедшую дату нельзя включить повторно', () async {
      final past = WatchAlarm(
        id: 'alarm-once',
        hour: 6,
        minute: 45,
        enabled: true,
        weekdays: const {1},
        oneTimeAt: DateTime(2026, 11, 30, 6, 45),
      );

      expect(await controller.saveAlarm(past), isFalse);
      expect(controller.alarms, isEmpty);
      expect(transport.sentCommands, isEmpty);
      expect(controller.lastError, contains('в будущем'));
    });
  });

  group('disableAlarm (протокол не удаляет слоты)', () {
    test('отключает будильник, сохраняя время и дни', () async {
      final source = alarm(hour: 6, minute: 45, weekdays: const {1, 3, 5});
      await controller.saveAlarm(source);

      expect(await controller.disableAlarm(source), isTrue);

      // Будильник не исчезает из списка — слот в часах продолжает
      // существовать, просто выключенный.
      expect(controller.alarms, hasLength(1));
      final stored = controller.alarms.single;
      expect(stored.enabled, isFalse);
      expect(stored.hour, 6);
      expect(stored.minute, 45);
      expect(stored.weekdays, {1, 3, 5});

      final command = transport.sentCommands.last;
      expect(command, isA<DeleteAlarmCommand>());
      expect((command as DeleteAlarmCommand).alarmId, source.id);
      expect(command.description, contains('Отключение'));
    });

    test('после отключения можно добавить новый будильник', () async {
      final source = alarm(id: 'watch-1', hour: 6, minute: 45);
      await controller.saveAlarm(source);
      await controller.disableAlarm(source);

      final added = alarm(id: 'alarm-new', hour: 9, minute: 0);
      expect(await controller.saveAlarm(added), isTrue);

      expect(controller.alarms, hasLength(2));
      final disabled = controller.alarms.firstWhere(
        (item) => item.id == 'watch-1',
      );
      expect(disabled.enabled, isFalse);
      expect(disabled.hour, 6);
      expect(disabled.minute, 45);
    });

    test('повторное отключение не дублирует запись', () async {
      final source = alarm();
      await controller.saveAlarm(source);
      await controller.disableAlarm(source);
      await controller.disableAlarm(controller.alarms.single);
      expect(controller.alarms, hasLength(1));
      expect(controller.alarms.single.enabled, isFalse);
    });
  });

  group('ошибки', () {
    test('отказ транспорта возвращает false и попадает в lastError', () async {
      transport.sendError = StateError('Все 3 слота будильников заняты');
      expect(await controller.saveAlarm(alarm(id: 'alarm-new')), isFalse);
      expect(controller.lastError, contains('слота'));
    });

    test('CommandCompleted с ошибкой показывает текст транспорта', () async {
      final command = SetAlarmCommand(alarm(id: 'alarm-new'));
      transport.emit(
        CommandCompleted(
          command,
          success: false,
          message:
              'Все 3 слота будильников на часах заняты включёнными — '
              'сначала отключите один из них',
        ),
      );
      await pumpEventQueue();
      expect(controller.lastError, contains('заняты включёнными'));
    });

    test('без подключения команды не отправляются', () async {
      await controller.disconnect();
      await pumpEventQueue();
      transport.sentCommands.clear();

      expect(await controller.saveAlarm(alarm(id: 'alarm-new')), isFalse);
      expect(await controller.disableAlarm(alarm()), isFalse);
      expect(transport.sentCommands, isEmpty);
      expect(controller.lastError, contains('подключите часы'));
    });
  });
}
