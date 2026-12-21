import 'dart:math';

import 'package:fidgy/application/domain/game_config.dart';
import 'package:fidgy/application/domain/game_data.dart';
import 'package:fidgy/application/domain/practice_layout_settings.dart';
import 'package:fidgy/application/domain/session_record.dart';
import 'package:fidgy/application/domain/session_store.dart';
import 'package:fidgy/application/ui/views/game_view.dart';
import 'package:fidgy/application/ui/views/session_history_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements SessionStringStore {
  String? value;
  int failuresRemaining = 0;
  int writes = 0;
  @override
  Future<String?> read(String key) async => value;
  @override
  Future<bool> write(String key, String value) async {
    writes++;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      return false;
    }
    this.value = value;
    return true;
  }
}

GameConfig _config() =>
    GameConfig(level: 1, hand: Hand.right, difficulty: Difficulty.easy);

Future<void> _open(WidgetTester tester, SessionStore store,
    {PracticeLayoutSettings? layoutSettings, bool begin = true}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
              builder: (context) => ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => GameView(_config(),
                              sessionStore: store,
                              layoutSettings: layoutSettings))),
                  child: const Text('Launch practice'))))));
  await tester.tap(find.text('Launch practice'));
  await tester.pumpAndSettle();
  if (begin) {
    await tester.tap(find.byKey(const Key('start-game')));
    await tester.pump();
  }
}

void main() {
  testWidgets(
      'maximum hits completes once and full geometry archive survives reload',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await GameData.i.initialise();
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    final settings = PracticeLayoutSettings()..practiceSize = 1.2;
    await _open(tester, store, layoutSettings: settings);
    final targets = Random(10);
    for (var hit = 0; hit < 25; hit++) {
      final target = Finger.values[targets.nextInt(Finger.values.length)];
      await tester
          .tapAt(tester.getCenter(find.byKey(Key('region-${target.name}'))));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expect(find.text('Practice level passed'), findsOneWidget);
    expect(backend.writes, 1);
    final fresh = SessionStore(backend: backend);
    final record = (await fresh.load()).sessions.single;
    expect(record.endReason, 'completed');
    expect(record.rawScore, 25);
    expect(record.configuration.practiceSize, 1.2);
    expect(record.configuration.layoutVersion, 'five-regions-adjustable-v3');
    expect(record.metrics.hitRate, 1);
    expect(record.events, hasLength(26));
    expect(record.metrics.spatialSampleCount, 25);
    expect(record.metrics.meanNormalizedSpatialError, closeTo(0, 1e-10));
    expect(await fresh.exportPrettyJson(),
        contains('renderedCanvasLogicalPixels'));
    expect(find.byKey(const Key('apply-practice-suggestion')), findsOneWidget);
    await tester.tap(find.byKey(const Key('apply-practice-suggestion')));
    await tester.pumpAndSettle();
    expect(find.text('Practice size: 120%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('circle boundaries and gaps match rendered geometry on either hand', () {
    for (final hand in Hand.values) {
      final layout = FingerCanvasLayout(const Size(1280, 650), hand);
      for (final finger in Finger.values) {
        final center = layout.center(finger);
        final radius = layout.diameter / 2;
        expect(layout.regionAt(center), finger);
        expect(layout.regionAt(center + Offset(radius - .01, 0)), finger);
        // A corner inside the bounding square is outside the visible circle.
        expect(
            layout.regionAt(center + Offset(radius * .9, radius * .9)), isNull);
        final geometry = layout.geometry(finger);
        expect(geometry.centerX, center.dx);
        expect(geometry.centerY, center.dy);
        expect(geometry.width, layout.diameter);
      }
      expect(layout.regionAt(const Offset(4, 4)), isNull);
    }
  });

  testWidgets('target and background touches saved; end control excluded',
      (tester) async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    await _open(tester, store);
    final first = Finger.values[Random(10).nextInt(Finger.values.length)];
    await tester
        .tapAt(tester.getCenter(find.byKey(Key('region-${first.name}'))));
    await tester.pump();
    final canvas = tester.getTopLeft(find.byKey(const Key('exercise-canvas')));
    await tester.tapAt(canvas + const Offset(4, 4));
    await tester.pump();
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    final archive = await store.load();
    expect(archive.sessions, hasLength(1));
    final record = archive.sessions.single;
    expect(record.endReason, 'abandoned');
    expect(record.metrics.totalTouches, 2);
    expect(record.metrics.correctTouches, 1);
    expect(record.metrics.openSpaceTouches, 1);
    expect(record.remainingLives, 4);
    expect(record.metrics.spatialSampleCount, 2);
    expect(record.events.first.geometry, isNotNull);
    expect(record.events.first.position, isNotNull);
    expect(find.byKey(const Key('session-saved')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'app interruption requires explicit resume and excludes target latency',
      (tester) async {
    final backend = _MemoryStore();
    final store = SessionStore(backend: backend);
    await _open(tester, store);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Session paused'), findsOneWidget);
    final first = Finger.values[Random(10).nextInt(Finger.values.length)];
    await tester
        .tapAt(tester.getCenter(find.byKey(Key('region-${first.name}'))));
    await tester.pump();
    await tester.tap(find.byKey(const Key('resume-overlay')));
    await tester.pump();
    await tester
        .tapAt(tester.getCenter(find.byKey(Key('region-${first.name}'))));
    await tester.pump();
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    final record = (await store.load()).sessions.single;
    expect(record.metrics.totalTouches, 1);
    expect(record.metrics.correctTouches, 1);
    expect(record.metrics.interruptionCount, 1);
    expect(record.metrics.validCorrectLatencySampleCount, 0);
    expect(
        record.events
            .where((event) => event.kind == 'touch')
            .single
            .timingValid,
        false);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed save is visible and retry creates only one session',
      (tester) async {
    final backend = _MemoryStore()..failuresRemaining = 1;
    final store = SessionStore(backend: backend);
    await _open(tester, store);
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session-save-error')), findsOneWidget);
    expect((await store.load()).sessions, isEmpty);
    expect(find.byKey(const Key('leave-unsaved')), findsOneWidget);
    await tester.tap(find.byKey(const Key('retry-save')));
    await tester.pumpAndSettle();
    expect((await store.load()).sessions, hasLength(1));
    expect(backend.writes, 2);
    expect(find.byKey(const Key('session-saved')), findsOneWidget);
    // A fresh view and store read the saved archive after the game is removed.
    await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: SessionHistoryView(store: SessionStore(backend: backend))));
    await tester.pumpAndSettle();
    expect(find.textContaining('ended early'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving an unsaved session requires explicit confirmation',
      (tester) async {
    final backend = _MemoryStore()..failuresRemaining = 10;
    final store = SessionStore(backend: backend);
    await _open(tester, store);
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leave-unsaved')));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Stay and retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session-save-error')), findsOneWidget);
    await tester.tap(find.byKey(const Key('leave-unsaved')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-leave-unsaved')));
    await tester.pumpAndSettle();
    expect(find.text('Launch practice'), findsOneWidget);
    expect((await store.load()).sessions, isEmpty);
    expect(backend.writes, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'ready marker drag saves positions, does not score, and running layout is fixed',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final backend = _MemoryStore(), settings = PracticeLayoutSettings();
    final store = SessionStore(backend: backend);
    await _open(tester, store, layoutSettings: settings, begin: false);
    await tester.tap(find.byKey(const Key('adjust-markers')));
    await tester.pumpAndSettle();
    final before = tester.getCenter(find.byKey(const Key('move-thumb')));
    await tester.drag(
        find.byKey(const Key('move-thumb')), const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(
        (tester.getCenter(find.byKey(const Key('move-thumb'))) - before)
            .distance,
        greaterThan(10));
    final restored = PracticeLayoutSettings();
    await restored.load();
    expect(restored.positionsForHand('right'), hasLength(5));
    expect(restored.positionsForHand('left'), isEmpty);
    expect(backend.writes, 0);
    expect(find.text('Hits 0/25'), findsOneWidget);
    await tester.tap(find.byKey(const Key('done-markers')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('start-game')));
    await tester.pump();
    expect(find.byKey(const Key('adjust-markers')), findsNothing);
    expect(find.byKey(const Key('move-thumb')), findsNothing);
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    final record = (await store.load()).sessions.single;
    expect(record.metrics.totalTouches, 0);
    expect(record.configuration.targetCenters, hasLength(5));
    expect(record.configuration.targetCenters['thumb']!.toJson(),
        restored.positionsForHand('right')['thumb']!.toJson());
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('overlapping markers visibly block begin until reset',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = SessionStore(backend: _MemoryStore());
    await _open(tester, store,
        layoutSettings: PracticeLayoutSettings(), begin: false);
    await tester.tap(find.byKey(const Key('adjust-markers')));
    await tester.pump();
    final from = tester.getCenter(find.byKey(const Key('move-thumb')));
    final to = tester.getCenter(find.byKey(const Key('move-pointing')));
    await tester.drag(find.byKey(const Key('move-thumb')), to - from);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('layout-invalid')), findsOneWidget);
    await tester.tap(find.byKey(const Key('done-markers')));
    await tester.pump();
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('start-game')))
            .onPressed,
        isNull);
    await tester.tap(find.byKey(const Key('adjust-markers')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('reset-markers')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('layout-invalid')), findsNothing);
    await tester.tap(find.byKey(const Key('done-markers')));
    await tester.pump();
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('start-game')))
            .onPressed,
        isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'viewport shrink that overlaps custom markers pauses and blocks resume',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = PracticeLayoutSettings()..practiceSize = 2;
    final layout =
        FingerCanvasLayout(const Size(1400, 760), Hand.right, practiceSize: 2);
    final centers = Map<String, SessionPoint>.of(layout.normalizedCenters)
      ..['middle'] = SessionPoint(.5, .25)
      ..['ring'] = SessionPoint(.66, .25);
    await settings.savePositions('right', centers);
    final store = SessionStore(backend: _MemoryStore());
    await _open(tester, store, layoutSettings: settings);
    expect(find.text('Session paused'), findsNothing);
    await tester.binding.setSurfaceSize(const Size(320, 900));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Session paused'), findsOneWidget);
    expect(find.byKey(const Key('resume-layout-invalid')), findsOneWidget);
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('resume-overlay')))
            .onPressed,
        isNull);
    await tester.tap(find.byKey(const Key('resume-overlay')),
        warnIfMissed: false);
    await tester.pump();
    expect(find.text('Session paused'), findsOneWidget);
    // A valid viewport can resume the unchanged task; no layout mutation is allowed while paused.
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('resume-layout-invalid')), findsNothing);
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('resume-overlay')))
            .onPressed,
        isNotNull);
    await tester.tap(find.byKey(const Key('resume-overlay')));
    await tester.pump();
    expect(find.text('Session paused'), findsNothing);
    await tester.tap(find.byKey(const Key('end-game')));
    await tester.pumpAndSettle();
    final record = (await store.load()).sessions.single;
    expect(record.metrics.totalTouches, 0);
    expect(record.metrics.interruptionCount, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
