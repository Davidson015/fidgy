import 'dart:math' as math;

/// A rendered canvas position in logical pixels, not millimetres.
class SessionPoint {
  final double x;
  final double y;

  SessionPoint(this.x, this.y) {
    _finite(x, 'position.x');
    _finite(y, 'position.y');
  }

  Map<String, Object?> toJson() => {'x': x, 'y': y};

  factory SessionPoint.fromJson(Object? raw) {
    final json = _map(raw, 'position');
    return SessionPoint(_number(json, 'x'), _number(json, 'y'));
  }
}

/// Bounds of the active target at the instant of the pointer event.
/// All coordinates use the same rendered logical-pixel canvas as the position.
class TargetGeometry {
  final double centerX;
  final double centerY;
  final double width;
  final double height;
  final double viewportWidth;
  final double viewportHeight;

  TargetGeometry({
    required this.centerX,
    required this.centerY,
    required this.width,
    required this.height,
    required this.viewportWidth,
    required this.viewportHeight,
  }) {
    _finite(centerX, 'centerX');
    _finite(centerY, 'centerY');
    for (final value in [width, height, viewportWidth, viewportHeight]) {
      if (!value.isFinite || value <= 0) {
        throw const FormatException('Geometry dimensions must be positive.');
      }
    }
  }

  SessionPoint relativePosition(SessionPoint position) => SessionPoint(
        (position.x - centerX) / width,
        (position.y - centerY) / height,
      );

  double normalizedSpatialError(SessionPoint position) {
    final relative = relativePosition(position);
    return math.sqrt(4 * relative.x * relative.x + 4 * relative.y * relative.y);
  }

  Map<String, Object?> toJson() => {
        'coordinateSpace': 'renderedCanvasLogicalPixels',
        'centerX': centerX,
        'centerY': centerY,
        'width': width,
        'height': height,
        'viewportWidth': viewportWidth,
        'viewportHeight': viewportHeight,
      };

  factory TargetGeometry.fromJson(Object? raw) {
    final json = _map(raw, 'geometry');
    if (_string(json, 'coordinateSpace') != 'renderedCanvasLogicalPixels') {
      throw const FormatException('Unsupported geometry coordinate space.');
    }
    return TargetGeometry(
      centerX: _number(json, 'centerX'),
      centerY: _number(json, 'centerY'),
      width: _number(json, 'width'),
      height: _number(json, 'height'),
      viewportWidth: _number(json, 'viewportWidth'),
      viewportHeight: _number(json, 'viewportHeight'),
    );
  }
}

class SessionConfiguration {
  final String hand;
  final String difficulty;
  final int level;
  final int seed;
  final int timeLimitMs;
  final int maximumHits;
  final int passHits;
  final int initialLives;
  final String taskMode;
  final String layoutVersion;
  final double practiceSize;
  final Map<String, SessionPoint> targetCenters;

  SessionConfiguration({
    required this.hand,
    required this.difficulty,
    required this.level,
    required this.seed,
    required this.timeLimitMs,
    required this.maximumHits,
    required this.passHits,
    required this.initialLives,
    this.taskMode = 'practice',
    this.layoutVersion = 'five-regions-fixed-v1',
    this.practiceSize = 1,
    Map<String, SessionPoint>? targetCenters,
  }) : targetCenters = Map.unmodifiable(targetCenters ?? {}) {
    if (!['left', 'right'].contains(hand) ||
        !['easy', 'normal', 'hard'].contains(difficulty) ||
        level < 1 ||
        level > 15 ||
        timeLimitMs <= 0 ||
        maximumHits <= 0 ||
        passHits < 0 ||
        passHits > maximumHits ||
        initialLives <= 0 ||
        !['practice', 'assessment'].contains(taskMode) ||
        layoutVersion.isEmpty ||
        !practiceSize.isFinite ||
        practiceSize < .7 ||
        practiceSize > 2) {
      throw const FormatException('Invalid session configuration.');
    }
    const names = ['thumb', 'pointing', 'middle', 'ring', 'pinky'];
    if (this.targetCenters.isNotEmpty &&
        (this.targetCenters.length != 5 ||
            !names.every(this.targetCenters.containsKey) ||
            this.targetCenters.values.any((p) =>
                !p.x.isFinite ||
                !p.y.isFinite ||
                p.x < 0 ||
                p.x > 1 ||
                p.y < 0 ||
                p.y > 1))) {
      throw const FormatException('Invalid normalized target centers');
    }
  }

  Map<String, Object?> toJson() => {
        'hand': hand,
        'difficulty': difficulty,
        'level': level,
        'seed': seed,
        'timeLimitMs': timeLimitMs,
        'maximumHits': maximumHits,
        'passHits': passHits,
        'initialLives': initialLives,
        'taskMode': taskMode,
        'layoutVersion': layoutVersion,
        'practiceSize': practiceSize,
        'targetCenters':
            targetCenters.map((key, value) => MapEntry(key, value.toJson())),
      };

  factory SessionConfiguration.fromJson(Object? raw) {
    final json = _map(raw, 'configuration');
    return SessionConfiguration(
      hand: _string(json, 'hand'),
      difficulty: _string(json, 'difficulty'),
      level: _integer(json, 'level'),
      seed: _integer(json, 'seed', nonNegative: false),
      timeLimitMs: _integer(json, 'timeLimitMs'),
      maximumHits: _integer(json, 'maximumHits'),
      passHits: _integer(json, 'passHits'),
      initialLives: _integer(json, 'initialLives'),
      taskMode: _string(json, 'taskMode'),
      layoutVersion: _string(json, 'layoutVersion'),
      practiceSize:
          json['practiceSize'] == null ? 1 : _number(json, 'practiceSize'),
      targetCenters: json['targetCenters'] == null
          ? {}
          : _map(json['targetCenters'], 'targetCenters')
              .map((key, value) => MapEntry(key, SessionPoint.fromJson(value))),
    );
  }
}

/// Region IDs describe UI regions only. They cannot verify anatomical fingers.
class SessionEvent {
  final int sequence;
  final String kind;
  final int elapsedMs;
  final int activeElapsedMs;
  final int? targetSequence;
  final String? targetRegionId;
  final String? touchedRegionId;
  final bool? correct;
  final int? responseLatencyMs;
  final bool timingValid;
  final TargetGeometry? geometry;
  final SessionPoint? position;
  final String? detail;

  SessionEvent({
    required this.sequence,
    required this.kind,
    required this.elapsedMs,
    required this.activeElapsedMs,
    this.targetSequence,
    this.targetRegionId,
    this.touchedRegionId,
    this.correct,
    this.responseLatencyMs,
    this.timingValid = false,
    this.geometry,
    this.position,
    this.detail,
  }) {
    if (sequence < 0 ||
        elapsedMs < 0 ||
        activeElapsedMs < 0 ||
        (targetSequence != null && targetSequence! < 0) ||
        !['touch', 'pause', 'resume', 'end'].contains(kind)) {
      throw const FormatException('Invalid event sequence, time, or kind.');
    }
    if (kind == 'touch') {
      if (targetSequence == null ||
          targetSequence! < 0 ||
          targetRegionId == null ||
          targetRegionId!.isEmpty ||
          touchedRegionId == '' ||
          correct == null ||
          correct != (touchedRegionId == targetRegionId) ||
          responseLatencyMs == null ||
          responseLatencyMs! < 0 ||
          responseLatencyMs! > activeElapsedMs ||
          ((geometry == null) != (position == null))) {
        throw const FormatException('Invalid touch event.');
      }
      if (geometry != null && !normalizedSpatialError!.isFinite) {
        throw const FormatException('Spatial error must be finite.');
      }
    } else if (correct != null ||
        responseLatencyMs != null ||
        targetRegionId != null ||
        touchedRegionId != null ||
        geometry != null ||
        position != null ||
        timingValid) {
      throw const FormatException(
          'Lifecycle events cannot contain touch data.');
    }
    if (kind == 'pause' && targetSequence == null) {
      throw const FormatException(
          'A pause must identify its interrupted target.');
    }
  }

  SessionPoint? get relativePosition => geometry?.relativePosition(position!);
  double? get normalizedSpatialError =>
      geometry?.normalizedSpatialError(position!);

  Map<String, Object?> toJson() => {
        'sequence': sequence,
        'kind': kind,
        'elapsedMs': elapsedMs,
        'activeElapsedMs': activeElapsedMs,
        if (targetSequence != null) 'targetSequence': targetSequence,
        if (targetRegionId != null) 'targetRegionId': targetRegionId,
        if (kind == 'touch') 'touchedRegionId': touchedRegionId,
        if (correct != null) 'correct': correct,
        if (responseLatencyMs != null) 'responseLatencyMs': responseLatencyMs,
        'timingValid': timingValid,
        if (geometry != null) 'geometry': geometry!.toJson(),
        if (position != null) 'position': position!.toJson(),
        if (relativePosition != null)
          'relativePosition': relativePosition!.toJson(),
        if (normalizedSpatialError != null)
          'normalizedSpatialError': normalizedSpatialError,
        if (detail != null) 'detail': detail,
      };

  factory SessionEvent.fromJson(Object? raw) {
    final json = _map(raw, 'event');
    return SessionEvent(
      sequence: _integer(json, 'sequence'),
      kind: _string(json, 'kind'),
      elapsedMs: _integer(json, 'elapsedMs'),
      activeElapsedMs: _integer(json, 'activeElapsedMs'),
      targetSequence: json['targetSequence'] == null
          ? null
          : _integer(json, 'targetSequence'),
      targetRegionId: _optionalString(json, 'targetRegionId'),
      touchedRegionId: _optionalString(json, 'touchedRegionId'),
      correct: json['correct'] == null ? null : _boolean(json, 'correct'),
      responseLatencyMs: json['responseLatencyMs'] == null
          ? null
          : _integer(json, 'responseLatencyMs'),
      timingValid: _boolean(json, 'timingValid'),
      geometry: json['geometry'] == null
          ? null
          : TargetGeometry.fromJson(json['geometry']),
      position: json['position'] == null
          ? null
          : SessionPoint.fromJson(json['position']),
      detail: _optionalString(json, 'detail'),
    );
  }
}

class SessionMetrics {
  final int totalTouches;
  final int correctTouches;
  final int wrongRegionTouches;
  final int openSpaceTouches;
  final int spatialSampleCount;
  final int validCorrectLatencySampleCount;
  final int interruptionCount;
  final double? meanNormalizedSpatialError;
  final double? meanCorrectResponseLatencyMs;

  SessionMetrics._({
    required this.totalTouches,
    required this.correctTouches,
    required this.wrongRegionTouches,
    required this.openSpaceTouches,
    required this.spatialSampleCount,
    required this.validCorrectLatencySampleCount,
    required this.interruptionCount,
    required this.meanNormalizedSpatialError,
    required this.meanCorrectResponseLatencyMs,
  });

  factory SessionMetrics.fromEvents(List<SessionEvent> events) {
    final touches = events.where((event) => event.kind == 'touch').toList();
    final spatial = touches.where((event) => event.geometry != null).toList();
    final latency =
        touches.where((event) => event.correct! && event.timingValid).toList();
    return SessionMetrics._(
      totalTouches: touches.length,
      correctTouches: touches.where((event) => event.correct!).length,
      wrongRegionTouches: touches
          .where((event) => !event.correct! && event.touchedRegionId != null)
          .length,
      openSpaceTouches:
          touches.where((event) => event.touchedRegionId == null).length,
      spatialSampleCount: spatial.length,
      validCorrectLatencySampleCount: latency.length,
      interruptionCount: events.where((event) => event.kind == 'pause').length,
      meanNormalizedSpatialError: spatial.isEmpty
          ? null
          : spatial.fold<double>(
                  0, (sum, event) => sum + event.normalizedSpatialError!) /
              spatial.length,
      meanCorrectResponseLatencyMs: latency.isEmpty
          ? null
          : latency.fold<int>(
                  0, (sum, event) => sum + event.responseLatencyMs!) /
              latency.length,
    );
  }

  double? get hitRate =>
      totalTouches == 0 ? null : correctTouches / totalTouches;

  Map<String, Object?> toJson() => {
        'totalTouches': totalTouches,
        'correctTouches': correctTouches,
        'wrongRegionTouches': wrongRegionTouches,
        'openSpaceTouches': openSpaceTouches,
        'hitRate': hitRate,
        'hitRateDefinition':
            'correctTouches / all recorded touches; null if none',
        'spatialSampleCount': spatialSampleCount,
        'meanNormalizedSpatialError': meanNormalizedSpatialError,
        'spatialErrorDefinition':
            'sqrt((dx/(targetWidth/2))^2 + (dy/(targetHeight/2))^2); '
                'all touches with matched rendered geometry and position',
        'validCorrectLatencySampleCount': validCorrectLatencySampleCount,
        'meanCorrectResponseLatencyMs': meanCorrectResponseLatencyMs,
        'latencyDefinition':
            'active milliseconds since target presentation; correct touches '
                'only; interrupted targets excluded',
        'interruptionCount': interruptionCount,
        'clinicalInterpretation': 'none; gameplay measures only',
      };
}

class SessionRecord {
  static const schemaVersion = 1;
  static const source = 'Fidgy';
  final String id;
  final String appVersion;
  final String sourceRevision;
  final SessionConfiguration configuration;
  final DateTime startedAtUtc;
  final DateTime endedAtUtc;
  final String endReason;
  final int elapsedMs;
  final int activeElapsedMs;
  final int rawScore;
  final int displayScore;
  final int remainingLives;
  final bool passed;
  final List<SessionEvent> events;

  SessionRecord({
    required this.id,
    required this.appVersion,
    required this.sourceRevision,
    required this.configuration,
    required DateTime startedAtUtc,
    required DateTime endedAtUtc,
    required this.endReason,
    required this.elapsedMs,
    required this.activeElapsedMs,
    required this.rawScore,
    required this.displayScore,
    required this.remainingLives,
    required this.passed,
    required List<SessionEvent> events,
  })  : startedAtUtc = startedAtUtc.toUtc(),
        endedAtUtc = endedAtUtc.toUtc(),
        events = List.unmodifiable(events) {
    if (id.isEmpty ||
        appVersion.isEmpty ||
        sourceRevision.isEmpty ||
        !['completed', 'timeUp', 'outOfLives', 'abandoned']
            .contains(endReason) ||
        elapsedMs < 0 ||
        activeElapsedMs < 0 ||
        rawScore < 0 ||
        rawScore > configuration.maximumHits ||
        displayScore != rawScore * 2 ||
        remainingLives < 0 ||
        remainingLives > configuration.initialLives) {
      throw const FormatException('Invalid session record.');
    }
    var lastElapsed = 0;
    var lastActive = 0;
    var correctCount = 0;
    var wrongCount = 0;
    var paused = false;
    final interruptedTargets = <int>{};
    for (var index = 0; index < events.length; index++) {
      final event = events[index];
      if (event.sequence != index ||
          event.elapsedMs < lastElapsed ||
          event.activeElapsedMs < lastActive ||
          event.elapsedMs > elapsedMs ||
          event.activeElapsedMs > activeElapsedMs ||
          (event.kind == 'end' && index != events.length - 1)) {
        throw const FormatException(
            'Events must be ordered within the session.');
      }
      lastElapsed = event.elapsedMs;
      lastActive = event.activeElapsedMs;
      if (event.kind == 'pause') {
        if (paused || event.targetSequence != correctCount) {
          throw const FormatException(
              'Repeated pause or invalid interrupted target.');
        }
        interruptedTargets.add(event.targetSequence!);
        paused = true;
      } else if (event.kind == 'resume') {
        if (!paused) throw const FormatException('Resume without pause.');
        paused = false;
      } else if (event.kind == 'touch') {
        if (paused ||
            event.targetSequence != correctCount ||
            (event.timingValid &&
                interruptedTargets.contains(event.targetSequence))) {
          throw const FormatException(
              'Touch during pause or invalid target sequence.');
        }
        if (event.correct!) {
          correctCount++;
        } else {
          wrongCount++;
        }
      }
    }
    if (events.isEmpty ||
        events.last.kind != 'end' ||
        events.last.detail != endReason ||
        events.last.elapsedMs != elapsedMs ||
        events.last.activeElapsedMs != activeElapsedMs) {
      throw const FormatException(
          'A session requires a matching final end event.');
    }
    if (correctCount != rawScore ||
        remainingLives != configuration.initialLives - wrongCount) {
      throw const FormatException(
          'Session outcome does not match recorded touches.');
    }
  }

  SessionMetrics get metrics => SessionMetrics.fromEvents(events);

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'source': source,
        'id': id,
        'appVersion': appVersion,
        'sourceRevision': sourceRevision,
        'configuration': configuration.toJson(),
        'startedAtUtc': startedAtUtc.toIso8601String(),
        'endedAtUtc': endedAtUtc.toIso8601String(),
        'endReason': endReason,
        'elapsedMs': elapsedMs,
        'activeElapsedMs': activeElapsedMs,
        'rawScore': rawScore,
        'displayScore': displayScore,
        'remainingLives': remainingLives,
        'passed': passed,
        'regionIdentity': 'UI region only; anatomical finger not verified',
        'events': events.map((event) => event.toJson()).toList(),
        'metrics': metrics.toJson(),
      };

  factory SessionRecord.fromJson(Object? raw) {
    final json = _map(raw, 'session');
    if (_integer(json, 'schemaVersion') != schemaVersion ||
        _string(json, 'source') != source) {
      throw const FormatException('Unsupported session schema or source.');
    }
    final rawEvents = json['events'];
    if (rawEvents is! List) {
      throw const FormatException('Session events must be an array.');
    }
    return SessionRecord(
      id: _string(json, 'id'),
      appVersion: _string(json, 'appVersion'),
      sourceRevision: _string(json, 'sourceRevision'),
      configuration: SessionConfiguration.fromJson(json['configuration']),
      startedAtUtc: _utc(json, 'startedAtUtc'),
      endedAtUtc: _utc(json, 'endedAtUtc'),
      endReason: _string(json, 'endReason'),
      elapsedMs: _integer(json, 'elapsedMs'),
      activeElapsedMs: _integer(json, 'activeElapsedMs'),
      rawScore: _integer(json, 'rawScore'),
      displayScore: _integer(json, 'displayScore'),
      remainingLives: _integer(json, 'remainingLives'),
      passed: _boolean(json, 'passed'),
      events: rawEvents.map(SessionEvent.fromJson).toList(),
    );
  }
}

Map<String, Object?> _map(Object? raw, String label) {
  if (raw is! Map || raw.keys.any((key) => key is! String)) {
    throw FormatException('$label must be a JSON object.');
  }
  return Map<String, Object?>.from(raw);
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('$key must be a nonempty string.');
  }
  return value;
}

String? _optionalString(Map<String, Object?> json, String key) =>
    json[key] == null ? null : _string(json, key);

int _integer(Map<String, Object?> json, String key, {bool nonNegative = true}) {
  final value = json[key];
  if (value is! int || (nonNegative && value < 0)) {
    throw FormatException(
        '$key must be ${nonNegative ? 'a nonnegative' : 'an'} integer.');
  }
  return value;
}

double _number(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! num || !value.isFinite) {
    throw FormatException('$key must be finite.');
  }
  return value.toDouble();
}

bool _boolean(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! bool) throw FormatException('$key must be a boolean.');
  return value;
}

DateTime _utc(Map<String, Object?> json, String key) {
  final value = _string(json, key);
  final result = DateTime.tryParse(value);
  if (result == null ||
      !value.endsWith('Z') ||
      result.toUtc().toIso8601String() != value) {
    throw FormatException('$key must be an ISO 8601 UTC timestamp.');
  }
  return result.toUtc();
}

void _finite(double value, String key) {
  if (!value.isFinite) throw FormatException('$key must be finite.');
}
