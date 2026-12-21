import 'dart:async';

import 'package:fidgy/application/domain/game_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('starts with full duration and starting twice creates one timer', () {
    final harness = _ClockHarness(const Duration(minutes: 6));
    addTearDown(harness.clock.dispose);

    expect(harness.clock.remainingTime, const Duration(minutes: 6));
    expect(harness.clock.value, '06:00');
    harness.clock.start();
    harness.clock.start();
    expect(harness.clock.value, '06:00');
    expect(harness.timers, hasLength(1));
  });

  test('one delayed timer callback expires at the monotonic deadline', () {
    final harness = _ClockHarness(const Duration(seconds: 2));
    addTearDown(harness.clock.dispose);
    harness.clock.start();

    harness.advance(const Duration(seconds: 30));
    harness.timers.single.fire();

    expect(harness.clock.remainingTime, Duration.zero);
    expect(harness.clock.elapsed, const Duration(seconds: 2));
    expect(harness.clock.value, '00:00');
    expect(harness.clock.isRunning, isFalse);
    expect(harness.timers.single.isActive, isFalse);
  });

  test(
      'paused time is excluded and the target clock resumes from its remainder',
      () {
    final harness = _ClockHarness(const Duration(minutes: 1));
    addTearDown(harness.clock.dispose);
    harness.clock.start();
    harness.advance(const Duration(seconds: 8));
    harness.clock.pause();

    expect(harness.clock.isPaused, isTrue);
    expect(harness.clock.remainingTime, const Duration(seconds: 52));
    expect(harness.timers.single.isActive, isFalse);
    harness.advance(const Duration(minutes: 10));
    expect(harness.clock.elapsed, const Duration(seconds: 8));

    harness.clock.resume();
    harness.clock.resume();
    harness.advance(const Duration(seconds: 12));
    harness.clock.refresh();
    expect(harness.clock.elapsed, const Duration(seconds: 20));
    expect(harness.clock.remainingTime, const Duration(seconds: 40));
    expect(harness.timers, hasLength(2));
  });

  test('fractional remaining time displays one second until the deadline', () {
    final harness = _ClockHarness(const Duration(seconds: 2));
    addTearDown(harness.clock.dispose);
    harness.clock.start();
    harness.advance(const Duration(milliseconds: 1500));
    harness.clock.refresh();

    expect(harness.clock.value, '00:01');
    expect(harness.clock.remainingTime, const Duration(milliseconds: 500));
    harness.advance(const Duration(milliseconds: 500));
    harness.clock.refresh();
    expect(harness.clock.value, '00:00');
  });

  test('stop and dispose cancel timers and freeze elapsed time', () {
    final harness = _ClockHarness(const Duration(minutes: 1));
    harness.clock.start();
    harness.advance(const Duration(seconds: 3));
    harness.clock.stop();
    harness.advance(const Duration(minutes: 1));
    harness.timers.single.fire();
    harness.clock.resume();
    harness.clock.start();

    expect(harness.clock.elapsed, const Duration(seconds: 3));
    expect(harness.clock.remainingTime, const Duration(seconds: 57));
    expect(harness.timers, hasLength(1));
    expect(harness.timers.single.isActive, isFalse);
    harness.clock.dispose();
    harness.clock.dispose();
  });
}

class _ClockHarness {
  Duration now = const Duration(hours: 1);
  final List<_ManualTimer> timers = [];
  late final GameClock clock;

  _ClockHarness(Duration duration) {
    clock = GameClock(
      duration,
      const Duration(seconds: 10),
      monotonicNow: () => now,
      createTimer: (_, callback) {
        final timer = _ManualTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
  }

  void advance(Duration duration) => now += duration;
}

class _ManualTimer implements Timer {
  final void Function(Timer) callback;
  bool _active = true;
  int _tick = 0;

  _ManualTimer(this.callback);

  void fire() {
    if (!_active) return;
    _tick++;
    callback(this);
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;
}
