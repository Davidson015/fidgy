import 'game_config.dart';
import 'session_record.dart';

/// A deliberately simple, optional gameplay rule, not a clinical prescription.
class PracticeRecommendation {
  static const ruleVersion = 'practice-progression-v1';
  final GameConfig next;
  final String explanation;
  final bool changesSettings;

  const PracticeRecommendation(
      this.next, this.explanation, this.changesSettings);

  factory PracticeRecommendation.forSession(SessionRecord session) {
    final settings = session.configuration;
    final hand = Hand.values.byName(settings.hand);
    final difficulty = Difficulty.values.byName(settings.difficulty);
    GameConfig config(int level, Difficulty value) =>
        GameConfig(level: level, hand: hand, difficulty: value);
    final current = config(settings.level, difficulty);
    final metrics = session.metrics;
    if (session.endReason == 'abandoned' || metrics.totalTouches < 10) {
      return PracticeRecommendation(
          current,
          'Keep the same settings: this rule needs a finished task and at '
          'least 10 touches. You can choose your settings yourself.',
          false);
    }
    if (session.passed && metrics.hitRate! >= .90 && settings.level < 15) {
      return PracticeRecommendation(
          config(settings.level + 1, difficulty),
          'Optional next practice: level ${settings.level + 1}. The task '
          'passed with at least 90% correct touches across '
          '${metrics.totalTouches} touches. Only the hit target changes; '
          'the time limit stays the same.',
          true);
    }
    if (!session.passed && metrics.hitRate! < .70) {
      if (settings.level > 1) {
        return PracticeRecommendation(
            config(settings.level - 1, difficulty),
            'Optional easier practice: level ${settings.level - 1}. The task '
            'did not pass and fewer than 70% of touches were correct. '
            'Only the hit target changes; the time limit stays the same.',
            true);
      }
      if (difficulty != Difficulty.easy) {
        final easier = Difficulty.values[difficulty.index - 1];
        return PracticeRecommendation(
            config(1, easier),
            'Optional easier practice: ${easier.name}, level 1. The task '
            'did not pass and fewer than 70% of touches were correct. '
            'This provides a longer time limit.',
            true);
      }
    }
    return PracticeRecommendation(
        current,
        'Keep the same settings. Progression needs a passed task with at '
        'least 90% correct touches; easing needs a task that did not pass '
        'with fewer than 70% correct touches. Levels stay within 1–15.',
        false);
  }
}

/// Compare only records with identical task and rendered-canvas settings.
/// This protects a descriptive task history from obvious device/layout mixing.
class ComparableSessionGroup {
  final List<SessionRecord> sessions;
  const ComparableSessionGroup(this.sessions);

  static String? settingsKey(SessionRecord record) {
    final positioned = record.events.where((event) => event.geometry != null);
    if (positioned.isEmpty) return null;
    final first = positioned.first.geometry!;
    if (positioned.any((event) =>
        event.geometry!.viewportWidth != first.viewportWidth ||
        event.geometry!.viewportHeight != first.viewportHeight)) return null;
    final c = record.configuration;
    return '${record.appVersion}/${c.hand}/${c.difficulty}/${c.level}/'
        '${c.seed}/${c.timeLimitMs}/${c.maximumHits}/${c.initialLives}/'
        '${c.taskMode}/${c.layoutVersion}/${c.practiceSize}/'
        '${[
      for (final name in ["thumb", "pointing", "middle", "ring", "pinky"])
        c.targetCenters[name]?.toJson()
    ].join(";")}/'
        '${first.viewportWidth}/${first.viewportHeight}/${first.width}';
  }

  static List<ComparableSessionGroup> fromRecords(List<SessionRecord> records) {
    final groups = <String, List<SessionRecord>>{};
    for (final record in records) {
      final key = settingsKey(record);
      if (key == null || record.endReason == 'abandoned') continue;
      groups.putIfAbsent(key, () => []).add(record);
    }
    return groups.values.where((records) => records.length >= 2).map((records) {
      records.sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
      return ComparableSessionGroup(List.unmodifiable(records));
    }).toList();
  }
}
