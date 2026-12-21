import 'dart:async';

import 'package:flutter/foundation.dart';

/// Tracks active game time with a monotonic deadline, rather than timer ticks.
/// Pausing freezes active time; a delayed tick still expires at the deadline.
class GameClock extends ValueNotifier<String> {
  final Duration gameDuration;
  final Duration warningPoint;
  final Duration Function() _monotonicNow;
  final Timer Function(Duration, void Function(Timer)) _createTimer;
  Duration remainingTime;
  Duration _accumulatedElapsed = Duration.zero;
  Duration? _runningSince;
  Timer? _timer;
  bool _started = false;
  bool _stopped = false;
  bool _disposed = false;

  GameClock(
    this.gameDuration,
    this.warningPoint, {
    Duration Function()? monotonicNow,
    Timer Function(Duration, void Function(Timer))? createTimer,
  })  : assert(!gameDuration.isNegative),
        remainingTime = gameDuration,
        _monotonicNow = monotonicNow ?? _newMonotonicSource(),
        _createTimer = createTimer ?? Timer.periodic,
        super(_formatTime(gameDuration));

  bool get passedWarningPoint => remainingTime <= warningPoint;
  bool get isRunning => _runningSince != null && !_stopped && !_disposed;
  bool get isPaused => _started && !isRunning && !_stopped && !_disposed;

  /// Time actually spent playing, excluding pauses and capped at the deadline.
  Duration get elapsed {
    final runningSince = _runningSince;
    final elapsed = _accumulatedElapsed +
        (runningSince == null ? Duration.zero : _monotonicNow() - runningSince);
    return elapsed > gameDuration ? gameDuration : elapsed;
  }

  void start() {
    if (_started || _stopped || _disposed) return;
    _started = true;
    _runningSince = _monotonicNow();
    refresh();
    if (isRunning) _startTimer();
  }

  /// Synchronizes with the deadline before accepting an interaction, as well
  /// as on timer ticks. A touch after expiry cannot gain a score between ticks.
  void refresh() {
    if (!isRunning) return;
    final activeElapsed = elapsed;
    remainingTime = gameDuration - activeElapsed;
    if (remainingTime == Duration.zero) {
      _accumulatedElapsed = activeElapsed;
      _runningSince = null;
      _stopped = true;
      _cancelTimer();
    }
    value = _formatTime(remainingTime);
  }

  void pause() {
    if (!isRunning) return;
    refresh();
    if (!isRunning) return;
    _accumulatedElapsed = elapsed;
    _runningSince = null;
    _cancelTimer();
  }

  void resume() {
    if (!isPaused) return;
    _runningSince = _monotonicNow();
    _startTimer();
  }

  void stop() {
    if (_disposed || _stopped) return;
    refresh();
    _accumulatedElapsed = elapsed;
    _runningSince = null;
    _stopped = true;
    _cancelTimer();
  }

  @override
  void dispose() {
    if (_disposed) return;
    stop();
    _disposed = true;
    super.dispose();
  }

  void _startTimer() {
    _cancelTimer();
    _timer = _createTimer(const Duration(seconds: 1), (_) => refresh());
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  static Duration Function() _newMonotonicSource() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  static String _formatTime(Duration remaining) {
    // Round up so a fraction of a second remaining does not display 00:00.
    final totalSeconds =
        (remaining.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
            Duration.microsecondsPerSecond;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final prefix = hours > 0 ? '$hours:' : '';
    return '$prefix${'$minutes'.padLeft(2, '0')}:'
        '${'$seconds'.padLeft(2, '0')}';
  }
}
