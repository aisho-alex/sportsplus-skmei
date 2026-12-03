import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/models/activity_day.dart';
import 'package:sportplus/core/models/ble_log_entry.dart';
import 'package:sportplus/core/models/watch_device.dart';

void main() {
  late SharedPreferencesAsync preferences;
  late SharedPreferencesAppStateStore store;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    preferences = SharedPreferencesAsync();
    store = SharedPreferencesAppStateStore(preferences: preferences);
  });

  test('load возвращает null, если состояние ещё не сохранялось', () async {
    expect(await store.load(), isNull);
  });

  test('save/load восстанавливает последние часы и все поля журнала', () async {
    final timestamp = DateTime.utc(2026, 12, 3, 8, 45, 12, 345);
    await store.save(
      AppStateSnapshot(
        lastDevice: const WatchDevice(
          id: '00:55:44:5B:50:D8',
          name: 'XWatch',
          rssi: -58,
        ),
        log: <BleLogEntry>[
          BleLogEntry(
            timestamp: timestamp,
            direction: LogDirection.appToWatch,
            message: 'Синхронизация времени',
            detail: '01 02 03',
          ),
          BleLogEntry(
            timestamp: timestamp.add(const Duration(seconds: 1)),
            direction: LogDirection.watchToApp,
            message: 'Ответ часов',
          ),
        ],
        activityHistory: <ActivityDay>[
          ActivityDay(
            date: DateTime.utc(2026, 12, 2),
            steps: 8765,
            calories: 359,
          ),
          ActivityDay(
            date: DateTime.utc(2026, 12, 3),
            steps: 4321,
            calories: 177,
          ),
        ],
      ),
    );

    final loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.lastDevice!.id, '00:55:44:5B:50:D8');
    expect(loaded.lastDevice!.name, 'XWatch');
    expect(loaded.lastDevice!.rssi, -58);
    expect(loaded.log, hasLength(2));
    expect(loaded.log[0].timestamp, timestamp);
    expect(loaded.log[0].direction, LogDirection.appToWatch);
    expect(loaded.log[0].message, 'Синхронизация времени');
    expect(loaded.log[0].detail, '01 02 03');
    expect(loaded.log[1].direction, LogDirection.watchToApp);
    expect(loaded.log[1].detail, isNull);
    expect(loaded.activityHistory, hasLength(2));
    expect(loaded.activityHistory[0].date, DateTime.utc(2026, 12, 2));
    expect(loaded.activityHistory[0].steps, 8765);
    expect(loaded.activityHistory[0].calories, 359);
    expect(loaded.activityHistory[1].steps, 4321);
  });

  test('сохраняется один версионированный JSON-объект', () async {
    await store.save(
      AppStateSnapshot(
        lastDevice: const WatchDevice(id: 'watch-1', name: 'XWatch'),
        log: <BleLogEntry>[
          BleLogEntry(
            timestamp: DateTime.utc(2026, 12, 3),
            direction: LogDirection.system,
            message: 'Тест',
          ),
        ],
      ),
    );

    final raw = await preferences.getString(
      SharedPreferencesAppStateStore.storageKey,
    );
    final json = jsonDecode(raw!) as Map<String, dynamic>;
    expect(json['version'], SharedPreferencesAppStateStore.schemaVersion);
    expect(json['lastDevice'], <String, Object?>{
      'id': 'watch-1',
      'name': 'XWatch',
      'rssi': null,
    });
    expect(json['log'], <Object?>[
      <String, Object?>{
        'timestamp': '2026-12-03T00:00:00.000Z',
        'direction': 'system',
        'message': 'Тест',
        'detail': null,
      },
    ]);
  });

  test('пустое состояние сохраняет отключение и очистку журнала', () async {
    await store.save(const AppStateSnapshot());

    final loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.lastDevice, isNull);
    expect(loaded.log, isEmpty);
  });

  test(
    'неизвестная версия и повреждённая запись журнала отклоняются',
    () async {
      await preferences.setString(
        SharedPreferencesAppStateStore.storageKey,
        jsonEncode(<String, Object>{'version': 2, 'log': <Object>[]}),
      );
      await expectLater(store.load(), throwsFormatException);

      await preferences.setString(
        SharedPreferencesAppStateStore.storageKey,
        jsonEncode(<String, Object>{
          'version': 1,
          'log': <Object>[
            <String, Object>{'message': 'Нет времени и направления'},
          ],
        }),
      );
      await expectLater(store.load(), throwsFormatException);

      await preferences.setString(
        SharedPreferencesAppStateStore.storageKey,
        jsonEncode(<String, Object>{
          'version': 1,
          'activityHistory': <Object>[
            <String, Object>{'date': 'не дата', 'steps': 100},
          ],
        }),
      );
      await expectLater(store.load(), throwsFormatException);
    },
  );
}
