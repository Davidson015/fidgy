import 'dart:math';

import 'session_record.dart';

/// Records local gameplay evidence without collecting names or medical data.
/// A monotonic wall clock includes interruptions; the controller supplies
/// active elapsed time with paused time removed.
class SessionRecorder {
  final SessionConfiguration configuration;
  final String appVersion;
  final String sourceRevision;
  final String id;
  final DateTime Function() _utcNow;
  final Stopwatch _stopwatch = Stopwatch();
  final int Function()? _elapsedMsOverride;
  final List<SessionEvent> _events = [];
  final Set<int> _interruptedTargets = {};
  DateTime? _startedAtUtc;
  SessionRecord? _finished;
  bool _paused = false;

  SessionRecorder({
    required this.configuration,
    required this.appVersion,
    required this.sourceRevision,
    String? id,
    DateTime Function()? utcNow,
    int Function()? elapsedMs,
  })  : id = id ??
            '${DateTime.now().toUtc().microsecondsSinceEpoch}-'
                '${Random.secure().nextInt(0x7fffffff).toRadixString(16)}',
        _utcNow = utcNow ?? (() => DateTime.now().toUtc()),
        _elapsedMsOverride = elapsedMs;

  bool get hasStarted => _startedAtUtc != null;
  bool get isFinished => _finished != null;
  int get elapsedMs =>
      _elapsedMsOverride?.call() ?? _stopwatch.elapsedMilliseconds;

  void start() {
    if (hasStarted || isFinished) return;
    _startedAtUtc = _utcNow().toUtc();
    _stopwatch.start();
  }

  void recordTouch({
    required int targetSequence,
    required String targetRegionId,
    String? touchedRegionId,
    required int activeElapsedMs,
    required int responseLatencyMs,
    bool targetInterrupted = false,
    TargetGeometry? geometry,
    SessionPoint? position,
  }) {
    _requireRunning();
    _events.add(SessionEvent(
      sequence: _events.length,
      kind: 'touch',
      elapsedMs: elapsedMs,
      activeElapsedMs: activeElapsedMs,
      targetSequence: targetSequence,
      targetRegionId: targetRegionId,
      touchedRegionId: touchedRegionId,
      correct: touchedRegionId == targetRegionId,
      responseLatencyMs: responseLatencyMs,
      timingValid:
          !targetInterrupted && !_interruptedTargets.contains(targetSequence),
      geometry: geometry,
      position: position,
    ));
  }

  void pause(
      {required int activeElapsedMs,
      required int targetSequence,
      String detail = 'appInactive'}) {
    if (!hasStarted || isFinished || _paused) return;
    _interruptedTargets.add(targetSequence);
    _events.add(SessionEvent(
      sequence: _events.length,
      kind: 'pause',
      elapsedMs: elapsedMs,
      activeElapsedMs: activeElapsedMs,
      targetSequence: targetSequence,
      detail: detail,
    ));
    _paused = true;
  }

  void resume({required int activeElapsedMs, String detail = 'appResumed'}) {
    if (!hasStarted || isFinished || !_paused) return;
    _events.add(SessionEvent(
      sequence: _events.length,
      kind: 'resume',
      elapsedMs: elapsedMs,
      activeElapsedMs: activeElapsedMs,
      detail: detail,
    ));
    _paused = false;
  }

  SessionRecord finish({
    required String endReason,
    required int activeElapsedMs,
    required int rawScore,
    required int displayScore,
    required int remainingLives,
    required bool passed,
  }) {
    if (_finished != null) return _finished!;
    start();
    final endedElapsedMs = elapsedMs;
    final endEvent = SessionEvent(
      sequence: _events.length,
      kind: 'end',
      elapsedMs: endedElapsedMs,
      activeElapsedMs: activeElapsedMs,
      detail: endReason,
    );
    // Validate before mutating the event list, so callers can correct a failure.
    final result = SessionRecord(
      id: id,
      appVersion: appVersion,
      sourceRevision: sourceRevision,
      configuration: configuration,
      startedAtUtc: _startedAtUtc!,
      endedAtUtc: _utcNow().toUtc(),
      endReason: endReason,
      elapsedMs: endedElapsedMs,
      activeElapsedMs: activeElapsedMs,
      rawScore: rawScore,
      displayScore: displayScore,
      remainingLives: remainingLives,
      passed: passed,
      events: [..._events, endEvent],
    );
    _stopwatch.stop();
    _events.add(endEvent);
    _finished = result;
    return result;
  }

  void _requireRunning() {
    if (!hasStarted || isFinished || _paused) {
      throw StateError('A touch requires a started, unpaused session.');
    }
  }
}
