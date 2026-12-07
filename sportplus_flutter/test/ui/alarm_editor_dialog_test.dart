import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/models/watch_alarm.dart';
import 'package:sportplus/ui/widgets/alarm_editor_dialog.dart';

void main() {
  testWidgets('однократный режим сохраняет дату и день недели', (tester) async {
    final triggerAt = DateTime(2030, 1, 7, 6, 45);
    WatchAlarm? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                result = await showDialog<WatchAlarm>(
                  context: context,
                  builder: (_) => AlarmEditorDialog(
                    alarm: WatchAlarm(
                      id: 'watch-1',
                      hour: 6,
                      minute: 45,
                      enabled: true,
                      weekdays: {triggerAt.weekday},
                      oneTimeAt: triggerAt,
                    ),
                  ),
                );
              },
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();

    expect(find.text('Дата: 07.01.2030'), findsOneWidget);
    expect(find.text('Дни недели'), findsNothing);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.oneTimeAt, triggerAt);
    expect(result!.weekdays, {1});
    expect(result!.isOneTime, isTrue);
  });

  testWidgets('для нового будильника можно выбрать режим «Один раз»', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlarmEditorDialog(),
              ),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Один раз'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Дата:'), findsOneWidget);
    expect(find.textContaining('Телефон отключит'), findsOneWidget);
    expect(find.text('Дни недели'), findsNothing);
  });
}
