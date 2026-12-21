import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../common/presentation/presentation.dart';
import 'game_config.dart';

/// Injectable legacy preferences adapter. Read raw values so malformed legacy
/// data can be reported without overwriting it.
abstract class GameDataPreferences {
  Future<Object?> read(String key);
  Future<bool> writeString(String key, String value);
  Future<bool> writeInt(String key, int value);
}

class SharedPreferencesGameDataPreferences implements GameDataPreferences {
  final Future<SharedPreferences> Function() _preferences;

  SharedPreferencesGameDataPreferences({
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  @override
  Future<Object?> read(String key) async => (await _preferences()).get(key);

  @override
  Future<bool> writeString(String key, String value) async =>
      (await _preferences()).setString(key, value);

  @override
  Future<bool> writeInt(String key, int value) async =>
      (await _preferences()).setInt(key, value);
}

class GameDataException implements Exception {
  final String message;
  GameDataException(this.message);
  @override
  String toString() => 'GameDataException: $message';
}

class GameData extends AppViewModel {
  GameData({GameDataPreferences? preferences})
      : _preferences = preferences ?? SharedPreferencesGameDataPreferences();

  static final i = GameData();
  static const dataKey = 'DATA_KEY';
  static const gameCountKey = 'GAME_COUNT';

  final GameDataPreferences _preferences;
  Future<void> _tail = Future<void>.value();
  bool _initialised = false;
  String? _loadError;
  int _gameCount = 0;
  Map<Hand, Map<Difficulty, Map<int, int>>> _data = _emptyData();

  int get gameCount => _gameCount;
  String? get loadError => _loadError;

  /// Await startup restoration before exposing restored scores to the UI.
  Future<void> initialise() => _enqueue(_load);

  Future<void> _load() async {
    _initialised = false;
    try {
      final rawCount = await _preferences.read(gameCountKey);
      final rawData = await _preferences.read(dataKey);
      if (rawCount != null && (rawCount is! int || rawCount < 0)) {
        throw const FormatException('Invalid legacy game count.');
      }
      if (rawData != null && rawData is! String) {
        throw const FormatException('Legacy scores must be a JSON string.');
      }
      final parsed =
          rawData == null ? _emptyData() : _parseData(rawData as String);
      _data = parsed;
      _gameCount = (rawCount as int?) ?? 0;
      _loadError = null;
      _initialised = true;
      setState();
    } on FormatException {
      _loadError = 'Existing saved scores are invalid. They have not been '
          'overwritten. Restore or inspect those scores before saving again.';
      throw GameDataException(_loadError!);
    }
  }

  int getUnlockedLevel(Difficulty difficulty, Hand hand) {
    final levels = _data[hand]![difficulty]!.keys;
    return levels.isEmpty ? 1 : min(15, levels.reduce(max) + 1);
  }

  /// Queued writes publish memory only when both legacy writes succeed. A retry
  /// cannot increment the in-memory count twice. These two old keys are not
  /// crash-atomic: termination between writes can leave score/count unequal.
  Future<void> recordScore(GameRecord record) => _enqueue(() async {
        _validateRecord(record);
        if (!_initialised) await _load();
        final candidate = _copyData(_data);
        final records = candidate[record.hand]![record.difficulty]!;
        final previous = records[record.level];
        if (previous == null || previous < record.score) {
          records[record.level] = record.score;
        }
        final nextCount = _gameCount + 1;
        if (!await _preferences.writeString(dataKey, _encodeData(candidate))) {
          throw GameDataException(
              'The best score could not be saved. Retry saving.');
        }
        if (!await _preferences.writeInt(gameCountKey, nextCount)) {
          throw GameDataException(
              'The score count could not be saved. Retry saving.');
        }
        _data = candidate;
        _gameCount = nextCount;
        setState();
      });

  int getScore(GameConfig config) =>
      _data[config.hand]![config.difficulty]![config.level] ?? 0;

  Future<void> _enqueue(Future<void> Function() action) {
    final operation = _tail.then((_) => action());
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  static Map<Hand, Map<Difficulty, Map<int, int>>> _emptyData() => {
        for (final hand in Hand.values)
          hand: {for (final difficulty in Difficulty.values) difficulty: {}},
      };

  static Map<Hand, Map<Difficulty, Map<int, int>>> _copyData(
          Map<Hand, Map<Difficulty, Map<int, int>>> source) =>
      {
        for (final hand in Hand.values)
          hand: {
            for (final difficulty in Difficulty.values)
              difficulty: Map<int, int>.from(source[hand]![difficulty]!),
          },
      };

  static Map<Hand, Map<Difficulty, Map<int, int>>> _parseData(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Legacy score data must be an object.');
    }
    final parsed = _emptyData();
    for (final handEntry in decoded.entries) {
      final handIndex = _index(handEntry.key, Hand.values.length);
      if (handEntry.value is! Map) {
        throw const FormatException('Invalid hand score map.');
      }
      final hand = Hand.values[handIndex];
      for (final difficultyEntry in (handEntry.value as Map).entries) {
        final difficultyIndex =
            _index(difficultyEntry.key, Difficulty.values.length);
        if (difficultyEntry.value is! Map) {
          throw const FormatException('Invalid difficulty score map.');
        }
        final difficulty = Difficulty.values[difficultyIndex];
        for (final scoreEntry in (difficultyEntry.value as Map).entries) {
          final level = _index(scoreEntry.key, 16);
          if (level < 1 || scoreEntry.value is! int) {
            throw const FormatException('Invalid legacy level or score.');
          }
          final record =
              GameRecord(hand, difficulty, level, scoreEntry.value as int);
          _validateRecord(record);
          parsed[hand]![difficulty]![level] = record.score;
        }
      }
    }
    return parsed;
  }

  static int _index(Object? raw, int upperBound) {
    if (raw is! String) {
      throw const FormatException('Score keys must be strings.');
    }
    final value = int.tryParse(raw);
    if (value == null ||
        raw != value.toString() ||
        value < 0 ||
        value >= upperBound) {
      throw const FormatException('Invalid legacy score key.');
    }
    return value;
  }

  static void _validateRecord(GameRecord record) {
    if (record.level < 1 || record.level > 15) {
      throw const FormatException('Score level must be between 1 and 15.');
    }
    final maxScore = (25 + (record.level - 1) * 3) * 2;
    if (record.score < 0 || record.score > maxScore || record.score.isOdd) {
      throw const FormatException('Invalid display score for this level.');
    }
  }

  static String _encodeData(Map<Hand, Map<Difficulty, Map<int, int>>> data) =>
      jsonEncode(data.map((hand, records) => MapEntry(
            hand.index.toString(),
            records.map((difficulty, levels) => MapEntry(
                  difficulty.index.toString(),
                  levels
                      .map((level, score) => MapEntry(level.toString(), score)),
                )),
          )));
}

/// Exact completed game identity, independent of mutable screen selections.
class GameRecord {
  final Hand hand;
  final Difficulty difficulty;
  final int level;
  final int score;

  const GameRecord(this.hand, this.difficulty, this.level, this.score);

  factory GameRecord.fromConfig(GameConfig config, int score) =>
      GameRecord(config.hand, config.difficulty, config.level, score);
}
