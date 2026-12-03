import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/ui/widgets/metrics_grid.dart';

void main() {
  testWidgets('нулевая ширина не роняет layout', (tester) async {
    // Воспроизведение падения на устройстве: при старте/повороте вьюпорт
    // отдал maxWidth = 0, itemWidth получался отрицательным и
    // LayoutBuilder бросал BoxConstraints(w=-6.0).
    await tester.pumpWidget(
      const MaterialApp(home: SizedBox(width: 0, child: MetricsGrid(data: null))),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('обычная ширина: четыре метрики без исключений', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(width: 360, child: MetricsGrid(data: null)),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Шаги'), findsOneWidget);
    expect(find.text('Калории'), findsOneWidget);
    expect(find.text('Дистанция'), findsOneWidget);
    expect(find.text('Пульс'), findsOneWidget);
  });
}
