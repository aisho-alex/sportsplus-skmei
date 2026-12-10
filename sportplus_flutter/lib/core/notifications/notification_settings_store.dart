import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_settings.dart';

/// Хранилище настроек уведомлений между запусками приложения.
///
/// [load] возвращает `null`, только если сохранённых данных ещё нет: в этом
/// случае вызывающий использует стартовые значения и ничего не пишет обратно.
abstract class NotificationSettingsStore {
  Future<NotificationSettings?> load();

  Future<void> save(NotificationSettings settings);
}

/// Реализация на `shared_preferences` 2.5.6.
///
/// Все поля пишутся одним JSON-объектом под одним ключом: запись остаётся
/// согласованной, а версия схемы позволяет менять формат без потери данных.
class SharedPreferencesNotificationSettingsStore
    implements NotificationSettingsStore {
  factory SharedPreferencesNotificationSettingsStore({
    SharedPreferencesAsync? preferences,
  }) => SharedPreferencesNotificationSettingsStore._(preferences);

  SharedPreferencesNotificationSettingsStore._(this._preferences);

  /// Ключ хранения. JSON, а не отдельные bool-ключи, чтобы не получить
  /// наполовину записанный набор настроек.
  static const String storageKey = 'notification_settings';

  /// Версия схемы. Поля, добавленные в будущих версиях, получат значения
  /// по умолчанию при чтении старой записи.
  static const int schemaVersion = 3;

  SharedPreferencesAsync? _preferences;

  // Создаём лениво: в тестах плагин может быть не зарегистрирован, и
  // конструктор SharedPreferencesAsync бросил бы StateError ещё до загрузки.
  SharedPreferencesAsync get _prefs =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<NotificationSettings?> load() async {
    final raw = await _prefs.getString(storageKey);
    if (raw == null) return null;

    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Ожидался JSON-объект с настройками уведомлений',
      );
    }
    return _decode(decoded);
  }

  NotificationSettings _decode(Map<String, dynamic> json) {
    final version = json['version'];
    if (version != null &&
        (version is! int || version < 1 || version > schemaVersion)) {
      throw FormatException(
        'Неподдерживаемая версия настроек уведомлений: $version',
      );
    }

    bool? read(String key) => json[key] is bool ? json[key] as bool : null;

    final enabled = read('enabled');
    final incomingCalls = read('incomingCalls');
    final sms = read('sms');
    final messengers = read('messengers');
    final otherApps = read('otherApps');
    final vibration = read('vibration');
    final rawAppIds = json['enabledAppIds'];
    if (rawAppIds != null &&
        (rawAppIds is! List<dynamic> ||
            rawAppIds.any((id) => id is! int || id < 2 || id > 16))) {
      throw const FormatException('Некорректный список приложений');
    }
    final enabledAppIds = rawAppIds == null
        ? null
        : (rawAppIds as List<dynamic>).cast<int>().toSet();
    final rawOtherPackages = json['enabledOtherPackages'];
    if (rawOtherPackages != null &&
        (rawOtherPackages is! List<dynamic> ||
            rawOtherPackages.any(
              (name) => name is! String || name.trim().isEmpty,
            ))) {
      throw const FormatException('Некорректный список прочих приложений');
    }
    // Отсутствие ключа — старый режим «все прочие»; пустой список —
    // явный запрет всех пакетов.
    final enabledOtherPackages = rawOtherPackages == null
        ? null
        : (rawOtherPackages as List<dynamic>).cast<String>().toSet();
    if (enabled == null &&
        incomingCalls == null &&
        sms == null &&
        messengers == null &&
        otherApps == null &&
        vibration == null &&
        rawAppIds == null &&
        rawOtherPackages == null) {
      throw const FormatException(
        'В настройках уведомлений нет известных полей',
      );
    }

    // Стартовые значения используются только для полей, которых нет в
    // сохранённой записи (частичная запись/старая схема). Обратно они не
    // записываются — иначе «санитизированные» значения затирали бы данные.
    const defaults = NotificationSettings.initial();
    return NotificationSettings(
      enabled: enabled ?? defaults.enabled,
      incomingCalls: incomingCalls ?? defaults.incomingCalls,
      sms: sms ?? defaults.sms,
      messengers: messengers ?? defaults.messengers,
      // Поле появилось позже: в старых записях «прочие» (appId 16) шли
      // вместе с мессенджерами, поэтому fallback — сохранённое messengers.
      otherApps: otherApps ?? messengers ?? defaults.otherApps,
      vibration: vibration ?? defaults.vibration,
      enabledAppIds: enabledAppIds,
      enabledOtherPackages: enabledOtherPackages,
    );
  }

  @override
  Future<void> save(NotificationSettings settings) async {
    await _prefs.setString(
      storageKey,
      jsonEncode(<String, Object>{
        'version': schemaVersion,
        'enabled': settings.enabled,
        'incomingCalls': settings.incomingCalls,
        'sms': settings.sms,
        'messengers': settings.messengers,
        'otherApps': settings.otherApps,
        'vibration': settings.vibration,
        if (settings.enabledAppIds != null)
          'enabledAppIds': settings.enabledAppIds!.toList()..sort(),
        if (settings.enabledOtherPackages != null)
          'enabledOtherPackages': settings.enabledOtherPackages!.toList()
            ..sort(),
      }),
    );
  }
}
