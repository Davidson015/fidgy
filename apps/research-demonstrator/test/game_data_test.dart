import 'dart:async';
import 'dart:convert';

import 'package:fidgy/application/domain/game_config.dart';
import 'package:fidgy/application/domain/game_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences implements GameDataPreferences {
  final Map<String, Object?> values = {};
  final List<String> operations = [];
  bool stringSuccess = true;
  bool intSuccess = true;
  bool throwOnString = false;
  Completer<void>? writeGate;

  @override
  Future<Object?> read(String key) async {
    operations.add('read:$key');
    return values[key];
  }

  @override
  Future<bool> writeString(String key, String value) async {
    operations.add('string:$key');
    await writeGate?.future;
    if (throwOnString) throw StateError('injected write failure');
    if (!stringSuccess) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> writeInt(String key, int value) async {
    operations.add('int:$key');
    if (!intSuccess) return false;
    values[key] = value;
    return true;
  }
}

GameConfig _config(
        {Hand hand = Hand.left,
        Difficulty difficulty = Difficulty.easy,
        int level = 1}) =>
    GameConfig(hand: hand, difficulty: difficulty, level: level);

void main() {
  test('awaited restore merges partial valid maps into complete enum defaults',
      () async {
    final preferences = _Preferences();
    preferences.values.addAll({
      GameData.gameCountKey: 7,
      GameData.dataKey: '{"0":{"0":{"1":30}}}',
    });
    final data = GameData(preferences: preferences);
    var notifications = 0;
    data.addListener(() => notifications++);
    await data.initialise();
    expect(data.gameCount, 7);
    expect(data.getScore(_config()), 30);
    expect(data.getUnlockedLevel(Difficulty.easy, Hand.left), 2);
    for (final hand in Hand.values) {
      for (final difficulty in Difficulty.values) {
        if (hand == Hand.left && difficulty == Difficulty.easy) continue;
        expect(data.getUnlockedLevel(difficulty, hand), 1);
        expect(data.getScore(_config(hand: hand, difficulty: difficulty)), 0);
      }
    }
    expect(notifications, 1);
    expect(preferences.operations.where((op) => op.startsWith('string:')),
        isEmpty);
    data.dispose();
  });

  test('unlocked level is capped at fifteen', () async {
    final preferences = _Preferences();
    preferences.values[GameData.dataKey] = '{"1":{"2":{"15":134}}}';
    final data = GameData(preferences: preferences);
    await data.initialise();
    expect(data.getUnlockedLevel(Difficulty.hard, Hand.right), 15);
    data.dispose();
  });

  test(
      'queued concurrent writes retain each exact game and increment once each',
      () async {
    final preferences = _Preferences();
    final data = GameData(preferences: preferences);
    await data.initialise();
    preferences.operations.clear();
    preferences.writeGate = Completer<void>();
    final first = data.recordScore(GameRecord.fromConfig(_config(), 40));
    final second = data.recordScore(GameRecord.fromConfig(
        _config(hand: Hand.right, difficulty: Difficulty.hard, level: 2), 42));
    final third = data.recordScore(GameRecord.fromConfig(_config(), 30));
    await Future<void>.delayed(Duration.zero);
    expect(preferences.operations, ['string:${GameData.dataKey}']);
    expect(data.gameCount, 0);
    preferences.writeGate!.complete();
    await Future.wait([first, second, third]);
    expect(data.gameCount, 3);
    expect(data.getScore(_config()), 40);
    expect(
        data.getScore(
            _config(hand: Hand.right, difficulty: Difficulty.hard, level: 2)),
        42);
    expect(preferences.operations, [
      'string:${GameData.dataKey}',
      'int:${GameData.gameCountKey}',
      'string:${GameData.dataKey}',
      'int:${GameData.gameCountKey}',
      'string:${GameData.dataKey}',
      'int:${GameData.gameCountKey}',
    ]);
    data.dispose();
  });

  test(
      'failed count write has no memory or notification commit and retry counts once',
      () async {
    final preferences = _Preferences();
    preferences.values[GameData.gameCountKey] = 4;
    final data = GameData(preferences: preferences);
    await data.initialise();
    var notifications = 0;
    data.addListener(() => notifications++);
    preferences.intSuccess = false;
    final record = GameRecord.fromConfig(_config(), 40);
    await expectLater(
        data.recordScore(record), throwsA(isA<GameDataException>()));
    expect(data.gameCount, 4);
    expect(data.getScore(_config()), 0);
    expect(notifications, 0);
    // The legacy string key can succeed before the separate count key fails.
    // Retry uses uncommitted memory, so the successful count becomes five.
    preferences.intSuccess = true;
    await data.recordScore(record);
    expect(data.gameCount, 5);
    expect(preferences.values[GameData.gameCountKey], 5);
    expect(data.getScore(_config()), 40);
    expect(notifications, 1);
    data.dispose();
  });

  test('failed first write and thrown errors do not poison subsequent saves',
      () async {
    final preferences = _Preferences();
    final data = GameData(preferences: preferences);
    await data.initialise();
    preferences.stringSuccess = false;
    await expectLater(data.recordScore(GameRecord.fromConfig(_config(), 30)),
        throwsA(isA<GameDataException>()));
    expect(data.gameCount, 0);
    expect(preferences.values[GameData.gameCountKey], isNull);
    preferences.stringSuccess = true;
    preferences.throwOnString = true;
    await expectLater(data.recordScore(GameRecord.fromConfig(_config(), 30)),
        throwsStateError);
    expect(data.gameCount, 0);
    preferences.throwOnString = false;
    await data.recordScore(GameRecord.fromConfig(_config(), 30));
    expect(data.gameCount, 1);
    data.dispose();
  });

  test('corrupt legacy data is reported and never overwritten by later save',
      () async {
    for (final invalid in <Object?>[
      'broken json',
      '{}x',
      '[]',
      '{"3":{}}',
      '{"0":{"5":{}}}',
      '{"0":{"0":{"0":30}}}',
      '{"0":{"0":{"16":30}}}',
      '{"0":{"0":{"1":31}}}',
      '{"0":{"0":{"1":52}}}',
      '{"0":{"0":{"1":"30"}}}',
      123,
    ]) {
      final preferences = _Preferences();
      preferences.values[GameData.dataKey] = invalid;
      final data = GameData(preferences: preferences);
      var notifications = 0;
      data.addListener(() => notifications++);
      await expectLater(data.initialise(), throwsA(isA<GameDataException>()));
      expect(data.loadError, isNotNull);
      await expectLater(data.recordScore(GameRecord.fromConfig(_config(), 30)),
          throwsA(isA<GameDataException>()));
      expect(preferences.values[GameData.dataKey], invalid);
      expect(preferences.operations.where((op) => op.startsWith('string:')),
          isEmpty);
      expect(notifications, 0);
      data.dispose();
    }
  });

  test('invalid game count and score inputs are rejected before writes',
      () async {
    for (final invalidCount in <Object?>[-1, '4', 1.5]) {
      final preferences = _Preferences();
      preferences.values[GameData.gameCountKey] = invalidCount;
      final data = GameData(preferences: preferences);
      await expectLater(data.initialise(), throwsA(isA<GameDataException>()));
      expect(preferences.values[GameData.gameCountKey], invalidCount);
      data.dispose();
    }
    final preferences = _Preferences();
    final data = GameData(preferences: preferences);
    for (final record in [
      const GameRecord(Hand.left, Difficulty.easy, 0, 30),
      const GameRecord(Hand.left, Difficulty.easy, 16, 30),
      const GameRecord(Hand.left, Difficulty.easy, 1, -2),
      const GameRecord(Hand.left, Difficulty.easy, 1, 31),
      const GameRecord(Hand.left, Difficulty.easy, 1, 52),
    ]) {
      await expectLater(data.recordScore(record), throwsFormatException);
    }
    expect(preferences.operations, isEmpty);
    data.dispose();
  });

  test('shared preferences retain the original nested-index JSON format',
      () async {
    SharedPreferences.setMockInitialValues({
      GameData.dataKey: '{"0":{"0":{"1":30}}}',
      GameData.gameCountKey: 3,
      'FIDGY_SESSION_ARCHIVE_V1': 'untouched-session-archive',
    });
    final data = GameData();
    await data.initialise();
    await data.recordScore(GameRecord.fromConfig(
        _config(hand: Hand.right, difficulty: Difficulty.normal, level: 3),
        50));
    final preferences = await SharedPreferences.getInstance();
    final encoded = jsonDecode(preferences.getString(GameData.dataKey)!) as Map;
    expect(encoded['0']['0']['1'], 30);
    expect(encoded['1']['1']['3'], 50);
    expect(encoded['0'].keys, containsAll(['0', '1', '2']));
    expect(encoded['1'].keys, containsAll(['0', '1', '2']));
    expect(preferences.getInt(GameData.gameCountKey), 4);
    expect(preferences.getString('FIDGY_SESSION_ARCHIVE_V1'),
        'untouched-session-archive');
    final restored = GameData();
    await restored.initialise();
    expect(
        restored.getScore(
            _config(hand: Hand.right, difficulty: Difficulty.normal, level: 3)),
        50);
    expect(restored.gameCount, 4);
    data.dispose();
    restored.dispose();
  });
}
