import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sportplus/app.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/transport/mock_ble_transport.dart';

void main() {
  AppController createController() {
    return AppController(
      transport: MockBleTransport(
        scanDelay: const Duration(milliseconds: 10),
        connectDelay: const Duration(milliseconds: 10),
        scanDuration: const Duration(seconds: 2),
        dataInterval: const Duration(seconds: 5),
        commandDelay: const Duration(milliseconds: 10),
      ),
      clock: () => DateTime(2026, 12, 2, 10, 30),
    )..initialize();
  }

  testWidgets('Обзор в отключённом состоянии и mock-режим', (tester) async {
    final controller = createController();
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Sports+'), findsOneWidget);
    expect(find.text('Часы не подключены'), findsOneWidget);
    expect(find.text('Шаги'), findsOneWidget);
    expect(find.text('Калории'), findsOneWidget);
    expect(find.text('Дистанция'), findsOneWidget);
    expect(find.text('Пульс'), findsOneWidget);
    expect(find.text('Найти часы'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(4));
    expect(find.text('Последние события'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Поиск, подключение и получение активности', (tester) async {
    final controller = createController();

    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Найти часы'));
    await tester.pumpAndSettle();

    expect(find.text('Поиск часов'), findsOneWidget);
    expect(find.text('Skmei Sports+ (демо)'), findsOneWidget);

    await tester.tap(find.text('Подключить').first);
    await tester.pumpAndSettle();

    expect(find.text('Подключено'), findsOneWidget);
    expect(find.textContaining('Skmei Sports+ (демо)'), findsWidgets);
    expect(find.text('—'), findsNothing);
    expect(find.textContaining('Соединение установлено'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('История читается через mock и показывает оба графика', (
    tester,
  ) async {
    final controller = createController();

    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Найти часы'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подключить').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'История'));
    await tester.pumpAndSettle();

    expect(controller.activityHistory, hasLength(15));
    expect(find.text('История активности'), findsOneWidget);
    expect(find.byKey(const Key('Шаги-chart')), findsOneWidget);
    expect(find.byKey(const Key('Калории-chart')), findsOneWidget);
    expect(find.text('По дням'), findsOneWidget);

    await tester.tap(find.text('Обновить'));
    await tester.pumpAndSettle();
    expect(find.text('История активности обновлена'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Широкая раскладка использует боковую навигацию', (tester) async {
    final controller = createController();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Настроить будильники'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  group('Будильники', () {
    Future<AppController> connectAndOpenAlarms(WidgetTester tester) async {
      final controller = createController();

      await tester.pumpWidget(SportPlusApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Найти часы'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подключить').first);
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(NavigationDestination, 'Будильники'),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> addAlarmViaDialog(WidgetTester tester) async {
      await tester.tap(find.text('Добавить'));
      await tester.pumpAndSettle();
      expect(find.text('Новый будильник'), findsOneWidget);
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
    }

    /// Дожидается скрытия показанного SnackBar, чтобы следующий не встал
    /// в очередь ScaffoldMessenger.
    Future<void> flushSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('добавление будильника через диалог', (tester) async {
      final controller = await connectAndOpenAlarms(tester);

      expect(find.text('Будильников пока нет'), findsOneWidget);
      await addAlarmViaDialog(tester);

      expect(controller.alarms, hasLength(1));
      expect(controller.alarms.single.enabled, isTrue);
      expect(find.text('Включён'), findsOneWidget);
      expect(find.textContaining('добавлен'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });

    testWidgets('редактирование существующего обновляет, а не дублирует', (
      tester,
    ) async {
      final controller = await connectAndOpenAlarms(tester);
      await addAlarmViaDialog(tester);
      final original = controller.alarms.single;
      await flushSnackBar(tester);

      await tester.tap(find.byTooltip('Изменить'));
      await tester.pumpAndSettle();

      expect(find.text('Редактирование будильника'), findsOneWidget);
      // Предзаполнение: новый будильник создаётся со всеми днями.
      expect(find.text('Выбранные дни: Ежедневно'), findsOneWidget);

      await tester.tap(find.text('Сб'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();

      expect(controller.alarms, hasLength(1));
      final updated = controller.alarms.single;
      expect(updated.id, original.id);
      expect(updated.hour, original.hour);
      expect(updated.minute, original.minute);
      expect(updated.weekdays, isNot(contains(6)));
      expect(find.textContaining('обновлён'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });

    testWidgets('отключение сохраняет время и дни, после него можно '
        'добавить новый', (tester) async {
      final controller = await connectAndOpenAlarms(tester);
      await addAlarmViaDialog(tester);
      final original = controller.alarms.single;
      await flushSnackBar(tester);

      await tester.tap(find.byTooltip('Отключить'));
      await tester.pumpAndSettle();

      // Протокол не удаляет слоты — будильник остаётся выключенным.
      expect(find.textContaining('отключён'), findsOneWidget);
      expect(controller.alarms, hasLength(1));
      final disabled = controller.alarms.single;
      expect(disabled.enabled, isFalse);
      expect(disabled.hour, original.hour);
      expect(disabled.minute, original.minute);
      expect(disabled.weekdays, original.weekdays);
      expect(find.text('Выключен'), findsOneWidget);

      // Add-after-delete: слот переиспользуется, добавление работает.
      await addAlarmViaDialog(tester);
      expect(controller.alarms, hasLength(2));
      expect(controller.alarms.where((alarm) => alarm.enabled), hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  });
}
