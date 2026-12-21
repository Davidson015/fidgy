import 'dart:async';

import 'package:fidgy/application/domain/game_clock.dart';
import 'package:fidgy/application/domain/game_config.dart';
import 'package:fidgy/application/domain/game_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pre-start touches are ignored and start does not award a score', () {
    final harness = _GameHarness();
    addTearDown(harness.game.dispose);
    harness.game.touchOpenSpace();
    harness.game.touchFinger(Finger.thumb);
    expect(harness.game.remainingLives, 5);
    expect(harness.touches, isEmpty);

    harness.game.startPlaying();
    final target = harness.game.fingerToTap;
    harness.game.startPlaying();
    expect(harness.game.currentRawScore, 0);
    expect(harness.game.fingerToTap, target);
    expect(harness.game.clock.value, '01:40');
    expect(harness.outcomes, isEmpty);
    expect(harness.timers, hasLength(1));
  });

  test('exact maximum number of hits completes once and ignores later touches',
      () {
    final harness = _GameHarness();
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    harness.correctHits(harness.game.maxScore - 1);
    expect(harness.outcomes, isEmpty);
    harness.correctHits(1);

    expect(harness.outcomes, hasLength(1));
    expect(harness.outcomes.single.reason, GameEndReason.completed);
    expect(harness.outcomes.single.passed, isTrue);
    expect(harness.outcomes.single.rawScore, 25);
    expect(harness.outcomes.single.displayScore, 50);
    expect(harness.game.numberOfStars, 3);
    expect(harness.game.status, GameStatus.finished);
    expect(harness.timers.single.isActive, isFalse);
    expect(harness.callbackOrder.last, 'outcome');
    expect(harness.callbackOrder[harness.callbackOrder.length - 2], 'touch');

    harness.game.touchFinger(harness.game.fingerToTap!);
    harness.game.touchOpenSpace();
    harness.advance(const Duration(minutes: 10));
    harness.game.clock.refresh();
    harness.game.leave();
    expect(harness.outcomes, hasLength(1));
    expect(harness.touches, hasLength(25));
    expect(harness.game.currentRawScore, 25);
    expect(harness.game.remainingLives, 5);
  });

  test('an expired deadline blocks a touch even before the next timer tick',
      () {
    final harness = _GameHarness(duration: const Duration(seconds: 10));
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    harness.advance(const Duration(seconds: 10));
    harness.game.touchFinger(harness.game.fingerToTap!);

    expect(harness.outcomes.single.reason, GameEndReason.timeUp);
    expect(harness.outcomes.single.passed, isFalse);
    expect(harness.outcomes.single.rawScore, 0);
    expect(harness.outcomes.single.activeElapsed, const Duration(seconds: 10));
    expect(harness.touches, isEmpty);
  });

  test('delayed time expiry preserves the existing pass-mark behavior', () {
    final harness = _GameHarness(duration: const Duration(seconds: 10));
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    harness.correctHits(harness.game.config.passMark);
    harness.advance(const Duration(seconds: 30));
    harness.timers.single.fire();

    expect(harness.outcomes.single.reason, GameEndReason.timeUp);
    expect(harness.outcomes.single.passed, isTrue);
    expect(harness.outcomes.single.displayScore, 30);
    expect(harness.outcomes.single.activeElapsed, const Duration(seconds: 10));
  });

  test('life exhaustion emits one failed outcome and lives never go negative',
      () {
    final harness = _GameHarness();
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    final target = harness.game.fingerToTap;
    final wrong = Finger.values.firstWhere((finger) => finger != target);
    harness.game.touchFinger(wrong);
    expect(harness.game.fingerToTap, target);
    expect(harness.touches.single.correct, isFalse);
    expect(harness.touches.single.expectedFinger, target);
    for (var i = 0; i < 10; i++) {
      harness.game.touchOpenSpace();
    }

    expect(harness.game.remainingLives, 0);
    expect(harness.outcomes, hasLength(1));
    expect(harness.outcomes.single.reason, GameEndReason.outOfLives);
    expect(harness.outcomes.single.passed, isFalse);
    expect(harness.touches, hasLength(5));
  });

  test('life exhaustion after pass mark keeps the original passing score', () {
    final harness = _GameHarness();
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    harness.correctHits(harness.game.config.passMark);
    for (var i = 0; i < 5; i++) {
      harness.game.touchOpenSpace();
    }
    expect(harness.outcomes.single.reason, GameEndReason.outOfLives);
    expect(harness.outcomes.single.passed, isTrue);
    expect(harness.outcomes.single.displayScore, 30);
  });

  test('pause freezes target and time and marks its response as interrupted',
      () {
    final harness = _GameHarness();
    addTearDown(harness.game.dispose);
    harness.game.startPlaying();
    final target = harness.game.fingerToTap!;
    harness.advance(const Duration(seconds: 2));
    harness.game.pausePlaying();
    harness.advance(const Duration(minutes: 5));
    harness.game.touchFinger(target);
    harness.game.touchOpenSpace();
    expect(harness.game.status, GameStatus.paused);
    expect(harness.game.fingerToTap, target);
    expect(harness.touches, isEmpty);
    expect(harness.game.clock.elapsed, const Duration(seconds: 2));

    harness.game.resumePlaying();
    harness.advance(const Duration(seconds: 1));
    harness.game.touchFinger(target);
    expect(harness.touches.single.activeElapsed, const Duration(seconds: 3));
    expect(harness.touches.single.targetElapsed, const Duration(seconds: 3));
    expect(harness.touches.single.targetInterrupted, isTrue);
    harness.advance(const Duration(seconds: 1));
    harness.game.touchOpenSpace();
    expect(harness.touches.last.targetInterrupted, isFalse);
    expect(harness.touches.last.targetElapsed, const Duration(seconds: 1));
  });

  test('finish and dispose abandon once, stop the clock and exit once', () {
    final harness = _GameHarness();
    harness.game.startPlaying();
    harness.advance(const Duration(seconds: 3));
    harness.correctHits(1);
    harness.game.finish();
    harness.game.finish();
    harness.game.dispose();
    harness.game.dispose();
    harness.advance(const Duration(minutes: 5));
    harness.timers.single.fire();

    expect(harness.outcomes, hasLength(1));
    expect(harness.outcomes.single.reason, GameEndReason.abandoned);
    expect(harness.outcomes.single.passed, isFalse);
    expect(harness.outcomes.single.rawScore, 1);
    expect(harness.outcomes.single.activeElapsed, const Duration(seconds: 3));
    expect(harness.exits, 1);
    expect(harness.timers.single.isActive, isFalse);
  });

  test('route disposal itself records abandonment and cancels the timer', () {
    final harness = _GameHarness();
    harness.game.startPlaying();
    harness.game.dispose();
    harness.game.startPlaying();
    harness.game.touchOpenSpace();
    expect(harness.outcomes.single.reason, GameEndReason.abandoned);
    expect(harness.timers.single.isActive, isFalse);
    expect(harness.exits, 0);
  });
}

class _GameHarness {
  Duration now = const Duration(hours: 1);
  final List<_ManualTimer> timers = [];
  final List<GameOutcome> outcomes = [];
  final List<GameTouchEvent> touches = [];
  final List<String> callbackOrder = [];
  int exits = 0;
  late final GameController game;

  _GameHarness({Duration duration = const Duration(seconds: 100)}) {
    final clock = GameClock(
      duration,
      const Duration(seconds: 10),
      monotonicNow: () => now,
      createTimer: (_, callback) {
        final timer = _ManualTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
    game = GameController(
      GameConfig(level: 1, hand: Hand.left, difficulty: Difficulty.easy),
      clock: clock,
      onOutcome: (outcome) {
        callbackOrder.add('outcome');
        outcomes.add(outcome);
      },
      onTouch: (event) {
        callbackOrder.add('touch');
        touches.add(event);
      },
      onExit: () => exits++,
    );
  }

  void advance(Duration duration) => now += duration;

  void correctHits(int count) {
    for (var i = 0; i < count; i++) {
      game.touchFinger(game.fingerToTap!);
    }
  }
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
