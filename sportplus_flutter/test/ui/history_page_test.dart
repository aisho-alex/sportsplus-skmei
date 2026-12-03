import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/formatting.dart';
import 'package:sportplus/core/models/activity_day.dart';
import 'package:sportplus/core/transport/ble_event.dart';
import 'package:sportplus/ui/pages/history_page.dart';
import 'package:sportplus/ui/widgets/activity_bar_chart.dart';

import '../helpers/test_fakes.dart';

void main() {
  Future<(AppController, FakeTransport)> pumpPage(
    WidgetTester tester, {
    bool connected = false,
  }) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transport = FakeTransport();
    final controller = AppController(
      transport: transport,
      clock: () => DateTime(2026, 12, 3, 10, 30),
    );
    await controller.initialize();
    if (connected) {
      await controller.connect(FakeTransport.device);
      await tester.pump();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => HistoryPage(controller: controller),
          ),
        ),
      ),
    );
    addTearDown(controller.dispose);
    return (controller, transport);
  }

  testWidgets('пустое состояние объясняет, как загрузить историю', (
    tester,
  ) async {
    final (controller, _) = await pumpPage(tester);

    expect(find.text('История пока не загружена'), findsOneWidget);
    expect(find.text('Подключите часы и нажмите «Обновить».'), findsOneWidget);
    final refresh = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Обновить'),
    );
    expect(refresh.onPressed, isNull);
    expect(controller.activityHistory, isEmpty);
  });

  testWidgets('графики, период, выбор дня и обновление работают вместе', (
    tester,
  ) async {
    final (controller, transport) = await pumpPage(tester, connected: true);
    final days = <ActivityDay>[
      for (var index = 0; index < 15; index++)
        ActivityDay(
          date: DateTime(2026, 11, 19).add(Duration(days: index)),
          steps: (index + 1) * 1000,
          calories: (index + 1) * 40,
        ),
    ];
    transport.emit(ActivityHistoryReceived(days));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('Шаги-chart')), findsOneWidget);
    expect(find.byKey(const Key('Калории-chart')), findsOneWidget);
    expect(find.text('${formatInteger(15000)} шагов'), findsOneWidget);
    expect(find.text('${formatInteger(600)} ккал'), findsOneWidget);
    expect(find.text('03.12.2026'), findsOneWidget);
    expect(find.text('19.11.2026'), findsNothing);

    await tester.tap(find.text('15 дней'));
    await tester.pump();
    expect(find.text('19.11.2026'), findsOneWidget);

    final stepsPaint = find.descendant(
      of: find.byKey(const Key('Шаги-chart')),
      matching: find.byType(CustomPaint),
    );
    await tester.tapAt(tester.getTopLeft(stepsPaint) + const Offset(60, 100));
    await tester.pump();
    expect(find.text('${formatInteger(1000)} шагов'), findsOneWidget);

    await tester.tap(find.text('Обновить'));
    await tester.pump();
    expect(transport.sentCommands.last, isA<RequestActivityHistoryCommand>());
    expect(find.text('История активности обновлена'), findsOneWidget);
    expect(find.byType(ActivityBarChart), findsNWidgets(2));

    await controller.disconnect();
    await tester.pump();
  });
}
