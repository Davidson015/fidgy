import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../common/presentation/presentation.dart';
import '../ui/dialogs/game_over_dialog.dart';
import '../ui/dialogs/level_completed_dialog.dart';
import 'game_clock.dart';
import 'game_config.dart';
import 'general_manager.dart';

enum GameStatus { ready, running, paused, finished }

enum GameEndReason { completed, timeUp, outOfLives, abandoned }

/// One immutable terminal result, also emitted when a session is abandoned.
class GameOutcome {
  final GameEndReason reason;
  final bool passed;
  final int rawScore;
  final int displayScore;
  final int remainingLives;
  final Duration activeElapsed;

  const GameOutcome({
    required this.reason,
    required this.passed,
    required this.rawScore,
    required this.displayScore,
    required this.remainingLives,
    required this.activeElapsed,
  });
}

/// Accepted touches only. UI can pair this with rendered target/touch geometry.
/// Finger names describe regions, not independently verified finger identity.
class GameTouchEvent {
  final Finger? finger;
  final Finger expectedFinger;
  final bool correct;
  final Duration activeElapsed;
  final Duration targetElapsed;
  final bool targetInterrupted;
  final int scoreAfter;
  final int livesAfter;

  const GameTouchEvent({
    required this.finger,
    required this.expectedFinger,
    required this.correct,
    required this.activeElapsed,
    required this.targetElapsed,
    required this.targetInterrupted,
    required this.scoreAfter,
    required this.livesAfter,
  });
}

class GameController extends AppViewModel {
  final GameConfig config;
  final GameClock clock;
  final Random _random;
  final ValueChanged<GameOutcome>? onOutcome;
  final ValueChanged<GameTouchEvent>? onTouch;
  final VoidCallback? onExit;

  GameController(
    this.config, {
    GameClock? clock,
    this.onOutcome,
    this.onTouch,
    this.onExit,
  })  : clock = clock ??
            GameClock(
              config.difficulty.gameTime,
              config.difficulty.gameWarningTime,
            ),
        _random = Random(config.randomnessSeed),
        _remainingLives = config.maxFailureAllowed;

  GameStatus _status = GameStatus.ready;
  GameOutcome? _outcome;
  int _currentTurn = 0;
  Finger? _currentFinger;
  int _remainingLives;
  Duration _targetStartedAt = Duration.zero;
  bool _targetInterrupted = false;
  bool _disposed = false;
  bool _didExit = false;
  bool _handlingTouch = false;

  GameStatus get status => _status;
  GameOutcome? get outcome => _outcome;

  // Live Meter data
  int get remainingLives => _remainingLives;
  int get numberOfLives => config.maxFailureAllowed;

  // Progress Meter data
  int get currentRawScore => _currentTurn;
  int get displayScore => currentRawScore * 2;
  int get maxScore => config.maximumScore;
  int get firstStarScore => config.passMark;
  int get secondStarScore => firstStarScore + (maxScore - firstStarScore) ~/ 2;
  Finger? get fingerToTap => _currentFinger;

  void startPlaying() {
    if (_status != GameStatus.ready || _disposed) return;
    _status = GameStatus.running;
    _currentFinger = Finger.values[_random.nextInt(Finger.values.length)];
    clock.addListener(_timerListener);
    clock.start();
    _timerListener();
    setState();
  }

  void _timerListener() {
    if (_status == GameStatus.running && clock.remainingTime == Duration.zero) {
      _end(GameEndReason.timeUp);
    }
  }

  void touchFinger(Finger finger) => _acceptTouch(finger);

  void touchOpenSpace() => _acceptTouch(null);

  void _acceptTouch(Finger? finger) {
    if (_status != GameStatus.running || _disposed || _handlingTouch) return;
    _handlingTouch = true;
    try {
      _processTouch(finger);
    } finally {
      _handlingTouch = false;
    }
  }

  void _processTouch(Finger? finger) {
    clock.refresh();
    if (_status != GameStatus.running) return;

    final expectedFinger = _currentFinger!;
    final activeElapsed = clock.elapsed;
    if (activeElapsed >= clock.gameDuration) {
      _end(GameEndReason.timeUp);
      return;
    }
    final correct = finger == expectedFinger;
    if (correct) {
      _currentTurn++;
    } else {
      _remainingLives--;
    }

    final event = GameTouchEvent(
      finger: finger,
      expectedFinger: expectedFinger,
      correct: correct,
      activeElapsed: activeElapsed,
      targetElapsed: activeElapsed - _targetStartedAt,
      targetInterrupted: _targetInterrupted,
      scoreAfter: _currentTurn,
      livesAfter: _remainingLives,
    );
    // The final touch is recorded before the immutable terminal result.
    onTouch?.call(event);
    if (_status != GameStatus.running || _disposed) return;

    if (_currentTurn >= config.maximumScore) {
      _end(GameEndReason.completed);
    } else if (_remainingLives <= 0) {
      _end(GameEndReason.outOfLives);
    } else {
      if (correct) {
        _currentFinger = Finger.values[_random.nextInt(Finger.values.length)];
        _targetStartedAt = activeElapsed;
        _targetInterrupted = false;
      }
      setState();
    }
  }

  /// Lifecycle pause: retain the target and exclude background time.
  void pausePlaying() {
    if (_status != GameStatus.running || _disposed) return;
    clock.pause();
    if (_status == GameStatus.finished) return;
    _status = GameStatus.paused;
    _targetInterrupted = true;
    setState();
  }

  void resumePlaying() {
    if (_status != GameStatus.paused || _disposed) return;
    _status = GameStatus.running;
    clock.resume();
    setState();
  }

  void _end(GameEndReason reason) {
    if (_outcome != null || _disposed) return;
    _status = GameStatus.finished;
    clock.removeListener(_timerListener);
    clock.stop();
    final result = GameOutcome(
      reason: reason,
      passed: reason != GameEndReason.abandoned &&
          currentRawScore >= config.passMark,
      rawScore: currentRawScore,
      displayScore: displayScore,
      remainingLives: remainingLives,
      activeElapsed: clock.elapsed,
    );
    _outcome = result;
    setState();
    final callback = onOutcome;
    if (callback != null) {
      callback(result);
    } else {
      _presentOutcome(result);
    }
  }

  // Legacy presentation remains the default; an outcome callback allows UI
  // integration and core tests without a global navigator or score store.
  void _presentOutcome(GameOutcome result) {
    if (result.reason == GameEndReason.abandoned) return;
    if (result.passed) {
      GeneralManager.i.gameWonForConfig(config, result.displayScore);
      if (result.reason == GameEndReason.timeUp) {
        LevelCompletedDialog.timeUp(levelVm: this).open();
      } else {
        LevelCompletedDialog(levelVm: this).open();
      }
    } else if (result.reason == GameEndReason.timeUp) {
      GameOverDialog.timeUp().open();
    } else {
      GameOverDialog.outOfLives().open();
    }
  }

  int get numberOfStars => config.computeScoreStars(displayScore);

  /// Stop and emit abandonment without navigation (back/pop/dispose paths).
  void leave() {
    if (_disposed) return;
    _end(GameEndReason.abandoned);
  }

  void finish() {
    if (_didExit || _disposed) return;
    _didExit = true;
    leave();
    (onExit ?? GeneralManager.i.goHome)();
  }

  @override
  void dispose() {
    if (_disposed) return;
    leave();
    clock.removeListener(_timerListener);
    clock.dispose();
    _disposed = true;
    super.dispose();
  }
}
