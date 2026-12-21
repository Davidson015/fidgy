import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/game_clock.dart';
import '../../domain/game_config.dart';
import '../../domain/game_controller.dart';
import '../../domain/general_manager.dart';
import '../../domain/practice_adaptation.dart';
import '../../domain/practice_layout_settings.dart';
import '../../domain/session_record.dart';
import '../../domain/session_recorder.dart';
import '../../domain/session_store.dart';
import 'session_history_view.dart';

/// An instrumented practice task. Finger names identify screen regions only.
class GameView extends StatefulWidget {
  const GameView(this.config,
      {super.key,
      this.sessionStore,
      this.clock,
      this.layoutSettings,
      this.initialPracticeSize,
      this.initialTargetCenters});
  final GameConfig config;
  final SessionStore? sessionStore;
  final GameClock? clock;
  final PracticeLayoutSettings? layoutSettings;
  final double? initialPracticeSize;
  final Map<String, SessionPoint>? initialTargetCenters;

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> with WidgetsBindingObserver {
  late final GameController _game;
  SessionRecorder? _recorder;
  late final PracticeLayoutSettings _layoutSettings;
  late double _practiceSize;
  late Map<String, SessionPoint> _positions;
  bool _adjustingLayout = false;
  String? _practiceSizeError;
  late final SessionStore _store;
  SessionRecord? _record;
  String? _saveError;
  String? _recordError;
  String? _bestScoreError;
  bool _saving = false;
  bool _saved = false;
  bool _disposing = false;
  bool _layoutPausePending = false;
  bool _navigatingAway = false;
  Size? _canvasSize;
  SessionPoint? _touchPosition;
  TargetGeometry? _touchGeometry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store = widget.sessionStore ?? GeneralManager.i.sessionStore;
    final config = widget.config;
    _layoutSettings =
        widget.layoutSettings ?? GeneralManager.i.practiceLayoutSettings;
    _practiceSize = widget.initialPracticeSize ?? _layoutSettings.practiceSize;
    _positions = Map.of(widget.initialTargetCenters ??
        _layoutSettings.positionsForHand(config.hand.name));
    _game = GameController(
      config,
      clock: widget.clock,
      onTouch: _recordTouch,
      onOutcome: _recordOutcome,
      onExit: () {},
    )..addListener(_update);
  }

  SessionRecorder _sessionRecorder() => _recorder ??= SessionRecorder(
        configuration: SessionConfiguration(
          hand: widget.config.hand.name,
          difficulty: widget.config.difficulty.name,
          level: widget.config.level,
          seed: widget.config.randomnessSeed,
          timeLimitMs: widget.config.difficulty.gameTime.inMilliseconds,
          maximumHits: widget.config.maximumScore,
          passHits: widget.config.passMark,
          initialLives: widget.config.maxFailureAllowed,
          taskMode: 'practice',
          layoutVersion: 'five-regions-adjustable-v3',
          targetCenters: _currentLayout().normalizedCenters,
          practiceSize: _practiceSize,
        ),
        appVersion: '0.2.4+9',
        sourceRevision: '235d034+fidgy-resume-guard-20261013',
      );

  void _changePracticeSize(double value) {
    if (_game.status != GameStatus.ready) return;
    setState(() {
      _practiceSize = double.parse(value.toStringAsFixed(2));
      _practiceSizeError = null;
    });
  }

  Future<void> _savePracticeSize(double value) async {
    try {
      await _layoutSettings.save(_practiceSize);
    } catch (_) {
      if (mounted) {
        setState(() {
          _practiceSizeError =
              'Size changed for this session; the preference could not be saved.';
        });
      }
    }
  }

  FingerCanvasLayout _currentLayout() => FingerCanvasLayout(
      _canvasSize ?? const Size(540, 360), widget.config.hand,
      practiceSize: _practiceSize, targetCenters: _positions);
  Future<void> _savePositions() async {
    try {
      await _layoutSettings.savePositions(widget.config.hand.name, _positions);
    } catch (_) {
      if (mounted) {
        setState(() => _practiceSizeError =
            'Positions changed for this session; the preference could not be saved.');
      }
    }
  }

  void _moveMarker(Finger finger, Offset delta, FingerCanvasLayout layout) {
    if (_game.status != GameStatus.ready) return;
    final point = layout.center(finger) + delta;
    final origin = Offset((layout.size.width - layout.practiceWidth) / 2,
        (layout.size.height - layout.practiceHeight) / 2);
    final rx = layout.diameter / 2 / layout.practiceWidth,
        ry = layout.diameter / 2 / layout.practiceHeight;
    final centers = Map<String, SessionPoint>.of(layout.normalizedCenters);
    centers[finger.name] = SessionPoint(
        ((point.dx - origin.dx) / layout.practiceWidth).clamp(rx, 1 - rx),
        ((point.dy - origin.dy) / layout.practiceHeight).clamp(ry, 1 - ry));
    setState(() {
      _positions = centers;
      _practiceSizeError = null;
    });
  }

  List<Widget> _layoutAdjustment(FingerCanvasLayout layout) => [
        for (final finger in Finger.values)
          Positioned(
            left: layout.center(finger).dx - layout.diameter / 2,
            top: layout.center(finger).dy - layout.diameter / 2,
            width: layout.diameter,
            height: layout.diameter,
            child: GestureDetector(
                key: Key('move-${finger.name}'),
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (event) =>
                    _moveMarker(finger, event.delta, layout),
                onPanEnd: (_) => _savePositions(),
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: layout.isValid
                            ? const Color(0xFFDDEEF8)
                            : const Color(0xFFFFCDD2),
                        border: Border.all(color: Colors.blueGrey, width: 2)),
                    child: Center(
                        child: Text(finger.name,
                            style: const TextStyle(fontSize: 12))))),
          ),
        Positioned(
            top: 8,
            left: 12,
            right: 12,
            child: ColoredBox(
                color: Colors.white.withOpacity(.95),
                child: Column(children: [
                  const Text(
                      'Drag each marker to a comfortable screen position. This is not hand measurement.'),
                  Text('Practice size: ${(_practiceSize * 100).round()}%'),
                  SizedBox(
                      width: 340,
                      child: Slider(
                          value: _practiceSize,
                          min: .7,
                          max: 2,
                          divisions: 13,
                          onChanged: _changePracticeSize,
                          onChangeEnd: _savePracticeSize))
                ]))),
        Positioned(
            bottom: 8,
            left: 12,
            right: 12,
            child: ColoredBox(
                color: Colors.white.withOpacity(.95),
                child: Column(children: [
                  if (!layout.isValid)
                    const Text('Separate overlapping markers before beginning.',
                        key: Key('layout-invalid')),
                  if (_practiceSizeError != null) Text(_practiceSizeError!),
                  Wrap(spacing: 12, children: [
                    OutlinedButton(
                        key: const Key('reset-markers'),
                        onPressed: () {
                          setState(() => _positions = {});
                          _savePositions();
                        },
                        child: const Text('Reset positions')),
                    ElevatedButton(
                        key: const Key('done-markers'),
                        onPressed: () =>
                            setState(() => _adjustingLayout = false),
                        child: const Text('Done adjusting'))
                  ])
                ]))),
      ];

  void _update() {
    if (mounted && !_disposing) setState(() {});
  }

  void _start() {
    if (!_currentLayout().isValid) return;
    // Start wall time before active time, so it also includes interruptions.
    _sessionRecorder().start();
    _game.startPlaying();
  }

  void _pause(String detail) {
    if (_game.status != GameStatus.running) return;
    _game.pausePlaying();
    if (_game.status == GameStatus.paused) {
      _sessionRecorder().pause(
          activeElapsedMs: _game.clock.elapsed.inMilliseconds,
          targetSequence: _game.currentRawScore,
          detail: detail);
    }
  }

  void _resume() {
    if (_game.status != GameStatus.paused || !_currentLayout().isValid) return;
    _sessionRecorder().resume(
        activeElapsedMs: _game.clock.elapsed.inMilliseconds,
        detail: 'userResumed');
    _game.resumePlaying();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause('app${state.name}');
    // Returning to the app intentionally leaves the task paused.
  }

  void _recordTouch(GameTouchEvent event) {
    _sessionRecorder().recordTouch(
      targetSequence: event.correct ? event.scoreAfter - 1 : event.scoreAfter,
      targetRegionId: event.expectedFinger.name,
      touchedRegionId: event.finger?.name,
      activeElapsedMs: event.activeElapsed.inMilliseconds,
      responseLatencyMs: event.targetElapsed.inMilliseconds,
      targetInterrupted: event.targetInterrupted,
      geometry: _touchGeometry,
      position: _touchPosition,
    );
  }

  void _recordOutcome(GameOutcome outcome) {
    if (_record != null || _recordError != null) return;
    try {
      _record = _sessionRecorder().finish(
        endReason: outcome.reason.name,
        activeElapsedMs: outcome.activeElapsed.inMilliseconds,
        rawScore: outcome.rawScore,
        displayScore: outcome.displayScore,
        remainingLives: outcome.remainingLives,
        passed: outcome.passed,
      );
      if (outcome.passed) _saveBestScore(outcome.displayScore);
      _save();
    } catch (error) {
      _recordError = 'The session could not be finalized: $error';
    }
    _update();
  }

  Future<void> _saveBestScore(int score) async {
    try {
      await GeneralManager.i.gameWonForConfig(widget.config, score);
    } catch (error) {
      _bestScoreError = 'Best score could not be updated: $error';
      _update();
    }
  }

  Future<void> _save() async {
    final record = _record;
    if (record == null || _saving || _saved) return;
    _saving = true;
    _saveError = null;
    _update();
    try {
      await _store.save(record);
      _saved = true;
    } catch (error) {
      _saveError = '$error';
    } finally {
      _saving = false;
      _update();
    }
  }

  Future<bool> _onBack() async {
    if (_navigatingAway || _saved) return true;
    if (_game.status != GameStatus.finished) _game.leave();
    // Show the terminal result and save status before allowing another pop.
    return false;
  }

  void _returnHome() {
    if (!_saved) return;
    _navigatingAway = true;
    GeneralManager.i.goHome();
  }

  void _startNew(GameConfig config) {
    if (!_saved) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => GameView(config,
          sessionStore: _store,
          layoutSettings: _layoutSettings,
          initialPracticeSize: _practiceSize,
          initialTargetCenters: _positions),
      settings: const RouteSettings(name: 'GameView'),
    ));
  }

  Future<void> _copyRecord() async {
    if (_record == null) return;
    final encoded =
        const JsonEncoder.withIndent('  ').convert(_record!.toJson());
    await Clipboard.setData(ClipboardData(text: encoded));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Session JSON copied.')));
  }

  Future<void> _leaveWithoutSaving() async {
    final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('Leave without saving?'),
              content: const Text('This session is not in your device history. '
                  'Leaving will discard the unsaved record unless you have copied its '
                  'JSON elsewhere. You can cancel and retry saving.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Stay and retry')),
                TextButton(
                    key: const Key('confirm-leave-unsaved'),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Leave without saving')),
              ],
            ));
    if (leave == true && mounted) {
      _navigatingAway = true;
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    _game.removeListener(_update);
    // Unexpected route removal still records abandonment exactly once.
    _game.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _game.outcome;
    return PopScope(
      canPop: _navigatingAway || _saved,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
              key: const Key('game-back'),
              tooltip: 'End session and return',
              icon: const Icon(Icons.arrow_back),
              onPressed: () async {
                if (await _onBack() && context.mounted) {
                  Navigator.of(context).pop();
                }
              }),
          title: Text(
              'Practice · ${widget.config.hand.description} · '
              '${widget.config.difficulty.name} · Level ${widget.config.level}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          actions: [
            if (_game.status == GameStatus.running)
              _taskAction(const Key('pause-game'), () => _pause('userPaused'),
                  Icons.pause, 'Pause'),
            if (_game.status == GameStatus.paused)
              _taskAction(
                  const Key('resume-game'),
                  _currentLayout().isValid ? _resume : null,
                  Icons.play_arrow,
                  'Resume'),
            if (_game.status != GameStatus.finished)
              _taskAction(const Key('end-game'), _game.leave,
                  Icons.stop_circle_outlined, 'End session'),
          ],
        ),
        body: SafeArea(
            child: outcome != null
                ? _result(outcome)
                : Column(
                    children: [
                      Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          child: Wrap(
                              spacing: 24,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                    'Hits ${_game.currentRawScore}/${_game.maxScore}',
                                    key: const Key('game-hits')),
                                Text('Pass mark ${_game.firstStarScore} hits'),
                                Text(
                                    'Lives ${_game.remainingLives}/${_game.numberOfLives}'),
                                ValueListenableBuilder<String>(
                                    valueListenable: _game.clock,
                                    builder: (_, time, __) =>
                                        Text('Active time left $time')),
                              ])),
                      const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          child: Text(
                              'Touch the blue circle. Labels name screen regions; '
                              'the app does not verify which finger you use.')),
                      Expanded(child: _canvas()),
                    ],
                  )),
      ),
    );
  }

  Widget _taskAction(
          Key key, VoidCallback? action, IconData icon, String label) =>
      Semantics(
          label: label,
          button: true,
          enabled: action != null,
          onTap: action,
          child: ExcludeSemantics(
              child: IconButton(
                  key: key,
                  onPressed: action,
                  icon: Icon(icon),
                  tooltip: label)));

  Widget _canvas() => LayoutBuilder(builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (_canvasSize != null &&
            _canvasSize != size &&
            _game.status == GameStatus.running &&
            !_layoutPausePending) {
          _layoutPausePending = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _layoutPausePending = false;
            if (mounted) _pause('viewportChanged');
          });
        }
        _canvasSize = size;
        final layout = FingerCanvasLayout(size, widget.config.hand,
            practiceSize: _practiceSize, targetCenters: _positions);
        return Stack(children: [
          Positioned.fill(
              child: Listener(
            key: const Key('exercise-canvas'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (_game.status != GameStatus.running || _layoutPausePending) {
                return;
              }
              final target = _game.fingerToTap;
              if (target == null) return;
              _touchPosition =
                  SessionPoint(event.localPosition.dx, event.localPosition.dy);
              _touchGeometry = layout.geometry(target);
              final finger = layout.regionAt(event.localPosition);
              if (finger == null) {
                _game.touchOpenSpace();
              } else {
                _game.touchFinger(finger);
              }
              _touchPosition = null;
              _touchGeometry = null;
            },
            child: ColoredBox(
                color: const Color(0xFFFAFAFA),
                child: IgnorePointer(
                    child: Stack(children: [
                  if (!_adjustingLayout)
                    for (final finger in Finger.values)
                      ..._region(layout, finger)
                ]))),
          )),
          if (_game.status == GameStatus.ready && _adjustingLayout)
            ..._layoutAdjustment(layout),
          if (_game.status != GameStatus.running && !_adjustingLayout)
            Positioned.fill(
                child: ColoredBox(
                    color: Colors.white.withOpacity(.94),
                    child: Center(
                        child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                      _game.status == GameStatus.ready
                                          ? 'Ready for practice?'
                                          : 'Session paused',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall),
                                  const SizedBox(height: 12),
                                  Text(
                                      _game.status == GameStatus.ready
                                          ? 'Touch events are stored locally on this device. '
                                              'This practice task is not a clinical assessment.'
                                          : 'Paused time is excluded. The current target is marked interrupted '
                                              'and excluded from latency averages.',
                                      textAlign: TextAlign.center),
                                  if (_game.status == GameStatus.paused &&
                                      !layout.isValid)
                                    const Text(
                                        'Current screen size makes these markers overlap or fall outside the screen. End this session, then start again and adjust or reset positions.',
                                        key: Key('resume-layout-invalid'),
                                        textAlign: TextAlign.center),
                                  if (_game.status == GameStatus.ready) ...[
                                    const SizedBox(height: 16),
                                    Text(
                                        'Practice size: ${(_practiceSize * 100).round()}%',
                                        key: const Key('practice-size-value')),
                                    const Text(
                                        'Adjust marker spread before starting. '
                                        'This is a usability preference, not hand measurement.'),
                                    SizedBox(
                                        width: 340,
                                        child: Slider(
                                            key: const Key(
                                                'practice-size-slider'),
                                            value: _practiceSize,
                                            min: .7,
                                            max: 2,
                                            divisions: 13,
                                            label:
                                                '${(_practiceSize * 100).round()}%',
                                            onChanged: _changePracticeSize,
                                            onChangeEnd: _savePracticeSize)),
                                    const Text(
                                        'Smaller spread  •  Larger spread'),
                                    OutlinedButton(
                                        key: const Key('adjust-markers'),
                                        onPressed: () => setState(
                                            () => _adjustingLayout = true),
                                        child: const Text(
                                            'Adjust individual markers')),
                                    if (!layout.isValid)
                                      const Text(
                                          'Markers overlap or are outside the practice area. Adjust or reset before beginning.',
                                          key: Key('layout-invalid')),
                                    if (_practiceSizeError != null)
                                      Text(_practiceSizeError!),
                                  ],
                                  const SizedBox(height: 16),
                                  ElevatedButton.icon(
                                      key: Key(_game.status == GameStatus.ready
                                          ? 'start-game'
                                          : 'resume-overlay'),
                                      onPressed: _game.status ==
                                              GameStatus.ready
                                          ? (layout.isValid ? _start : null)
                                          : (layout.isValid ? _resume : null),
                                      icon: const Icon(Icons.play_arrow),
                                      label: Text(
                                          _game.status == GameStatus.ready
                                              ? 'Begin practice'
                                              : 'Resume practice')),
                                ]))))),
        ]);
      });

  List<Widget> _region(FingerCanvasLayout layout, Finger finger) {
    final center = layout.center(finger);
    final radius = layout.diameter / 2;
    final active = finger == _game.fingerToTap;
    return [
      Positioned(
          left: center.dx - radius,
          top: center.dy - radius,
          width: layout.diameter,
          height: layout.diameter,
          child: Semantics(
              label:
                  '${finger.name} screen region${active ? ', active target' : ''}',
              child: Container(
                  key: Key('region-${finger.name}'),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active
                          ? const Color(0xFF199EDD)
                          : const Color(0xFFD4D4D4),
                      border: Border.all(color: Colors.black87, width: 2)),
                  alignment: Alignment.center,
                  child: active
                      ? const Icon(Icons.touch_app, color: Colors.black87)
                      : null))),
      Positioned(
          left: center.dx - radius - 6,
          top: center.dy + radius + 4,
          width: layout.diameter + 12,
          child: Text(finger.name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: Colors.black87))),
    ];
  }

  Widget _recommendation(SessionRecord record) {
    final recommendation = PracticeRecommendation.forSession(record);
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Optional practice suggestion'),
              const SizedBox(height: 8),
              Text(recommendation.explanation),
              const SizedBox(height: 8),
              const Text('Rule practice-progression-v1: game settings only. '
                  'These thresholds are prototype assumptions and have not been '
                  'clinically validated. Nothing changes until you choose.'),
              if (recommendation.changesSettings)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: OutlinedButton(
                        key: const Key('apply-practice-suggestion'),
                        onPressed: _saved
                            ? () => _startNew(recommendation.next)
                            : null,
                        child: const Text('Try suggested settings'))),
            ])));
  }

  Widget _result(GameOutcome outcome) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                          outcome.reason == GameEndReason.abandoned
                              ? 'Session ended early'
                              : outcome.passed
                                  ? 'Practice level passed'
                                  : 'Practice level not passed',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      Text('End: ${sessionEndLabel(outcome.reason.name)} · '
                          'Score ${outcome.displayScore} · ${outcome.rawScore} correct hits · '
                          '${outcome.remainingLives} lives left'),
                      const SizedBox(height: 12),
                      if (_record != null) ...[
                        SessionMetricsPanel(record: _record!),
                        const SizedBox(height: 16),
                        _recommendation(_record!),
                      ],
                      if (_recordError != null)
                        Text(_recordError!,
                            style: const TextStyle(color: Colors.red)),
                      if (_saving)
                        const Padding(
                            padding: EdgeInsets.all(16),
                            child: Row(children: [
                              SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                              SizedBox(width: 12),
                              Text('Saving session locally…')
                            ])),
                      if (_saved)
                        const Text('Session saved on this device.',
                            key: Key('session-saved')),
                      if (_saveError != null) ...[
                        Text('Session not saved: $_saveError',
                            key: const Key('session-save-error'),
                            style: const TextStyle(color: Colors.red)),
                        const Text(
                            'Retry before leaving, or copy the session JSON to preserve this record.'),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: ElevatedButton.icon(
                                key: const Key('retry-save'),
                                onPressed: _save,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry save'))),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                                key: const Key('leave-unsaved'),
                                onPressed: _leaveWithoutSaving,
                                child: const Text('Leave without saving'))),
                      ],
                      if (_bestScoreError != null)
                        Text(_bestScoreError!,
                            style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 16),
                      Wrap(spacing: 12, runSpacing: 8, children: [
                        if (_record != null)
                          OutlinedButton.icon(
                              onPressed: _copyRecord,
                              icon: const Icon(Icons.copy),
                              label: const Text('Copy session JSON')),
                        ElevatedButton(
                            onPressed:
                                _saved ? () => _startNew(widget.config) : null,
                            child: const Text('Practice again')),
                        if (outcome.passed && widget.config.level < 15)
                          ElevatedButton(
                              onPressed: _saved
                                  ? () => _startNew(GameConfig(
                                      level: widget.config.level + 1,
                                      hand: widget.config.hand,
                                      difficulty: widget.config.difficulty))
                                  : null,
                              child: const Text('Next level')),
                        OutlinedButton(
                            onPressed: _saved
                                ? () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                        builder: (_) =>
                                            SessionHistoryView(store: _store)))
                                : null,
                            child: const Text('Session history')),
                        OutlinedButton(
                            onPressed: _saved ? _returnHome : null,
                            child: const Text('Home')),
                      ]),
                    ]))),
      );
}

/// Visible circles and pointer classification share these exact bounds.
/// Coordinates are logical pixels in the exercise canvas, not physical units.
class FingerCanvasLayout {
  FingerCanvasLayout(this.size, this.hand,
      {this.practiceSize = 1, Map<String, SessionPoint>? targetCenters})
      : targetCenters = Map.unmodifiable(targetCenters ?? {}),
        practiceWidth =
            math.min(540 * practiceSize, math.max(1, size.width - 32)),
        practiceHeight =
            math.min(360 * practiceSize, math.max(1, size.height - 64)) {
    if (!practiceSize.isFinite || practiceSize < .7 || practiceSize > 2) {
      throw ArgumentError.value(practiceSize, 'practiceSize');
    }
    diameter = math.max(
        math.min(44, math.min(practiceWidth * .19, practiceHeight * .45)),
        math.min(84 * practiceSize,
            math.min(practiceWidth * .145, practiceHeight * .27)));
  }
  final Size size;
  final Hand hand;
  final double practiceSize;
  final Map<String, SessionPoint> targetCenters;
  final double practiceWidth;
  final double practiceHeight;
  late final double diameter;

  Map<String, SessionPoint> get normalizedCenters => {
        for (final finger in Finger.values)
          finger.name: targetCenters[finger.name] ??
              SessionPoint(
                  hand == Hand.right
                      ? [.12, .31, .50, .69, .88][finger.index]
                      : 1 - [.12, .31, .50, .69, .88][finger.index],
                  [.70, .37, .25, .33, .47][finger.index])
      };
  Offset center(Finger finger) {
    final p = normalizedCenters[finger.name]!;
    return Offset((size.width - practiceWidth) / 2 + practiceWidth * p.x,
        (size.height - practiceHeight) / 2 + practiceHeight * p.y);
  }

  bool get isValid {
    for (final finger in Finger.values) {
      final p = center(finger), r = diameter / 2;
      if (!p.dx.isFinite ||
          !p.dy.isFinite ||
          p.dx - r < 0 ||
          p.dy - r < 0 ||
          p.dx + r > size.width ||
          p.dy + r > size.height) return false;
      for (final other in Finger.values.where((f) => f.index > finger.index)) {
        if ((p - center(other)).distance < diameter + 4) return false;
      }
    }
    return true;
  }

  Finger? regionAt(Offset point) {
    for (final finger in Finger.values) {
      if ((point - center(finger)).distance <= diameter / 2) return finger;
    }
    return null;
  }

  TargetGeometry geometry(Finger finger) {
    final target = center(finger);
    return TargetGeometry(
        centerX: target.dx,
        centerY: target.dy,
        width: diameter,
        height: diameter,
        viewportWidth: size.width,
        viewportHeight: size.height);
  }
}
