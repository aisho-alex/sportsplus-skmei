import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/models/notification_settings.dart';
import 'package:sportplus/core/notifications/android_notification_bridge.dart';
import 'package:sportplus/core/protocol/push_messages.dart';
import 'package:sportplus/ui/pages/notifications_page.dart';

import '../helpers/test_fakes.dart';

const _bankApp = NotificationAppInfo(
  packageName: 'ru.bank.app',
  label: 'Банк',
  appId: PushAppId.other,
);

const _maxApp = NotificationAppInfo(
  packageName: 'com.example.max',
  label: 'MAX',
  appId: PushAppId.other,
);

const _chatApp = NotificationAppInfo(
  packageName: 'com.example.chat',
  label: 'Чужой чат',
  appId: PushAppId.weChat,
);

void main() {
  Future<AppController> pumpPage(
    WidgetTester tester, {
    FakeNotificationBridge? bridge,
    FakeTransport? transport,
    FakeNotificationSettingsStore? store,
  }) async {
    final controller = AppController(
      transport: transport ?? FakeTransport(),
      notificationBridge: bridge,
      notificationSettingsStore: store,
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        // В приложении страницу перестраивает слушатель в HomeShell;
        // здесь это делает AnimatedBuilder.
        home: Scaffold(
          body: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => NotificationsPage(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(controller.dispose);
    return controller;
  }

  Future<void> connect(WidgetTester tester, AppController controller) async {
    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();
  }

  Future<void> openOtherApps(WidgetTester tester) async {
    final tile = find.text('Список прочих приложений');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Finder otherSwitch(String title) =>
      find.widgetWithText(SwitchListTile, title);

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('без моста карточка честно сообщает об отсутствии источника', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.textContaining('только на Android'), findsOneWidget);
    expect(find.text('Открыть настройки доступа'), findsNothing);
    expect(find.text('Список прочих приложений'), findsNothing);
  });

  testWidgets('с мостом показывает статус доступа и назначение службы', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = false;
    addTearDown(bridge.close);
    await pumpPage(tester, bridge: bridge);

    expect(find.text('Доступ к уведомлениям не выдан'), findsOneWidget);
    expect(find.text('Открыть настройки доступа'), findsOneWidget);
    expect(find.textContaining('foreground-служба'), findsOneWidget);
    expect(find.textContaining('после сворачивания'), findsOneWidget);
  });

  testWidgets('кнопка открывает системные настройки доступа', (tester) async {
    final bridge = FakeNotificationBridge();
    addTearDown(bridge.close);
    await pumpPage(tester, bridge: bridge);

    await tester.tap(find.text('Открыть настройки доступа'));
    await tester.pumpAndSettle();
    expect(bridge.openSettingsCalls, 1);
  });

  testWidgets('при выданном доступе кнопки настроек нет', (tester) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    await pumpPage(tester, bridge: bridge);

    expect(find.text('Доступ к уведомлениям выдан'), findsOneWidget);
    expect(find.text('Открыть настройки доступа'), findsNothing);
  });

  testWidgets('звонки и SMS: subtitle про разрешения, без подключения '
      'тумблеры выключены', (tester) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    await pumpPage(tester, bridge: bridge);

    expect(find.textContaining('«Телефон» и «Контакты»'), findsOneWidget);
    expect(find.textContaining('«SMS» и «Контакты»'), findsOneWidget);

    final switches = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .toList();
    SwitchListTile tileFor(String title) =>
        switches.firstWhere((tile) => (tile.title as Text).data == title);

    expect(tileFor('Входящие звонки').onChanged, isNull);
    expect(tileFor('Входящие звонки').value, isFalse);
    expect(tileFor('SMS').onChanged, isNull);
    expect(tileFor('SMS').value, isFalse);
  });

  testWidgets('после подключения тумблеры звонков/SMS активны и включаются', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);

    await connect(tester, controller);

    SwitchListTile tileFor(String title) => tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .firstWhere((tile) => (tile.title as Text).data == title);

    expect(tileFor('Входящие звонки').onChanged, isNotNull);
    expect(tileFor('SMS').onChanged, isNotNull);

    await tester.tap(find.text('Входящие звонки'));
    await tester.pumpAndSettle();
    expect(controller.notificationSettings.incomingCalls, isTrue);

    await tester.tap(find.widgetWithText(SwitchListTile, 'SMS'));
    await tester.pumpAndSettle();
    expect(controller.notificationSettings.sms, isTrue);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('тумблер «Прочие приложения» переключает otherApps', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);

    await connect(tester, controller);

    final tile = find.widgetWithText(SwitchListTile, 'Прочие приложения');
    expect(tile, findsOneWidget);
    expect(controller.notificationSettings.otherApps, isFalse);

    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(controller.notificationSettings.otherApps, isTrue);
    // Выбор пакетов не задан — действует старый режим «все прочие».
    expect(controller.notificationSettings.enabledOtherPackages, isNull);
    // Мессенджеры при этом остаются выключенными — категории разделены.
    expect(controller.notificationSettings.messengers, isFalse);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('без Android-моста тумблеры звонков/SMS недоступны даже '
      'при подключении', (tester) async {
    final controller = await pumpPage(tester);

    await connect(tester, controller);

    final switches = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .toList();
    SwitchListTile tileFor(String title) =>
        switches.firstWhere((tile) => (tile.title as Text).data == title);

    expect(controller.hasNotificationSource, isFalse);
    expect(tileFor('Входящие звонки').onChanged, isNull);
    expect(tileFor('SMS').onChanged, isNull);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('Telegram включается отдельно в списке приложений', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);

    await tester.ensureVisible(find.text('Выбор приложений'));
    await tester.tap(find.text('Выбор приложений'));
    await tester.pumpAndSettle();
    final telegram = find.widgetWithText(SwitchListTile, 'Telegram');
    await tester.ensureVisible(telegram);
    await tester.tap(telegram);
    await tester.pumpAndSettle();

    expect(controller.notificationSettings.enabledAppIds, {PushAppId.telegram});
    expect(
      controller.notificationSettings.isAppEnabled(PushAppId.telegram),
      isTrue,
    );
    expect(
      controller.notificationSettings.isAppEnabled(PushAppId.weChat),
      isFalse,
    );

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('«Остальные приложения» убраны из фиксированного списка', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);

    expect(find.text('Остальные приложения'), findsNothing);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('блок «прочих» показывает только приложения с appId 16', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp, _chatApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);

    await openOtherApps(tester);

    expect(find.text('Банк'), findsOneWidget);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('Чужой чат'), findsNothing);
    expect(find.text('ru.bank.app'), findsOneWidget);
    expect(bridge.listAppsCalls, 1);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('поиск фильтрует по названию и package name', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    final search = find.byType(TextField);
    await tester.ensureVisible(search);
    await tester.enterText(search, 'банк');
    await tester.pumpAndSettle();
    expect(find.text('Банк'), findsOneWidget);
    expect(find.text('MAX'), findsNothing);

    await tester.enterText(search, 'com.example.max');
    await tester.pumpAndSettle();
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('Банк'), findsNothing);

    await tester.enterText(search, 'нет такого');
    await tester.pumpAndSettle();
    expect(
      find.text('Ничего не найдено по запросу «нет такого».'),
      findsOneWidget,
    );

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('выключение одного приложения в режиме «все» материализует '
      'явный список', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    expect(controller.notificationSettings.enabledOtherPackages, isNull);
    expect(tester.widget<SwitchListTile>(otherSwitch('Банк')).value, isTrue);

    await tapVisible(tester, otherSwitch('Банк'));

    expect(controller.notificationSettings.enabledOtherPackages, {
      'com.example.max',
    });
    expect(controller.notificationSettings.otherApps, isTrue);
    expect(tester.widget<SwitchListTile>(otherSwitch('Банк')).value, isFalse);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('включение одного приложения при пустом выборе добавляет '
      'только его', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Ничего'));
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);
    expect(tester.widget<SwitchListTile>(otherSwitch('Банк')).value, isFalse);

    await tapVisible(tester, otherSwitch('Банк'));
    expect(controller.notificationSettings.enabledOtherPackages, {
      'ru.bank.app',
    });
    expect(controller.notificationSettings.otherApps, isTrue);
    expect(
      controller.notificationSettings.isAppEnabled(PushAppId.other),
      isTrue,
    );

    await tapVisible(tester, otherSwitch('MAX'));
    expect(controller.notificationSettings.enabledOtherPackages, {
      'ru.bank.app',
      'com.example.max',
    });

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('«Все» возвращает режим всех прочих приложений', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Ничего'));
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Все'));
    expect(controller.notificationSettings.enabledOtherPackages, isNull);
    expect(tester.widget<SwitchListTile>(otherSwitch('Банк')).value, isTrue);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('пустой выбор показывает предупреждение, «Все» его убирает', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    final parent = find.widgetWithText(SwitchListTile, 'Прочие приложения');
    await tapVisible(tester, parent);
    expect(controller.notificationSettings.otherApps, isTrue);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Ничего'));

    expect(
      find.textContaining('Ни одно прочее приложение не выбрано'),
      findsOneWidget,
    );
    expect(
      find.text('Ни одно приложение не выбрано — уведомления не передаются'),
      findsOneWidget,
    );
    expect(controller.notificationSettings.otherApps, isTrue);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Все'));

    expect(find.textContaining('Ни одно прочее приложение'), findsNothing);
    expect(
      find.textContaining('Выбраны все прочие приложения'),
      findsOneWidget,
    );

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('родительский тумблер сохраняет выбор пакетов', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Ничего'));
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);

    final parent = find.widgetWithText(SwitchListTile, 'Прочие приложения');
    expect(controller.notificationSettings.otherApps, isFalse);
    await tapVisible(tester, parent);
    expect(controller.notificationSettings.otherApps, isTrue);
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);

    await tapVisible(tester, parent);
    expect(controller.notificationSettings.otherApps, isFalse);
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('во время загрузки показывается индикатор', (tester) async {
    final gate = Completer<void>();
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp]
      ..listAppsGate = gate;
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);

    final tile = find.text('Список прочих приложений');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Загрузка приложений…'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Загрузка приложений…'), findsNothing);
    expect(find.text('Банк'), findsOneWidget);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('ошибка загрузки: сообщение и повторная попытка', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..listAppsError = StateError('нет доступа');
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    expect(
      find.textContaining('Не удалось загрузить список приложений'),
      findsOneWidget,
    );
    expect(find.text('Повторить'), findsOneWidget);

    bridge
      ..listAppsError = null
      ..notificationApps = const [_bankApp];
    await tapVisible(tester, find.text('Повторить'));

    expect(find.textContaining('Не удалось загрузить'), findsNothing);
    expect(find.text('Банк'), findsOneWidget);
    expect(bridge.listAppsCalls, 2);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('пустой ответ моста показывает сообщение', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_chatApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);
    await openOtherApps(tester);

    expect(find.text('Приложения не найдены.'), findsOneWidget);
    expect(find.text('Чужой чат'), findsNothing);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('ранее выбранный пакет без launcher-активности остаётся '
      'отдельной строкой', (tester) async {
    final store = FakeNotificationSettingsStore()
      ..saved = const NotificationSettings(
        enabled: true,
        incomingCalls: false,
        sms: false,
        messengers: false,
        otherApps: true,
        vibration: true,
        enabledOtherPackages: <String>{'ru.hidden.app'},
      );
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp, _maxApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge, store: store);
    await connect(tester, controller);
    await openOtherApps(tester);

    expect(find.text('ru.hidden.app'), findsOneWidget);
    expect(
      find.text('Пакет не найден среди запускаемых приложений'),
      findsOneWidget,
    );
    expect(find.text('Выбрано: 1 из 3.'), findsOneWidget);

    await tapVisible(tester, otherSwitch('ru.hidden.app'));
    expect(controller.notificationSettings.enabledOtherPackages, isEmpty);
    expect(find.text('ru.hidden.app'), findsNothing);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('без подключения элементы выбора недоступны', (tester) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp];
    addTearDown(bridge.close);
    await pumpPage(tester, bridge: bridge);

    await openOtherApps(tester);

    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Все'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Ничего'))
          .onPressed,
      isNull,
    );
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(
      tester.widget<SwitchListTile>(otherSwitch('Банк')).onChanged,
      isNull,
    );
  });

  testWidgets('при выключенных уведомлениях элементы выбора недоступны', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()
      ..accessGranted = true
      ..notificationApps = const [_bankApp];
    addTearDown(bridge.close);
    final controller = await pumpPage(tester, bridge: bridge);
    await connect(tester, controller);

    await tapVisible(
      tester,
      find.widgetWithText(SwitchListTile, 'Уведомления на часах'),
    );
    expect(controller.notificationSettings.enabled, isFalse);

    await openOtherApps(tester);

    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Все'))
          .onPressed,
      isNull,
    );
    expect(
      tester.widget<SwitchListTile>(otherSwitch('Банк')).onChanged,
      isNull,
    );

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('карточка «Диагностика»: пять кнопок и пояснение про 0x4D', (
    tester,
  ) async {
    await pumpPage(tester);

    Finder diagnosticButton(String label) =>
        find.widgetWithText(OutlinedButton, label);

    expect(find.text('Диагностика'), findsOneWidget);
    expect(diagnosticButton('WeChat'), findsOneWidget);
    expect(diagnosticButton('Telegram'), findsOneWidget);
    expect(diagnosticButton('Прочие (MAX)'), findsOneWidget);
    expect(diagnosticButton('SMS'), findsOneWidget);
    expect(diagnosticButton('Звонок'), findsOneWidget);
    expect(find.textContaining('0x4D'), findsOneWidget);
    expect(find.textContaining('в обход NotificationListener'), findsOneWidget);
  });

  testWidgets('без подключения диагностические кнопки недоступны', (
    tester,
  ) async {
    await pumpPage(tester);

    final buttons = tester
        .widgetList<OutlinedButton>(find.byType(OutlinedButton))
        .toList();
    expect(buttons, hasLength(5));
    expect(buttons.every((button) => button.onPressed == null), isTrue);
    expect(find.text('Доступно при подключённых часах.'), findsOneWidget);
  });

  testWidgets('диагностические кнопки отправляют appIds 3, 13, 16, 1 и 0', (
    tester,
  ) async {
    final bridge = FakeNotificationBridge()..accessGranted = true;
    addTearDown(bridge.close);
    final transport = FakeTransport();
    final controller = await pumpPage(
      tester,
      bridge: bridge,
      transport: transport,
    );

    await connect(tester, controller);

    final buttons = <String, int>{
      'WeChat': PushAppId.weChat,
      'Telegram': PushAppId.telegram,
      'Прочие (MAX)': PushAppId.other,
      'SMS': PushAppId.sms,
      'Звонок': PushAppId.incomingCall,
    };
    for (final label in buttons.keys) {
      final button = find.widgetWithText(OutlinedButton, label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    expect(transport.sentNotifications.map((n) => n.appId), [
      PushAppId.weChat,
      PushAppId.telegram,
      PushAppId.other,
      PushAppId.sms,
      PushAppId.incomingCall,
    ]);
    expect(
      transport.sentNotifications.every(
        (n) => n.title == 'Sports+' && n.body == 'Test',
      ),
      isTrue,
    );

    await controller.disconnect();
    await tester.pump();
  });
}
