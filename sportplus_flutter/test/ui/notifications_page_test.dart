import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/protocol/push_messages.dart';
import 'package:sportplus/ui/pages/notifications_page.dart';

import '../helpers/test_fakes.dart';

void main() {
  Future<AppController> pumpPage(
    WidgetTester tester, {
    FakeNotificationBridge? bridge,
    FakeTransport? transport,
  }) async {
    final controller = AppController(
      transport: transport ?? FakeTransport(),
      notificationBridge: bridge,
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

  testWidgets('без моста карточка честно сообщает об отсутствии источника', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.textContaining('только на Android'), findsOneWidget);
    expect(find.text('Открыть настройки доступа'), findsNothing);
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

    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();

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

    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Прочие приложения');
    expect(tile, findsOneWidget);
    expect(controller.notificationSettings.otherApps, isFalse);

    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(controller.notificationSettings.otherApps, isTrue);
    // Мессенджеры при этом остаются выключенными — категории разделены.
    expect(controller.notificationSettings.messengers, isFalse);

    await controller.disconnect();
    await tester.pump();
  });

  testWidgets('без Android-моста тумблеры звонков/SMS недоступны даже '
      'при подключении', (tester) async {
    final controller = await pumpPage(tester);

    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();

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
    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();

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

    await controller.connect(FakeTransport.device);
    await tester.pumpAndSettle();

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
