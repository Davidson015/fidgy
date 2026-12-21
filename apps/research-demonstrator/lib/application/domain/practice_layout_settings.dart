import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'session_record.dart';

/// User-controlled screen layout preferences, not anatomical calibration.
class PracticeLayoutSettings {
  static const storageKey = 'FIDGY_PRACTICE_SIZE_V1';
  static const positionsKey = 'FIDGY_MARKER_POSITIONS_V1_';
  final Future<SharedPreferences> Function() _preferences;
  double practiceSize = 1;
  final Map<String, Map<String, SessionPoint>> _positions = {};
  PracticeLayoutSettings({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  Map<String, SessionPoint> positionsForHand(String hand) =>
      Map.of(_positions[hand] ?? {});
  Future<void> load() async {
    final prefs = await _preferences();
    final raw = prefs.get(storageKey);
    practiceSize = raw is num && _valid(raw.toDouble()) ? raw.toDouble() : 1;
    for (final hand in ['left', 'right']) {
      try {
        final raw = prefs.getString('$positionsKey$hand');
        _positions[hand] = raw == null ? {} : parseCenters(jsonDecode(raw));
      } catch (_) {
        _positions[hand] = {};
      }
    }
  }

  Future<void> save(double value) async {
    if (!_valid(value)) throw ArgumentError.value(value, 'practiceSize');
    if (!await (await _preferences()).setDouble(storageKey, value)) {
      throw StateError('The practice-size preference could not be saved.');
    }
    practiceSize = value;
  }

  Future<void> savePositions(
      String hand, Map<String, SessionPoint> positions) async {
    if (!['left', 'right'].contains(hand)) throw ArgumentError.value(hand);
    final validated =
        parseCenters(positions.map((k, v) => MapEntry(k, v.toJson())));
    if (!await (await _preferences()).setString('$positionsKey$hand',
        jsonEncode(validated.map((k, v) => MapEntry(k, v.toJson()))))) {
      throw StateError('Marker positions could not be saved.');
    }
    _positions[hand] = Map.of(validated);
  }

  static Map<String, SessionPoint> parseCenters(Object? raw) {
    if (raw is! Map) throw const FormatException('Invalid marker positions');
    if (raw.isEmpty) return {};
    const names = ['thumb', 'pointing', 'middle', 'ring', 'pinky'];
    if (raw.length != 5 || !names.every(raw.containsKey)) {
      throw const FormatException('Five named marker positions required');
    }
    return {for (final name in names) name: _point(raw[name])};
  }

  static SessionPoint _point(Object? raw) {
    final point = SessionPoint.fromJson(raw);
    if (point.x < 0 || point.x > 1 || point.y < 0 || point.y > 1) {
      throw const FormatException('Marker positions must be normalized');
    }
    return point;
  }

  static bool _valid(double value) =>
      value.isFinite && value >= .7 && value <= 2;
}
