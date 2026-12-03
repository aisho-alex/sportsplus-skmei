import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/app_controller.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/transport/ble_event.dart';

import '../helpers/test_fakes.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.delay, this.callback);

  final Duration delay;
  final void Function() callback;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;

  void fire({bool ignoreCancel = false}) {
    if (!_active && !ignoreCancel) return;
    _active = false;
    _tick++;
    callback();
  }
}

class _FakeTimerFactory {
  final timers = <_FakeTimer>[];

  Timer call(Duration delay, void Function() callback) {
    final timer = _FakeTimer(delay, callback);
    timers.add(timer);
    return timer;
  }
}

void main() {
  late FakeTransport transport;
  late _FakeTimerFactory timers;
  late AppController controller;
  late bool controllerDisposed;

  setUp(() async {
    controllerDisposed = false;
    transport = FakeTransport();
    timers = _FakeTimerFactory();
    controller = AppController(
      transport: transport,
      statusRefreshTimerFactory: timers.call,
    )..initialize();
    await controller.connect(FakeTransport.device);
    await pumpEventQueue();
  });

  tearDown(() {
    if (!controllerDisposed) controller.dispose();
  });

  test(
    'через 5 минут запрашивается статус и планируется следующий тик',
    () async {
      expect(timers.timers.single.delay, const Duration(minutes: 5));
      expect(transport.sentCommands, isEmpty);

      timers.timers.single.fire();
      await pumpEventQueue();

      expect(transport.sentCommands.single, isA<RequestWatchStatusCommand>());
      expect(timers.timers, hasLength(2));
      expect(timers.timers.last.delay, const Duration(minutes: 5));
      expect(timers.timers.last.isActive, isTrue);
    },
  );

  test('тик не дублирует уже выполняющийся ручной запрос', () async {
    final gate = Completer<void>();
    transport.sendGate = gate;
    final manualRequest = controller.requestWatchStatus();
    await pumpEventQueue();
    expect(transport.sentCommands, hasLength(1));

    timers.timers.single.fire();
    await pumpEventQueue();

    expect(transport.sentCommands, hasLength(1));
    expect(timers.timers, hasLength(2));

    transport.sendGate = null;
    gate.complete();
    await manualRequest;
  });

  test('разрыв отменяет запланированное обновление', () async {
    final pending = timers.timers.single;

    transport.emit(const WatchDisconnected(reason: 'Связь потеряна'));
    await pumpEventQueue();
    pending.fire(ignoreCancel: true);
    await pumpEventQueue();

    expect(pending.isActive, isFalse);
    expect(transport.sentCommands, isEmpty);
  });

  test('dispose отменяет запланированное обновление', () async {
    final pending = timers.timers.single;

    controller.dispose();
    controllerDisposed = true;
    pending.fire(ignoreCancel: true);
    await pumpEventQueue();

    expect(pending.isActive, isFalse);
    expect(transport.sentCommands, isEmpty);
  });
}
