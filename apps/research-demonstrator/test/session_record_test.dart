import 'dart:convert';

import 'package:fidgy/application/domain/session_record.dart';
import 'package:fidgy/application/domain/session_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

SessionConfiguration _configuration() => SessionConfiguration(
      hand: 'left',
      difficulty: 'easy',
      level: 1,
      seed: 10,
      timeLimitMs: 360000,
      maximumHits: 25,
      passHits: 15,
      initialLives: 5,
    );

TargetGeometry _geometry({double scale = 1}) => TargetGeometry(
      centerX: 100 * scale,
      centerY: 200 * scale,
      width: 80 * scale,
      height: 120 * scale,
      viewportWidth: 1000 * scale,
      viewportHeight: 800 * scale,
    );

void main() {
  test('round trip recomputes metrics and preserves full session provenance',
      () {
    var now = 0;
    final recorder = SessionRecorder(
      configuration: _configuration(),
      appVersion: '0.0.1+3',
      sourceRevision: 'test-revision',
      id: 'round-trip',
      utcNow: () => DateTime.utc(2026, 10, 9).add(Duration(milliseconds: now)),
      elapsedMs: () => now,
    );
    recorder.start();
    now = 100;
    recorder.recordTouch(
        targetSequence: 0,
        targetRegionId: 'region-a',
        touchedRegionId: null,
        activeElapsedMs: 100,
        responseLatencyMs: 100,
        geometry: _geometry(),
        position: SessionPoint(140, 200));
    now = 200;
    recorder.recordTouch(
        targetSequence: 0,
        targetRegionId: 'region-a',
        touchedRegionId: 'region-a',
        activeElapsedMs: 200,
        responseLatencyMs: 200,
        geometry: _geometry(),
        position: SessionPoint(100, 200));
    now = 300;
    final record = recorder.finish(
        endReason: 'abandoned',
        activeElapsedMs: 300,
        rawScore: 1,
        displayScore: 2,
        remainingLives: 4,
        passed: false);
    final restored =
        SessionRecord.fromJson(jsonDecode(jsonEncode(record.toJson())));
    expect(restored.toJson(), record.toJson());
    expect(restored.events, hasLength(3));
    expect(restored.configuration.hand, 'left');
    expect(restored.startedAtUtc.isUtc, isTrue);
    expect(restored.sourceRevision, 'test-revision');
    expect(restored.metrics.totalTouches, 2);
    expect(restored.metrics.hitRate, 0.5);
    expect(restored.metrics.openSpaceTouches, 1);
    expect(restored.metrics.spatialSampleCount, 2);
    expect(restored.metrics.meanNormalizedSpatialError, 0.5);
    expect(restored.metrics.validCorrectLatencySampleCount, 1);
    expect(restored.metrics.meanCorrectResponseLatencyMs, 200);
  });

  test('interruption excludes retained target latency, keeps touches and error',
      () {
    var now = 0;
    final recorder = SessionRecorder(
        configuration: _configuration(),
        appVersion: 'test',
        sourceRevision: 'test',
        elapsedMs: () => now);
    recorder.start();
    now = 100;
    recorder.pause(activeElapsedMs: 100, targetSequence: 0);
    now = 1000;
    expect(
        () => recorder.recordTouch(
            targetSequence: 0,
            targetRegionId: 'a',
            touchedRegionId: 'a',
            activeElapsedMs: 100,
            responseLatencyMs: 100),
        throwsStateError);
    recorder.resume(activeElapsedMs: 100);
    now = 1200;
    recorder.recordTouch(
        targetSequence: 0,
        targetRegionId: 'a',
        touchedRegionId: 'b',
        activeElapsedMs: 300,
        responseLatencyMs: 300);
    now = 1300;
    recorder.recordTouch(
        targetSequence: 0,
        targetRegionId: 'a',
        touchedRegionId: 'a',
        activeElapsedMs: 400,
        responseLatencyMs: 400);
    now = 1400;
    recorder.recordTouch(
        targetSequence: 1,
        targetRegionId: 'a',
        touchedRegionId: 'a',
        activeElapsedMs: 500,
        responseLatencyMs: 100);
    final record = recorder.finish(
        endReason: 'abandoned',
        activeElapsedMs: 500,
        rawScore: 2,
        displayScore: 4,
        remainingLives: 4,
        passed: false);
    expect(record.elapsedMs, 1400);
    expect(record.activeElapsedMs, 500);
    expect(record.metrics.interruptionCount, 1);
    expect(record.metrics.correctTouches, 2);
    expect(record.metrics.wrongRegionTouches, 1);
    expect(record.metrics.validCorrectLatencySampleCount, 1);
    expect(record.metrics.meanCorrectResponseLatencyMs, 100);
    expect(record.events[2].timingValid, isFalse);
    expect(record.events[3].timingValid, isFalse);
    expect(record.events[4].timingValid, isTrue);
  });

  test('normalized spatial error is scale invariant in rendered coordinates',
      () {
    final original = _geometry().normalizedSpatialError(SessionPoint(120, 230));
    final scaled =
        _geometry(scale: 2).normalizedSpatialError(SessionPoint(240, 460));
    expect(original, closeTo(0.7071067811865476, 1e-12));
    expect(scaled, closeTo(original, 1e-12));
    expect(_geometry().relativePosition(SessionPoint(120, 230)).toJson(),
        {'x': 0.25, 'y': 0.25});
  });

  test(
      'controller interruption flag excludes latency even without a pause event',
      () {
    var now = 0;
    final recorder = SessionRecorder(
        configuration: _configuration(),
        appVersion: 'test',
        sourceRevision: 'test',
        elapsedMs: () => now);
    recorder.start();
    now = 100;
    recorder.recordTouch(
        targetSequence: 0,
        targetRegionId: 'a',
        touchedRegionId: 'a',
        activeElapsedMs: 100,
        responseLatencyMs: 100,
        targetInterrupted: true);
    final record = recorder.finish(
        endReason: 'abandoned',
        activeElapsedMs: 100,
        rawScore: 1,
        displayScore: 2,
        remainingLives: 5,
        passed: false);
    expect(record.metrics.hitRate, 1);
    expect(record.metrics.validCorrectLatencySampleCount, 0);
    expect(record.metrics.meanCorrectResponseLatencyMs, isNull);
    expect(record.metrics.spatialSampleCount, 0);
  });

  test('untouched abandonment has undefined rates and idempotent finish', () {
    final recorder = SessionRecorder(
        configuration: _configuration(),
        appVersion: 'test',
        sourceRevision: 'test',
        elapsedMs: () => 0);
    final first = recorder.finish(
        endReason: 'abandoned',
        activeElapsedMs: 0,
        rawScore: 0,
        displayScore: 0,
        remainingLives: 5,
        passed: false);
    expect(first.metrics.hitRate, isNull);
    expect(first.metrics.meanNormalizedSpatialError, isNull);
    expect(first.metrics.meanCorrectResponseLatencyMs, isNull);
    expect(
        recorder.finish(
            endReason: 'timeUp',
            activeElapsedMs: 999,
            rawScore: 0,
            displayScore: 0,
            remainingLives: 5,
            passed: false),
        same(first));
    expect(
        () => recorder.recordTouch(
            targetSequence: 0,
            targetRegionId: 'a',
            activeElapsedMs: 0,
            responseLatencyMs: 0),
        throwsStateError);
  });

  test(
      'invalid schema, outcomes, timestamps, geometry, and event time rejected',
      () {
    final record = SessionRecorder(
            configuration: _configuration(),
            appVersion: 'test',
            sourceRevision: 'test',
            elapsedMs: () => 0)
        .finish(
            endReason: 'abandoned',
            activeElapsedMs: 0,
            rawScore: 0,
            displayScore: 0,
            remainingLives: 5,
            passed: false);
    for (final field in <String, Object?>{
      'schemaVersion': 999,
      'rawScore': 1,
      'startedAtUtc': '2026-10-09T00:00:00',
      'endReason': 'diagnosed',
      'elapsedMs': -1,
    }.entries) {
      final json = record.toJson();
      json[field.key] = field.value;
      expect(() => SessionRecord.fromJson(json), throwsFormatException,
          reason: field.key);
    }
    expect(
        () => TargetGeometry(
            centerX: 0,
            centerY: 0,
            width: 0,
            height: 1,
            viewportWidth: 1,
            viewportHeight: 1),
        throwsFormatException);
    expect(() => SessionPoint(double.nan, 0), throwsFormatException);
    final unordered = record.toJson();
    (unordered['events'] as List).first['elapsedMs'] = 1;
    expect(() => SessionRecord.fromJson(unordered), throwsFormatException);
    expect(
        () => SessionEvent(
            sequence: 0,
            kind: 'touch',
            elapsedMs: 20,
            activeElapsedMs: 20,
            targetSequence: 0,
            targetRegionId: 'a',
            touchedRegionId: 'b',
            correct: true,
            responseLatencyMs: 20),
        throwsFormatException);
    expect(
        () => SessionEvent(
            sequence: 0,
            kind: 'touch',
            elapsedMs: 20,
            activeElapsedMs: 20,
            targetSequence: 0,
            targetRegionId: 'a',
            touchedRegionId: 'a',
            correct: true,
            responseLatencyMs: 21),
        throwsFormatException);
  });
}
