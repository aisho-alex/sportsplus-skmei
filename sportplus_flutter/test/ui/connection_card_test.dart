import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/app.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/models/ble_log_entry.dart';
import 'package:sportplus/core/models/watch_device.dart';

import '../helpers/test_fakes.dart';

void main() {
  testWidgets(
    'последние часы подключаются автоматически, журнал восстанавливается',
    (tester) async {
      final store = FakeAppStateStore()
        ..saved = AppStateSnapshot(
          lastDevice: const WatchDevice(id: 'watch-1', name: 'XWatch'),
          log: <BleLogEntry>[
            BleLogEntry(
              timestamp: DateTime.utc(2026, 12, 3, 8),
              direction: LogDirection.system,
              message: 'Запись из прошлого запуска',
            ),
          ],
        );
      final transport = FakeTransport();
      final controller = AppController(
        transport: transport,
        appStateStore: store,
        clock: () => DateTime(2026, 12, 3, 10, 30),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(SportPlusApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('Подключено'), findsOneWidget);
      expect(find.text('Подключить снова'), findsNothing);
      expect(find.text('Запись из прошлого запуска'), findsOneWidget);
      expect(transport.connectCalls, 1);
      expect(controller.connectedDevice, store.saved!.lastDevice);

      await controller.disconnect();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
