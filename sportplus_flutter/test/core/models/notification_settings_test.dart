import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/protocol/push_messages.dart';

/// Семантика nullable-набора пакетов «прочих»:
/// `null` — все, пустой — ни одного, непустой — allowlist.
void main() {
  const settings = NotificationSettings(
    enabled: true,
    incomingCalls: false,
    sms: false,
    messengers: true,
    otherApps: true,
    vibration: true,
  );

  group('isPackageEnabled', () {
    test('null разрешает любой пакет при включённой категории', () {
      expect(
        settings.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isTrue,
      );
      expect(
        settings.isPackageEnabled(PushAppId.other, 'com.example.bank'),
        isTrue,
      );
    });

    test('выключенная категория запрещает любой пакет', () {
      final disabled = settings.copyWith(otherApps: false);

      expect(
        disabled.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isFalse,
      );
      expect(disabled.isPackageEnabled(PushAppId.other, ''), isFalse);
    });

    test('пустой набор запрещает все пакеты', () {
      final none = settings.copyWith(enabledOtherPackages: <String>{});

      expect(none.isPackageEnabled(PushAppId.other, 'ru.oneme.app'), isFalse);
    });

    test('непустой набор разрешает только перечисленные пакеты', () {
      final selected = settings.copyWith(
        enabledOtherPackages: {'ru.oneme.app', 'com.example.bank'},
      );

      expect(
        selected.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isTrue,
      );
      expect(
        selected.isPackageEnabled(PushAppId.other, 'com.example.bank'),
        isTrue,
      );
      expect(
        selected.isPackageEnabled(PushAppId.other, 'com.example.chat'),
        isFalse,
      );
    });

    test('набор не влияет на приложения с собственным appId', () {
      final none = settings.copyWith(enabledOtherPackages: <String>{});

      expect(none.isPackageEnabled(PushAppId.telegram, 'org.telegram'), isTrue);
      expect(none.isPackageEnabled(PushAppId.whatsapp, 'com.whatsapp'), isTrue);
      expect(none.isPackageEnabled(PushAppId.incomingCall, 'phone'), isTrue);
    });

    test('явный список приложений важнее флага otherApps', () {
      final telegramOnly = settings.copyWith(enabledAppIds: {13});
      expect(
        telegramOnly.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isFalse,
      );

      final otherEnabled = settings.copyWith(
        otherApps: false,
        enabledAppIds: {PushAppId.other},
      );
      expect(
        otherEnabled.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isTrue,
      );
    });

    test('явный список приложений сочетается с allowlist пакетов', () {
      final otherEnabled = settings.copyWith(
        enabledAppIds: {PushAppId.other},
        enabledOtherPackages: {'ru.oneme.app'},
      );

      expect(
        otherEnabled.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isTrue,
      );
      expect(
        otherEnabled.isPackageEnabled(PushAppId.other, 'com.example.chat'),
        isFalse,
      );

      final otherDisabled = settings.copyWith(
        enabledAppIds: {PushAppId.telegram},
        enabledOtherPackages: {'ru.oneme.app'},
      );
      expect(
        otherDisabled.isPackageEnabled(PushAppId.other, 'ru.oneme.app'),
        isFalse,
      );
    });
  });

  group('copyWith', () {
    test('nullable-поля не меняются без явного значения', () {
      final source = settings.copyWith(
        enabledAppIds: {13},
        enabledOtherPackages: {'ru.oneme.app'},
      );

      final copy = source.copyWith(messengers: false);

      expect(copy.enabledAppIds, {13});
      expect(copy.enabledOtherPackages, {'ru.oneme.app'});
      expect(copy.messengers, isFalse);
    });

    test('значение заменяет набор, флаг сбрасывает его в null', () {
      final source = settings.copyWith(
        enabledAppIds: {13},
        enabledOtherPackages: {'ru.oneme.app'},
      );

      final replaced = source.copyWith(
        enabledOtherPackages: {'com.example.bank'},
      );
      expect(replaced.enabledOtherPackages, {'com.example.bank'});

      final cleared = replaced.copyWith(clearEnabledOtherPackages: true);
      expect(cleared.enabledOtherPackages, isNull);
      expect(cleared.enabledAppIds, {13});

      final clearedApps = cleared.copyWith(clearEnabledAppIds: true);
      expect(clearedApps.enabledAppIds, isNull);
    });
  });

  group('равенство', () {
    test('порядок элементов в наборах не важен', () {
      final left = settings.copyWith(
        enabledAppIds: {13, 6},
        enabledOtherPackages: {'b', 'a'},
      );
      final right = settings.copyWith(
        enabledAppIds: {6, 13},
        enabledOtherPackages: {'a', 'b'},
      );

      expect(left, right);
      expect(left.hashCode, right.hashCode);
    });

    test('null и пустой набор различаются', () {
      final all = settings;
      final none = settings.copyWith(enabledOtherPackages: <String>{});

      expect(all, isNot(none));
      expect(all.hashCode, isNot(none.hashCode));
    });

    test('разные наборы пакетов не равны', () {
      final first = settings.copyWith(enabledOtherPackages: {'a'});
      final second = settings.copyWith(enabledOtherPackages: {'b'});

      expect(first, isNot(second));
    });
  });
}
