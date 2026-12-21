import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'session_record.dart';

/// Small injectable interface for ordered persistence and failure tests.
abstract class SessionStringStore {
  Future<String?> read(String key);
  Future<bool> write(String key, String value);
}

class SharedPreferencesSessionStringStore implements SessionStringStore {
  final Future<SharedPreferences> Function() _preferences;

  SharedPreferencesSessionStringStore({
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  @override
  Future<String?> read(String key) async =>
      (await _preferences()).getString(key);

  @override
  Future<bool> write(String key, String value) async =>
      (await _preferences()).setString(key, value);
}

class SessionStoreException implements Exception {
  final String message;
  SessionStoreException(this.message);
  @override
  String toString() => 'SessionStoreException: $message';
}

class SessionArchive {
  final List<SessionRecord> sessions;
  final int prunedSessionCount;
  final int maxSessions;
  final int maxEncodedBytes;

  SessionArchive({
    required List<SessionRecord> sessions,
    required this.prunedSessionCount,
    required this.maxSessions,
    required this.maxEncodedBytes,
  }) : sessions = List.unmodifiable(sessions);

  Map<String, Object?> toJson() => {
        'archiveSchemaVersion': 1,
        'source': SessionRecord.source,
        'retention': {
          'policy': 'retain newest saved sessions; prune oldest saved first',
          'maxSessions': maxSessions,
          'maxEncodedBytes': maxEncodedBytes,
          'prunedSessionCount': prunedSessionCount,
          'note': 'Local bounded archive; export before older records are pruned. '
              'A session exceeding the byte limit is rejected, never truncated.',
        },
        'sessions': sessions.map((session) => session.toJson()).toList(),
      };
}

/// A bounded local archive. It never writes the original DATA_KEY or GAME_COUNT.
/// Reads and writes are serialized within this instance. Use one shared instance
/// per app process; SharedPreferences is not a transactional multi-process store.
class SessionStore {
  static const storageKey = 'FIDGY_SESSION_ARCHIVE_V1';
  final SessionStringStore _backend;
  final int maxSessions;
  final int maxEncodedBytes;
  Future<void> _tail = Future<void>.value();

  SessionStore({
    required SessionStringStore backend,
    this.maxSessions = 100,
    this.maxEncodedBytes = 2 * 1024 * 1024,
  }) : _backend = backend {
    if (maxSessions < 1 || maxEncodedBytes < 512) {
      throw ArgumentError('Session archive limits are too small.');
    }
  }

  factory SessionStore.sharedPreferences({
    int maxSessions = 100,
    int maxEncodedBytes = 2 * 1024 * 1024,
  }) =>
      SessionStore(
        backend: SharedPreferencesSessionStringStore(),
        maxSessions: maxSessions,
        maxEncodedBytes: maxEncodedBytes,
      );

  Future<SessionArchive> load() => _enqueue(_load);

  Future<SessionArchive> save(SessionRecord record) => _enqueue(() async {
        final previous = await _load();
        final records = previous.sessions.toList();
        final duplicate = records.where((session) => session.id == record.id);
        if (duplicate.isNotEmpty) {
          if (jsonEncode(duplicate.single.toJson()) !=
              jsonEncode(record.toJson())) {
            throw SessionStoreException(
                'A different session already uses this ID.');
          }
          return previous; // A repeated terminal callback is harmless.
        }
        records.add(record);
        var pruned = previous.prunedSessionCount;
        SessionArchive archive() => SessionArchive(
              sessions: records,
              prunedSessionCount: pruned,
              maxSessions: maxSessions,
              maxEncodedBytes: maxEncodedBytes,
            );
        while (records.length > maxSessions) {
          records.removeAt(0);
          pruned++;
        }
        var encoded = jsonEncode(archive().toJson());
        while (utf8.encode(encoded).length > maxEncodedBytes &&
            records.length > 1) {
          records.removeAt(0);
          pruned++;
          encoded = jsonEncode(archive().toJson());
        }
        if (utf8.encode(encoded).length > maxEncodedBytes) {
          throw SessionStoreException(
              'This session exceeds local archive capacity. '
              'The existing archive was not changed.');
        }
        // No in-memory success state is published until persistence succeeds.
        if (!await _backend.write(storageKey, encoded)) {
          throw SessionStoreException(
              'Session could not be saved. Please retry.');
        }
        return archive();
      });

  Future<String> exportPrettyJson() => _enqueue(() async =>
      const JsonEncoder.withIndent('  ').convert((await _load()).toJson()));

  Future<SessionArchive> _load() async {
    final raw = await _backend.read(storageKey);
    if (raw == null) {
      return SessionArchive(
        sessions: [],
        prunedSessionCount: 0,
        maxSessions: maxSessions,
        maxEncodedBytes: maxEncodedBytes,
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> ||
          decoded['archiveSchemaVersion'] != 1 ||
          decoded['source'] != SessionRecord.source ||
          decoded['sessions'] is! List ||
          decoded['retention'] is! Map) {
        throw const FormatException('Unsupported session archive.');
      }
      final pruned = (decoded['retention'] as Map)['prunedSessionCount'];
      if (pruned is! int || pruned < 0) {
        throw const FormatException('Invalid archive retention metadata.');
      }
      final records =
          (decoded['sessions'] as List).map(SessionRecord.fromJson).toList();
      if (records.map((record) => record.id).toSet().length != records.length) {
        throw const FormatException('Duplicate session IDs in archive.');
      }
      return SessionArchive(
        sessions: records,
        prunedSessionCount: pruned,
        maxSessions: maxSessions,
        maxEncodedBytes: maxEncodedBytes,
      );
    } on FormatException {
      throw SessionStoreException('Stored session data is invalid or from an '
          'unsupported version. It has not been overwritten.');
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final operation = _tail.then((_) => action());
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }
}
