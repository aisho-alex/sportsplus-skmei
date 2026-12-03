import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models/activity_day.dart';
import 'models/ble_log_entry.dart';
import 'models/watch_device.dart';

class AppStateSnapshot {
  const AppStateSnapshot({
    this.lastDevice,
    this.log = const <BleLogEntry>[],
    this.activityHistory = const <ActivityDay>[],
  });

  final WatchDevice? lastDevice;
  final List<BleLogEntry> log;
  final List<ActivityDay> activityHistory;
}

abstract class AppStateStore {
  Future<AppStateSnapshot?> load();

  Future<void> save(AppStateSnapshot state);
}

class SharedPreferencesAppStateStore implements AppStateStore {
  factory SharedPreferencesAppStateStore({
    SharedPreferencesAsync? preferences,
  }) => SharedPreferencesAppStateStore._(preferences);

  SharedPreferencesAppStateStore._(this._preferences);

  static const String storageKey = 'app_state';
  static const int schemaVersion = 1;

  SharedPreferencesAsync? _preferences;

  SharedPreferencesAsync get _prefs =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<AppStateSnapshot?> load() async {
    final raw = await _prefs.getString(storageKey);
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Ожидался JSON-объект с состоянием приложения',
      );
    }
    return _decode(decoded);
  }

  AppStateSnapshot _decode(Map<String, dynamic> json) {
    final version = json['version'];
    if (version != null &&
        (version is! int || version < 1 || version > schemaVersion)) {
      throw FormatException('Неподдерживаемая версия состояния: $version');
    }
    if (!json.containsKey('lastDevice') &&
        !json.containsKey('log') &&
        !json.containsKey('activityHistory')) {
      throw const FormatException('В состоянии приложения нет известных полей');
    }
    return AppStateSnapshot(
      lastDevice: _decodeDevice(json['lastDevice']),
      log: _decodeLog(json['log']),
      activityHistory: _decodeActivityHistory(json['activityHistory']),
    );
  }

  WatchDevice? _decodeDevice(Object? value) {
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Некорректные данные последних часов');
    }
    final id = value['id'];
    final name = value['name'];
    final rssi = value['rssi'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      throw const FormatException('У последних часов нет корректных id/name');
    }
    if (rssi != null && rssi is! int) {
      throw const FormatException('Некорректный RSSI последних часов');
    }
    return WatchDevice(id: id, name: name, rssi: rssi as int?);
  }

  List<BleLogEntry> _decodeLog(Object? value) {
    if (value == null) return const <BleLogEntry>[];
    if (value is! List<dynamic>) {
      throw const FormatException('Журнал должен быть JSON-списком');
    }
    return <BleLogEntry>[for (final item in value) _decodeLogEntry(item)];
  }

  BleLogEntry _decodeLogEntry(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Некорректная запись журнала');
    }
    final timestamp = value['timestamp'];
    final direction = value['direction'];
    final message = value['message'];
    final detail = value['detail'];
    if (timestamp is! String || message is! String) {
      throw const FormatException('В записи журнала нет timestamp/message');
    }
    final parsedTimestamp = DateTime.tryParse(timestamp);
    if (parsedTimestamp == null) {
      throw const FormatException('Некорректное время записи журнала');
    }
    if (direction is! String ||
        !LogDirection.values.any((item) => item.name == direction)) {
      throw const FormatException('Некорректное направление записи журнала');
    }
    if (detail != null && detail is! String) {
      throw const FormatException('Некорректные детали записи журнала');
    }
    return BleLogEntry(
      timestamp: parsedTimestamp,
      direction: LogDirection.values.byName(direction),
      message: message,
      detail: detail as String?,
    );
  }

  List<ActivityDay> _decodeActivityHistory(Object? value) {
    if (value == null) return const <ActivityDay>[];
    if (value is! List<dynamic>) {
      throw const FormatException(
        'История активности должна быть JSON-списком',
      );
    }
    return <ActivityDay>[for (final item in value) _decodeActivityDay(item)];
  }

  ActivityDay _decodeActivityDay(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Некорректный день истории активности');
    }
    final date = value['date'];
    final steps = value['steps'];
    final calories = value['calories'];
    final parsedDate = date is String ? DateTime.tryParse(date) : null;
    if (parsedDate == null ||
        steps is! int ||
        steps < 0 ||
        calories is! int ||
        calories < 0) {
      throw const FormatException('Некорректные показатели дня активности');
    }
    return ActivityDay(date: parsedDate, steps: steps, calories: calories);
  }

  @override
  Future<void> save(AppStateSnapshot state) async {
    final device = state.lastDevice;
    await _prefs.setString(
      storageKey,
      jsonEncode(<String, Object?>{
        'version': schemaVersion,
        'lastDevice': device == null
            ? null
            : <String, Object?>{
                'id': device.id,
                'name': device.name,
                'rssi': device.rssi,
              },
        'log': <Map<String, Object?>>[
          for (final entry in state.log)
            <String, Object?>{
              'timestamp': entry.timestamp.toIso8601String(),
              'direction': entry.direction.name,
              'message': entry.message,
              'detail': entry.detail,
            },
        ],
        'activityHistory': <Map<String, Object?>>[
          for (final day in state.activityHistory)
            <String, Object?>{
              'date': day.date.toIso8601String(),
              'steps': day.steps,
              'calories': day.calories,
            },
        ],
      }),
    );
  }
}
