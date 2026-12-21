import 'package:fidgy/application/domain/game_config.dart';
import 'package:fidgy/application/domain/practice_adaptation.dart';
import 'package:fidgy/application/domain/session_record.dart';
import 'package:fidgy/application/domain/session_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

SessionRecord sample(
    {int hits = 15,
    int misses = 0,
    int level = 1,
    String difficulty = 'easy',
    bool abandoned = false,
    double width = 1200,
    double practiceSize = 1,
    Map<String, SessionPoint>? targetCenters,
    bool geometry = true,
    int time = 0}) {
  var elapsed = 0;
  final recorder = SessionRecorder(
      id: '$hits-$misses-$level-$difficulty-$width-$time-$abandoned',
      appVersion: 'test',
      sourceRevision: 'test',
      elapsedMs: () => elapsed,
      utcNow: () => DateTime.utc(2026, 10, 13, 4).add(Duration(seconds: time)),
      configuration: SessionConfiguration(
          hand: 'right',
          practiceSize: practiceSize,
          targetCenters: targetCenters,
          difficulty: difficulty,
          level: level,
          seed: 10,
          timeLimitMs: 360000,
          maximumHits: 70,
          passHits: 15,
          initialLives: 5));
  recorder.start();
  for (var i = 0; i < hits + misses; i++) {
    elapsed += 100;
    recorder.recordTouch(
        targetSequence: i < hits ? i : hits,
        targetRegionId: 'thumb',
        touchedRegionId: i < hits ? 'thumb' : null,
        activeElapsedMs: elapsed,
        responseLatencyMs: 100,
        geometry: geometry
            ? TargetGeometry(
                centerX: 100,
                centerY: 100,
                width: 100,
                height: 100,
                viewportWidth: width,
                viewportHeight: 700)
            : null,
        position: geometry ? SessionPoint(100, 100) : null);
  }
  return recorder.finish(
      endReason: abandoned ? 'abandoned' : 'timeUp',
      activeElapsedMs: elapsed,
      rawScore: hits,
      displayScore: hits * 2,
      remainingLives: 5 - misses,
      passed: !abandoned && hits >= 15);
}

void main() {
  test('abandonment and sparse input cannot trigger progression', () {
    expect(
        PracticeRecommendation.forSession(sample(hits: 20, abandoned: true))
            .changesSettings,
        isFalse);
    expect(PracticeRecommendation.forSession(sample(hits: 6)).changesSettings,
        isFalse);
  });

  test(
      'a passed accurate task changes hit target one level without shortening time',
      () {
    final recommendation =
        PracticeRecommendation.forSession(sample(hits: 18, misses: 2));
    expect(recommendation.next.level, 2);
    expect(recommendation.next.difficulty, Difficulty.easy);
    expect(recommendation.changesSettings, isTrue);
    expect(recommendation.explanation, contains('90%'));
    expect(
        PracticeRecommendation.forSession(sample(hits: 17, misses: 2))
            .changesSettings,
        isFalse);
  });

  test(
      'low accuracy eases one step while respecting level and difficulty floors',
      () {
    expect(
        PracticeRecommendation.forSession(sample(hits: 6, misses: 4, level: 3))
            .next
            .level,
        2);
    expect(
        PracticeRecommendation.forSession(
                sample(hits: 6, misses: 4, difficulty: 'hard'))
            .next
            .difficulty,
        Difficulty.normal);
    expect(
        PracticeRecommendation.forSession(sample(hits: 6, misses: 4))
            .changesSettings,
        isFalse);
    expect(
        PracticeRecommendation.forSession(sample(hits: 20, level: 15))
            .next
            .level,
        15);
  });

  test(
      'history comparison excludes abandoned, unpositioned and changed-device records',
      () {
    final records = [
      sample(time: 2),
      sample(time: 1),
      sample(width: 1000),
      sample(abandoned: true),
      sample(geometry: false),
      sample(level: 2),
      sample(practiceSize: 1.2),
    ];
    final groups = ComparableSessionGroup.fromRecords(records);
    expect(groups, hasLength(1));
    expect(groups.single.sessions, hasLength(2));
    expect(
        groups.single.sessions.first.startedAtUtc
            .isBefore(groups.single.sessions.last.startedAtUtc),
        isTrue);
  });
  test(
      'custom position signature is stable in JSON and separates history groups',
      () {
    final a = {
      for (final name in ['thumb', 'pointing', 'middle', 'ring', 'pinky'])
        name: SessionPoint(.2, .4)
    };
    final b = Map<String, SessionPoint>.of(a)..['thumb'] = SessionPoint(.3, .4);
    final r = sample(targetCenters: a), changed = sample(targetCenters: b);
    final restored = SessionRecord.fromJson(r.toJson());
    expect(ComparableSessionGroup.settingsKey(restored),
        ComparableSessionGroup.settingsKey(r));
    expect(ComparableSessionGroup.settingsKey(changed),
        isNot(ComparableSessionGroup.settingsKey(r)));
    expect(ComparableSessionGroup.fromRecords([r, changed]), isEmpty);
  });
}
