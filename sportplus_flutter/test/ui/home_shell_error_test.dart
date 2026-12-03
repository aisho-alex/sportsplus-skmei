import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/app.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

void main() {
  testWidgets('разрыв не создаёт SnackBar, ошибки не образуют очередь', (
    tester,
  ) async {
    final transport = FakeTransport();
    final controller = AppController(transport: transport);
    await controller.initialize();
    await controller.connect(FakeTransport.device);
    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pump();

    transport.emit(
      const WatchDisconnected(
        reason: 'Соединение с часами разорвано',
        reconnectScheduled: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Переподключение…'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await controller.requestWatchStatus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Сначала подключите часы'), findsOneWidget);

    controller.clearError();
    transport.connectError = StateError('новая ошибка подключения');
    await controller.connect(FakeTransport.device);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('новая ошибка подключения'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets('кнопка фоновой работы открывает запрос и обновляет статус', (
    tester,
  ) async {
    final bridge = FakeWatchConnectionBridge();
    final controller = AppController(
      transport: FakeTransport(),
      watchConnectionBridge: bridge,
    );
    await controller.initialize();
    await tester.pumpWidget(SportPlusApp(controller: controller));
    await tester.pump();

    expect(find.text('Разрешить работу в фоне'), findsOneWidget);

    await tester.tap(find.text('Разрешить работу в фоне'));
    await tester.pump();

    expect(bridge.requestIgnoreCalls, 1);
    expect(controller.batteryOptimizationRequired, isFalse);
    expect(find.text('Разрешить работу в фоне'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
