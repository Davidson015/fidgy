import 'dart:async';
import 'dart:convert';

import 'package:fidgy/application/domain/session_record.dart';
import 'package:fidgy/application/domain/session_recorder.dart';
import 'package:fidgy/application/domain/session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements SessionStringStore {
  final Map<String, String> values = {};
  bool succeed = true;
  bool throwOnWrite = false;
  Completer<void>? blockWrite;
  final List<String> operations = [];

  @override
  Future<String?> read(String key) async {
    operations.add('read');
    return values[key];
  }

  @override
  Future<bool> write(String key, String value) async {
    operations.add('write');
    await blockWrite?.future;
    if (throwOnWrite) throw StateError('injected disk failure');
    if (!succeed) return false;
    values[key] = value;
    return true;
  }
}

SessionRecord _record(String id) => SessionRecorder(
      id: id,
      configuration: SessionConfiguration(
          hand: 'left',
          difficulty: 'easy',
          level: 1,
          seed: 10,
          timeLimitMs: 360000,
          maximumHits: 25,
          passHits: 15,
          initialLives: 5),
      appVersion: 'test',
      sourceRevision: 'test',
      utcNow: () => DateTime.utc(2026, 10, 9),
      elapsedMs: () => 0,
    ).finish(
        endReason: 'abandoned',
        activeElapsedMs: 0,
        rawScore: 0,
        displayScore: 0,
        remainingLives: 5,
        passed: false);

void main() {
  test('concurrent saves and export wait for serialized successful writes',
      () async {
    final backend = _MemoryStore()..blockWrite = Completer<void>();
    final store = SessionStore(backend: backend);
    final first = store.save(_record('first'));
    final second = store.save(_record('second'));
    final exported = store.exportPrettyJson();
    await Future<void>.delayed(Duration.zero);
    expect(backend.operations, ['read', 'write']);
    backend.blockWrite!.complete();
    await first;
    await second;
    final json = jsonDecode(await exported) as Map;
    expect((json['sessions'] as List).map((session) => session['id']).toList(),
        ['first', 'second']);
    expect(backend.operations, ['read', 'write', 'read', 'write', 'read']);
    expect(await exported, contains('\n  "archiveSchemaVersion"'));
  });

  test('false write result preserves archive and queue recovers on retry',
      () async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    await store.save(_record('kept'));
    final previous = backend.values[SessionStore.storageKey];
    backend.succeed = false;
    await expectLater(
        store.save(_record('retry')), throwsA(isA<SessionStoreException>()));
    expect(backend.values[SessionStore.storageKey], previous);
    backend.succeed = true;
    await store.save(_record('retry'));
    expect((await store.load()).sessions.map((session) => session.id),
        ['kept', 'retry']);
  });

  test('thrown backend write error does not poison later operations', () async {
    final backend = _MemoryStore()..throwOnWrite = true;
    final store = SessionStore(backend: backend);
    await expectLater(store.save(_record('first')), throwsStateError);
    backend.throwOnWrite = false;
    await store.save(_record('second'));
    expect((await store.load()).sessions.single.id, 'second');
  });

  test('retention prunes oldest complete records and reports deletion count',
      () async {
    final store = SessionStore(backend: _MemoryStore(), maxSessions: 2);
    await store.save(_record('a'));
    await store.save(_record('b'));
    final archive = await store.save(_record('c'));
    expect(archive.sessions.map((session) => session.id), ['b', 'c']);
    expect(archive.prunedSessionCount, 1);
    expect((await store.load()).prunedSessionCount, 1);
  });

  test('duplicate terminal save is idempotent', () async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    final record = _record('same');
    await store.save(record);
    await store.save(record);
    expect((await store.load()).sessions, hasLength(1));
    expect(backend.operations.where((operation) => operation == 'write'),
        hasLength(1));
  });

  test('conflicting duplicate ID preserves the original session', () async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    await store.save(_record('same'));
    final modified = _record('same').toJson()..['sourceRevision'] = 'different';
    await expectLater(store.save(SessionRecord.fromJson(modified)),
        throwsA(isA<SessionStoreException>()));
    expect((await store.load()).sessions.single.sourceRevision, 'test');
  });

  test('encoded byte limit also prunes oldest complete sessions', () async {
    final measure = _MemoryStore();
    await SessionStore(backend: measure).save(_record('a'));
    final oneRecordBytes =
        utf8.encode(measure.values[SessionStore.storageKey]!).length;
    final backend = _MemoryStore();
    final store =
        SessionStore(backend: backend, maxEncodedBytes: oneRecordBytes + 32);
    await store.save(_record('a'));
    final result = await store.save(_record('b'));
    expect(result.sessions.single.id, 'b');
    expect(result.prunedSessionCount, 1);
    expect(utf8.encode(backend.values[SessionStore.storageKey]!).length,
        lessThanOrEqualTo(store.maxEncodedBytes));
  });

  test('malformed archive is never silently overwritten', () async {
    final backend = _MemoryStore();
    for (final invalid in [
      'broken json',
      '{}',
      '{"archiveSchemaVersion":2,"source":"Fidgy","sessions":[],"retention":{}}'
    ]) {
      backend.values[SessionStore.storageKey] = invalid;
      final store = SessionStore(backend: backend);
      await expectLater(
          store.save(_record('new')), throwsA(isA<SessionStoreException>()));
      expect(backend.values[SessionStore.storageKey], invalid);
    }
  });

  test('oversized single session is rejected without truncation or writes',
      () async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend, maxEncodedBytes: 512);
    await expectLater(store.save(_record('too-large')),
        throwsA(isA<SessionStoreException>()));
    expect(backend.values[SessionStore.storageKey], isNull);
    expect(
        backend.operations.where((operation) => operation == 'write'), isEmpty);
  });

  test('shared preferences archive coexists with existing score and win keys',
      () async {
    SharedPreferences.setMockInitialValues(
        {'DATA_KEY': 'original-score-data', 'GAME_COUNT': 12});
    final store = SessionStore.sharedPreferences();
    await store.save(_record('local-session'));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('DATA_KEY'), 'original-score-data');
    expect(preferences.getInt('GAME_COUNT'), 12);
    expect((await store.load()).sessions.single.id, 'local-session');
    final exported = jsonDecode(await store.exportPrettyJson()) as Map;
    expect(exported['source'], 'Fidgy');
    expect(exported['sessions'], hasLength(1));
  });
}
