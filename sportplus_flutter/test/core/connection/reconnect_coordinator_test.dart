import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sportplus/core/connection/reconnect_coordinator.dart';
import 'package:sportplus/core/models/watch_device.dart';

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

  _FakeTimer get last => timers.last;

  Timer call(Duration delay, void Function() callback) {
    final timer = _FakeTimer(delay, callback);
    timers.add(timer);
    return timer;
  }
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  const device = WatchDevice(id: 'watch-1', name: 'SKMEI 1301');
  const otherDevice = WatchDevice(id: 'watch-2', name: 'SKMEI 1301 #2');

  group('ReconnectBackoff', () {
    test('1, 2, 4, 8, 16, 30, 30 секунд', () {
      final backoff = ReconnectBackoff();

      expect(
        [for (var i = 0; i < 7; i++) backoff.nextDelay()],
        const [
          Duration(seconds: 1),
          Duration(seconds: 2),
          Duration(seconds: 4),
          Duration(seconds: 8),
          Duration(seconds: 16),
          Duration(seconds: 30),
          Duration(seconds: 30),
        ],
      );
    });

    test('reset возвращает первую задержку', () {
      final backoff = ReconnectBackoff()
        ..nextDelay()
        ..nextDelay();

      backoff.reset();

      expect(backoff.nextDelay(), const Duration(seconds: 1));
    });
  });

  group('ReconnectCoordinator', () {
    late _FakeTimerFactory timers;
    late ReconnectCoordinator coordinator;
    late List<String> logs;

    setUp(() {
      timers = _FakeTimerFactory();
      logs = <String>[];
      coordinator = ReconnectCoordinator(
        timerFactory: timers.call,
        log: logs.add,
      );
    });

    tearDown(() => coordinator.cancel());

    test('первая попытка через 1 с, затем backoff до потолка 30 с', () async {
      final attempts = <String>[];
      coordinator.start(device, (device, generation) async {
        attempts.add(device.id);
        return false;
      });

      final delays = <Duration>[];
      for (var i = 0; i < 6; i++) {
        delays.add(timers.last.delay);
        timers.last.fire();
        await _flush();
      }

      expect(delays, const [
        Duration(seconds: 1),
        Duration(seconds: 2),
        Duration(seconds: 4),
        Duration(seconds: 8),
        Duration(seconds: 16),
        Duration(seconds: 30),
      ]);
      expect(attempts, List.filled(6, device.id));
      expect(coordinator.attemptNumber, 6);
      expect(coordinator.isEnabled, isTrue);
      expect(timers.last.delay, const Duration(seconds: 30));
    });

    test('cancel отменяет таймер и игнорирует устаревший callback', () async {
      var attempts = 0;
      coordinator.start(device, (device, generation) async {
        attempts++;
        return false;
      });
      final stale = timers.last;

      coordinator.cancel();
      expect(stale.isActive, isFalse);

      stale.fire(ignoreCancel: true);
      await _flush();

      expect(attempts, 0);
      expect(coordinator.isEnabled, isFalse);
      expect(coordinator.isScheduled, isFalse);
      expect(timers.timers.where((timer) => timer.isActive), isEmpty);
    });

    test('повторный start не запускает старый таймер', () async {
      final startedDevices = <String>[];
      coordinator.start(device, (device, generation) async {
        startedDevices.add(device.id);
        return false;
      });
      final stale = timers.last;

      coordinator.start(otherDevice, (device, generation) async {
        startedDevices.add(device.id);
        return false;
      });

      stale.fire(ignoreCancel: true);
      await _flush();
      expect(startedDevices, isEmpty);

      timers.last.fire();
      await _flush();
      expect(startedDevices, [otherDevice.id]);
    });

    test('одновременно выполняется только одна попытка', () async {
      final completer = Completer<bool>();
      var attempts = 0;
      coordinator.start(device, (device, generation) {
        attempts++;
        return completer.future;
      });
      final timer = timers.last;

      timer.fire(ignoreCancel: true);
      timer.fire(ignoreCancel: true);
      await _flush();

      expect(attempts, 1);
      expect(coordinator.isInFlight, isTrue);

      completer.complete(false);
      await _flush();

      expect(timers.last.delay, const Duration(seconds: 2));
    });

    test('успешная попытка останавливает цикл и не планирует новую', () async {
      coordinator.start(device, (device, generation) async => true);

      timers.last.fire();
      await _flush();

      expect(coordinator.isEnabled, isFalse);
      expect(coordinator.isScheduled, isFalse);
      expect(coordinator.isInFlight, isFalse);
      expect(timers.timers.where((timer) => timer.isActive), isEmpty);
    });

    test('исключение попытки не ломает цикл — планируется следующая', () async {
      var attempts = 0;
      coordinator.start(device, (device, generation) async {
        attempts++;
        throw StateError('BLE error');
      });

      timers.last.fire();
      await _flush();

      expect(attempts, 1);
      expect(timers.last.delay, const Duration(seconds: 2));
      expect(logs.any((line) => line.contains('не удалось')), isTrue);
    });

    test('cancel во время попытки не запускает следующую', () async {
      final completer = Completer<bool>();
      var attempts = 0;
      coordinator.start(device, (device, generation) {
        attempts++;
        return completer.future;
      });
      timers.last.fire();
      await _flush();
      expect(coordinator.isInFlight, isTrue);

      coordinator.cancel();
      completer.complete(false);
      await _flush();

      expect(attempts, 1);
      expect(coordinator.isEnabled, isFalse);
      expect(timers.timers.where((timer) => timer.isActive), isEmpty);
    });

    test('start после cancel начинает новое поколение', () async {
      final generations = <int>[];
      coordinator.start(device, (device, generation) async {
        generations.add(generation);
        return true;
      });
      final first = coordinator.generation;

      coordinator.cancel();
      coordinator.start(device, (device, generation) async {
        generations.add(generation);
        return true;
      });
      final second = coordinator.generation;

      expect(second, greaterThan(first));

      timers.last.fire();
      await _flush();

      expect(generations, [second]);
    });
  });
}
