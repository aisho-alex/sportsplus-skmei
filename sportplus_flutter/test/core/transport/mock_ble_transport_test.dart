import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/models/ble_log_entry.dart';
import 'package:sportplus/core/models/push_notification.dart';
import 'package:sportplus/core/models/watch_device.dart';
import 'package:sportplus/core/transport/ble_event.dart';
import 'package:sportplus/core/transport/mock_ble_transport.dart';

void main() {
  MockBleTransport createTransport() => MockBleTransport(
    scanDelay: const Duration(milliseconds: 5),
    connectDelay: const Duration(milliseconds: 5),
    scanDuration: const Duration(milliseconds: 20),
    dataInterval: const Duration(days: 1),
    commandDelay: const Duration(milliseconds: 5),
  );

  const device = WatchDevice(id: 'mock-1', name: 'Демо', rssi: -50);

  Future<void> connect(MockBleTransport transport) async {
    await transport.connect(device);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  group('MockBleTransport.sendNotification', () {
    test('без подключения бросает StateError', () {
      final transport = createTransport();
      expect(
        transport.sendNotification(PushNotification(body: 'Текст')),
        throwsStateError,
      );
    });

    test(
      'подключён: логирует демо-отправку без заявления реальной доставки',
      () async {
        final transport = createTransport();
        final entries = <BleLogEntry>[];
        final sub = transport.events.listen((event) {
          if (event is LogEntryAdded) entries.add(event.entry);
        });
        await connect(transport);
        entries.clear();

        await transport.sendNotification(
          PushNotification(title: 'Банк', body: 'Код 1234'),
        );

        final tx = entries.where((e) => e.direction == LogDirection.appToWatch);
        expect(tx, isNotEmpty);
        expect(tx.first.message, contains('Банк'));
        expect(tx.first.message, contains('не выполняется'));
        expect(entries.every((e) => e.detail == 'mock'), isTrue);
        await sub.cancel();
        await transport.dispose();
      },
    );

    test('после дисконнекта снова бросает StateError', () async {
      final transport = createTransport();
      await connect(transport);
      await transport.disconnect();
      expect(
        transport.sendNotification(PushNotification(body: 'Текст')),
        throwsStateError,
      );
      await transport.dispose();
    });
  });

  group('MockBleTransport.send (история активности)', () {
    test('возвращает 15 дней и подтверждение команды', () async {
      final transport = createTransport();
      ActivityHistoryReceived? received;
      CommandCompleted? completed;
      final sub = transport.events.listen((event) {
        if (event is ActivityHistoryReceived) received = event;
        if (event is CommandCompleted &&
            event.command is RequestActivityHistoryCommand) {
          completed = event;
        }
      });
      await connect(transport);
      received = null;

      await transport.send(const RequestActivityHistoryCommand());
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(received, isNotNull);
      expect(received!.days, hasLength(15));
      expect(
        received!.days.first.date.isBefore(received!.days.last.date),
        isTrue,
      );
      expect(received!.days.every((day) => day.steps > 0), isTrue);
      expect(received!.days.every((day) => day.calories > 0), isTrue);
      expect(completed?.success, isTrue);
      await sub.cancel();
      await transport.dispose();
    });
  });

  group('MockBleTransport.send (будильники)', () {
    test('DeleteAlarmCommand подтверждается как отключение слота', () async {
      final transport = createTransport();
      final completions = <CommandCompleted>[];
      final sub = transport.events.listen((event) {
        if (event is CommandCompleted) completions.add(event);
      });
      await connect(transport);

      await transport.send(const DeleteAlarmCommand('watch-1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(completions, hasLength(1));
      final completion = completions.single;
      expect(completion.success, isTrue);
      expect(completion.message, contains('отключ'));
      expect(completion.message, isNot(contains('удалён')));
      await sub.cancel();
      await transport.dispose();
    });

    test('описание DeleteAlarmCommand называет действие отключением', () {
      expect(
        const DeleteAlarmCommand('watch-2').description,
        contains('Отключение'),
      );
    });
  });
}
