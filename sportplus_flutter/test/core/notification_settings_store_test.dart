import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/notifications/notification_settings_store.dart';

/// Формат хранения: один JSON-объект с версией схемы; отсутствие ключа —
/// единственный признак «сохранённых данных нет».
void main() {
  late SharedPreferencesAsync preferences;
  late SharedPreferencesNotificationSettingsStore store;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    preferences = SharedPreferencesAsync();
    store = SharedPreferencesNotificationSettingsStore(
      preferences: preferences,
    );
  });

  const settings = NotificationSettings(
    enabled: false,
    incomingCalls: true,
    sms: true,
    messengers: false,
    otherApps: true,
    vibration: false,
  );

  test('load возвращает null, если данных ещё нет', () async {
    expect(await store.load(), isNull);
  });

  test('save/load сохраняет все шесть полей', () async {
    await store.save(settings);

    expect(await store.load(), settings);
  });

  test('save пишет версию схемы и все поля одним объектом', () async {
    await store.save(settings);

    final raw = await preferences.getString(
      SharedPreferencesNotificationSettingsStore.storageKey,
    );
    expect(raw, isNotNull);
    final json = jsonDecode(raw!) as Map<String, dynamic>;
    expect(json, {
      'version': SharedPreferencesNotificationSettingsStore.schemaVersion,
      'enabled': false,
      'incomingCalls': true,
      'sms': true,
      'messengers': false,
      'otherApps': true,
      'vibration': false,
    });
  });

  test('выбор приложений сохраняется, включая явно пустой набор', () async {
    await store.save(settings.copyWith(enabledAppIds: {13, 6}));

    final loaded = await store.load();
    expect(loaded!.enabledAppIds, {6, 13});
    expect(loaded.isAppEnabled(13), isTrue);
    expect(loaded.isAppEnabled(3), isFalse);

    await store.save(settings.copyWith(enabledAppIds: <int>{}));
    final empty = await store.load();
    expect(empty!.enabledAppIds, isNotNull);
    expect(empty.enabledAppIds, isEmpty);
  });

  test('пакеты «прочих» сохраняются отсортированным списком', () async {
    await store.save(
      settings.copyWith(
        enabledOtherPackages: {'ru.oneme.app', 'com.example.bank'},
      ),
    );

    final raw = await preferences.getString(
      SharedPreferencesNotificationSettingsStore.storageKey,
    );
    final json = jsonDecode(raw!) as Map<String, dynamic>;
    expect(json['version'], 3);
    expect(json['enabledOtherPackages'], <String>[
      'com.example.bank',
      'ru.oneme.app',
    ]);

    final loaded = await store.load();
    expect(loaded!.enabledOtherPackages, {'com.example.bank', 'ru.oneme.app'});
  });

  test(
    'null-набор не пишется, пустой — пишется явным пустым списком',
    () async {
      final key = SharedPreferencesNotificationSettingsStore.storageKey;

      await store.save(settings);
      var json =
          jsonDecode((await preferences.getString(key))!)
              as Map<String, dynamic>;
      expect(json.containsKey('enabledOtherPackages'), isFalse);
      expect((await store.load())!.enabledOtherPackages, isNull);

      await store.save(settings.copyWith(enabledOtherPackages: <String>{}));
      json =
          jsonDecode((await preferences.getString(key))!)
              as Map<String, dynamic>;
      expect(json['enabledOtherPackages'], isEmpty);
      final loaded = await store.load();
      expect(loaded!.enabledOtherPackages, isNotNull);
      expect(loaded.enabledOtherPackages, isEmpty);
    },
  );

  test('дубликаты в сохранённом списке схлопываются при чтении', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{
        'enabled': true,
        'enabledOtherPackages': <String>[
          'ru.oneme.app',
          'ru.oneme.app',
          'com.example.bank',
        ],
      }),
    );

    expect((await store.load())!.enabledOtherPackages, {
      'ru.oneme.app',
      'com.example.bank',
    });
  });

  test('схема v2 без ключа пакетов читается как «все прочие»', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{
        'version': 2,
        'enabled': true,
        'incomingCalls': false,
        'sms': false,
        'messengers': true,
        'otherApps': true,
        'vibration': true,
        'enabledAppIds': <int>[13],
      }),
    );

    final loaded = await store.load();

    expect(loaded!.enabledOtherPackages, isNull);
    expect(loaded.enabledAppIds, {13});
    expect(loaded.otherApps, isTrue);
  });

  test('запись только с пакетами дополняется стартовыми значениями', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{
        'enabledOtherPackages': <String>['ru.oneme.app'],
      }),
    );

    final loaded = await store.load();

    expect(loaded!.enabledOtherPackages, {'ru.oneme.app'});
    expect(loaded.enabled, isTrue);
    expect(loaded.otherApps, isFalse);
  });

  test('некорректные пакеты отклоняются без перезаписи', () async {
    final key = SharedPreferencesNotificationSettingsStore.storageKey;
    for (final bad in <Object>[
      'ru.oneme.app',
      <int>[1, 2],
      <String>['ok', ''],
      <String>['ok', '  '],
      <Object>['ok', 3],
    ]) {
      final raw = jsonEncode(<String, Object>{
        'enabled': true,
        'enabledOtherPackages': bad,
      });
      await preferences.setString(key, raw);

      await expectLater(store.load(), throwsFormatException, reason: '$bad');
      expect(await preferences.getString(key), raw);
    }
  });

  test('частичная запись дополняется стартовыми значениями', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{'messengers': true}),
    );

    final loaded = await store.load();

    // Стартовые значения только для отсутствующих полей; сама запись при
    // чтении не переписывается. otherApps без своего ключа наследует
    // messengers (в старой схеме «прочие» шли вместе с мессенджерами).
    expect(
      loaded,
      const NotificationSettings(
        enabled: true,
        incomingCalls: false,
        sms: false,
        messengers: true,
        otherApps: true,
        vibration: true,
      ),
    );
    final raw = await preferences.getString(
      SharedPreferencesNotificationSettingsStore.storageKey,
    );
    expect(jsonDecode(raw!), <String, Object>{'messengers': true});
  });

  test('запись без версии читается как текущая схема (migration)', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{
        'enabled': true,
        'incomingCalls': true,
        'sms': false,
        'messengers': true,
        'vibration': false,
      }),
    );

    expect(
      await store.load(),
      const NotificationSettings(
        enabled: true,
        incomingCalls: true,
        sms: false,
        messengers: true,
        otherApps: true,
        vibration: false,
      ),
    );
  });

  test('явный otherApps в записи побеждает fallback на messengers', () async {
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      jsonEncode(<String, Object>{'messengers': true, 'otherApps': false}),
    );

    final loaded = await store.load();
    expect(loaded!.messengers, isTrue);
    expect(loaded.otherApps, isFalse);
  });

  test('неизвестная версия схемы отклоняется', () async {
    final raw = jsonEncode(<String, Object>{
      'version': SharedPreferencesNotificationSettingsStore.schemaVersion + 1,
      'enabled': false,
    });
    await preferences.setString(
      SharedPreferencesNotificationSettingsStore.storageKey,
      raw,
    );

    await expectLater(store.load(), throwsFormatException);
    // Повреждённые данные остаются нетронутыми — defaults поверх не пишутся.
    expect(
      await preferences.getString(
        SharedPreferencesNotificationSettingsStore.storageKey,
      ),
      raw,
    );
  });

  test(
    'мусор и пустой объект отклоняются, а не превращаются в defaults',
    () async {
      final key = SharedPreferencesNotificationSettingsStore.storageKey;
      await preferences.setString(key, 'not json');
      await expectLater(store.load(), throwsFormatException);

      await preferences.setString(key, '{}');
      await expectLater(store.load(), throwsFormatException);
    },
  );
}
