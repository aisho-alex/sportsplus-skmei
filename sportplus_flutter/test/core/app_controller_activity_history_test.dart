import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/models/activity_day.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final controllers = <AppController>[];

  tearDown(() {
    for (final controller in controllers) {
      controller.dispose();
    }
    controllers.clear();
  });

  Future<AppController> initialize(
    FakeTransport transport, {
    AppStateStore? store,
  }) async {
    final controller = AppController(
      transport: transport,
      appStateStore: store,
      clock: () => DateTime(2026, 12, 3, 10, 30),
    );
    controllers.add(controller);
    await controller.initialize();
    return controller;
  }

  test('без подключения история не запрашивается', () async {
    final transport = FakeTransport();
    final controller = await initialize(transport);

    expect(await controller.requestActivityHistory(), isFalse);

    expect(transport.sentCommands, isEmpty);
    expect(controller.lastError, 'Сначала подключите часы');
    expect(controller.isActivityHistoryLoading, isFalse);
  });

  test(
    'полученные дни сортируются и остаются доступны без подключения',
    () async {
      final transport = FakeTransport();
      final controller = await initialize(transport);
      await controller.connect(FakeTransport.device);
      await pumpEventQueue();

      expect(await controller.requestActivityHistory(), isTrue);
      expect(
        transport.sentCommands.single,
        isA<RequestActivityHistoryCommand>(),
      );
      transport.emit(
        ActivityHistoryReceived(<ActivityDay>[
          ActivityDay(date: DateTime(2026, 12, 3), steps: 5000, calories: 205),
          ActivityDay(date: DateTime(2026, 12, 1), steps: 7000, calories: 287),
        ]),
      );
      await pumpEventQueue();

      expect(controller.activityHistory, hasLength(2));
      expect(controller.activityHistory.first.date, DateTime(2026, 12, 1));
      expect(controller.activityHistory.last.steps, 5000);
      expect(controller.isActivityHistoryLoading, isFalse);

      await controller.disconnect();
      await pumpEventQueue();
      expect(controller.activityHistory, hasLength(2));
    },
  );

  test('история сохраняется и восстанавливается после перезапуска', () async {
    final store = FakeAppStateStore();
    final transport = FakeTransport();
    await initialize(transport, store: store);
    final days = <ActivityDay>[
      ActivityDay(date: DateTime(2026, 12, 2), steps: 8123, calories: 333),
    ];

    transport.emit(ActivityHistoryReceived(days));
    await pumpEventQueue();

    expect(store.saved?.activityHistory.single.steps, 8123);

    final restored = await initialize(FakeTransport(), store: store);
    expect(restored.activityHistory.single.date, DateTime(2026, 12, 2));
    expect(restored.activityHistory.single.calories, 333);
  });

  test(
    'свежая история не затирается завершившейся загрузкой состояния',
    () async {
      final store = FakeAppStateStore()
        ..saved = AppStateSnapshot(
          activityHistory: <ActivityDay>[
            ActivityDay(date: DateTime(2026, 11, 1), steps: 1, calories: 1),
          ],
        )
        ..loadGate = Completer<void>();
      final transport = FakeTransport();
      final controller = AppController(
        transport: transport,
        appStateStore: store,
      );
      controllers.add(controller);
      final initialization = controller.initialize();
      final freshDay = ActivityDay(
        date: DateTime(2026, 12, 3),
        steps: 9000,
        calories: 369,
      );

      transport.emit(ActivityHistoryReceived(<ActivityDay>[freshDay]));
      store.loadGate!.complete();
      await initialization;
      await pumpEventQueue();

      expect(controller.activityHistory.single.steps, 9000);
      expect(store.saved!.activityHistory.single.date, freshDay.date);
    },
  );
}
