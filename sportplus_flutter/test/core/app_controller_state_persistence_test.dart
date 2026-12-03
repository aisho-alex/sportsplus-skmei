import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/models/ble_log_entry.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferencesAsync preferences;
  late List<AppController> controllers;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    preferences = SharedPreferencesAsync();
    controllers = <AppController>[];
  });

  tearDown(() {
    for (final controller in controllers) {
      controller.dispose();
    }
  });

  Future<AppController> initialize(FakeTransport transport) async {
    final controller = AppController(
      transport: transport,
      appStateStore: SharedPreferencesAppStateStore(preferences: preferences),
      appStateSaveDelay: Duration.zero,
      clock: () => DateTime(2026, 12, 3, 10, 30),
    );
    controllers.add(controller);
    await controller.initialize();
    return controller;
  }

  Future<AppStateSnapshot?> loadState() =>
      SharedPreferencesAppStateStore(preferences: preferences).load();

  test(
    'после перезапуска часы и журнал восстанавливаются, соединение автоматическое',
    () async {
      final firstTransport = FakeTransport();
      final first = await initialize(firstTransport);
      await first.connect(FakeTransport.device);
      final entry = BleLogEntry(
        timestamp: DateTime.utc(2026, 12, 3, 7, 15),
        direction: LogDirection.watchToApp,
        message: 'Сохранённый ответ часов',
        detail: '13 64',
      );
      firstTransport.emit(LogEntryAdded(entry));
      await pumpEventQueue();

      final beforeRestart = await loadState();
      expect(beforeRestart!.lastDevice, FakeTransport.device);
      expect(
        beforeRestart.log.any((item) => item.message == entry.message),
        isTrue,
      );

      final secondTransport = FakeTransport();
      final second = await initialize(secondTransport);
      await pumpEventQueue();

      expect(second.isConnected, isTrue);
      expect(second.lastDevice, FakeTransport.device);
      expect(second.lastDevice!.name, 'SKMEI 1301');
      final restored = second.log.firstWhere(
        (item) => item.message == entry.message,
      );
      expect(restored.timestamp, entry.timestamp);
      expect(restored.direction, entry.direction);
      expect(restored.detail, entry.detail);
      expect(second.log.first.message, contains('Демо-режим'));

      expect(secondTransport.connectCalls, 1);
    },
  );

  test('серия записей журнала сохраняется одним последним снимком', () async {
    final store = FakeAppStateStore();
    final transport = FakeTransport();
    final controller = AppController(
      transport: transport,
      appStateStore: store,
      appStateSaveDelay: const Duration(milliseconds: 20),
      clock: () => DateTime(2026, 12, 3, 10, 30),
    );
    controllers.add(controller);
    await controller.initialize();
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
    final baseline = store.saveCalls;

    for (var index = 0; index < 20; index++) {
      transport.emit(
        LogEntryAdded(
          BleLogEntry(
            timestamp: DateTime.utc(2026, 12, 3, 10, 30),
            direction: LogDirection.system,
            message: 'Запись $index',
          ),
        ),
      );
    }
    await pumpEventQueue();
    expect(store.saveCalls, baseline);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    await pumpEventQueue();

    expect(store.saveCalls, baseline + 1);
    expect(store.saved!.log.first.message, 'Запись 19');
  });

  test('явное отключение очищает привязку, но сохраняет журнал', () async {
    final transport = FakeTransport();
    final controller = await initialize(transport);
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();

    await controller.disconnect();
    await pumpEventQueue();

    expect(controller.lastDevice, isNull);
    final saved = await loadState();
    expect(saved!.lastDevice, isNull);
    expect(saved.log, isNotEmpty);

    final afterRestart = await initialize(FakeTransport());
    expect(afterRestart.lastDevice, isNull);
    expect(afterRestart.log.length, greaterThan(1));
  });

  test('непреднамеренный разрыв не стирает последние часы', () async {
    final transport = FakeTransport();
    final controller = await initialize(transport);
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();

    transport.emit(const WatchDisconnected(reason: 'Связь потеряна'));
    await pumpEventQueue();

    expect(controller.isConnected, isFalse);
    expect(controller.lastDevice, FakeTransport.device);
    expect((await loadState())!.lastDevice, FakeTransport.device);
  });

  test('очистка журнала сохраняется после перезапуска', () async {
    final transport = FakeTransport();
    final controller = await initialize(transport);
    transport.emit(
      LogEntryAdded(
        BleLogEntry(
          timestamp: DateTime.utc(2026, 12, 3),
          direction: LogDirection.system,
          message: 'Запись, которую нужно удалить',
        ),
      ),
    );
    await pumpEventQueue();

    controller.clearLog();
    await pumpEventQueue();

    expect(controller.log, isEmpty);
    expect((await loadState())!.log, isEmpty);

    final afterRestart = await initialize(FakeTransport());
    expect(afterRestart.log, hasLength(1));
    expect(
      afterRestart.log.any(
        (item) => item.message == 'Запись, которую нужно удалить',
      ),
      isFalse,
    );
  });

  test('очистка во время загрузки не возвращает старый журнал', () async {
    final store = FakeAppStateStore()
      ..saved = AppStateSnapshot(
        log: <BleLogEntry>[
          BleLogEntry(
            timestamp: DateTime.utc(2026, 12, 2),
            direction: LogDirection.system,
            message: 'Старая запись',
          ),
        ],
      )
      ..loadGate = Completer<void>();
    final controller = AppController(
      transport: FakeTransport(),
      appStateStore: store,
      clock: () => DateTime(2026, 12, 3, 10, 30),
    );
    controllers.add(controller);

    final initialization = controller.initialize();
    controller.clearLog();
    store.loadGate!.complete();
    await initialization;
    await pumpEventQueue();

    expect(controller.log, isEmpty);
    expect(store.saved!.log, isEmpty);
  });
}
