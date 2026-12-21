import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/general_manager.dart';
import '../../domain/practice_adaptation.dart';
import '../../domain/session_record.dart';
import '../../domain/session_store.dart';

class SessionHistoryView extends StatefulWidget {
  const SessionHistoryView({super.key, this.store});
  final SessionStore? store;

  @override
  State<SessionHistoryView> createState() => _SessionHistoryViewState();
}

class _SessionHistoryViewState extends State<SessionHistoryView> {
  late final SessionStore _store;
  SessionArchive? _archive;
  String? _error;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? GeneralManager.i.sessionStore;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final archive = await _store.load();
      if (!mounted) return;
      setState(() {
        _archive = archive;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
    });
    try {
      final json = await _store.exportPrettyJson();
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('Session archive JSON'),
                content: SizedBox(
                    width: 760,
                    child: SingleChildScrollView(
                        child: SelectableText(json,
                            style: const TextStyle(fontSize: 13)))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Close')),
                  ElevatedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: json));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Session archive JSON copied.')));
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy JSON')),
                ],
              ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export sessions: $error')));
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final archive = _archive;
    return Scaffold(
      appBar: AppBar(title: const Text('Session history'), actions: [
        IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'Reload saved sessions',
            icon: const Icon(Icons.refresh)),
        TextButton.icon(
            onPressed:
                _loading || _error != null || _exporting ? null : _export,
            icon: const Icon(Icons.code),
            label: Text(_exporting ? 'Preparing…' : 'Export JSON')),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('Could not load sessions: $_error',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(
                            onPressed: _load, child: const Text('Retry load')),
                      ])))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  const Text(
                      'Saved locally on this device. These are practice-task '
                      'measures, not clinical severity or recovery scores.'),
                  const SizedBox(height: 8),
                  if (archive != null)
                    Text('Retention: newest ${archive.maxSessions} sessions '
                        'within ${archive.maxEncodedBytes ~/ 1024} KiB. '
                        '${archive.prunedSessionCount} older sessions removed. '
                        'Export records you want to keep.'),
                  const SizedBox(height: 16),
                  if (archive == null || archive.sessions.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                            'No sessions saved yet. Begin a practice task from Home.',
                            key: Key('empty-session-history'))),
                  if (archive != null)
                    for (final group
                        in ComparableSessionGroup.fromRecords(archive.sessions))
                      _comparison(group),
                  if (archive != null)
                    for (final record in archive.sessions.reversed)
                      Card(
                          child: ExpansionTile(
                        key: Key('session-${record.id}'),
                        title: Text('${record.configuration.hand} hand · '
                            '${record.configuration.difficulty} · Level ${record.configuration.level}'),
                        subtitle: Text(
                            '${_date(record.startedAtUtc.toLocal())} · '
                            '${sessionEndLabel(record.endReason)} · '
                            '${record.passed ? 'passed' : 'not passed'} · Score ${record.displayScore}'),
                        childrenPadding: const EdgeInsets.all(16),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SessionMetricsPanel(record: record),
                          const SizedBox(height: 8),
                          SelectableText('Session ID ${record.id}\n'
                              'App ${record.appVersion}\nSource ${record.sourceRevision}\n'
                              'Layout ${record.configuration.layoutVersion}\n'
                              'Practice size ${(record.configuration.practiceSize * 100).round()}% (usability preference)\n'
                              'Seed ${record.configuration.seed} · '
                              'Task mode ${record.configuration.taskMode}'),
                        ],
                      )),
                ]),
    );
  }
}

Widget _comparison(ComparableSessionGroup group) {
  final first = group.sessions.first;
  final last = group.sessions.last;
  final firstRate = first.metrics.hitRate;
  final lastRate = last.metrics.hitRate;
  final change = firstRate == null || lastRate == null
      ? null
      : (lastRate - firstRate) * 100;
  return Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Same-settings history: ${last.configuration.hand} · '
                '${last.configuration.difficulty} · level ${last.configuration.level}'),
            Text('${group.sessions.length} finished tasks with matching task, '
                'app version and canvas settings'),
            Text(
                'Hit rate first ${firstRate == null ? 'N/A' : (firstRate * 100).toStringAsFixed(1)}% '
                '→ latest ${lastRate == null ? 'N/A' : (lastRate * 100).toStringAsFixed(1)}% '
                '(${change == null ? 'N/A' : change.toStringAsFixed(1)} percentage points)'),
            Text('Mean uninterrupted correct latency first '
                '${first.metrics.meanCorrectResponseLatencyMs?.toStringAsFixed(0) ?? 'N/A'} ms '
                '→ latest ${last.metrics.meanCorrectResponseLatencyMs?.toStringAsFixed(0) ?? 'N/A'} ms'),
            const Text(
                'Descriptive gameplay history. This does not establish clinical '
                'change; posture, assistance, fatigue and actual finger use are unverified.'),
          ])));
}

class SessionMetricsPanel extends StatelessWidget {
  const SessionMetricsPanel({super.key, required this.record});
  final SessionRecord record;

  @override
  Widget build(BuildContext context) {
    final metrics = record.metrics;
    final rate = metrics.hitRate;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          'Active time ${(record.activeElapsedMs / 1000).toStringAsFixed(1)} s · '
          'Wall time ${(record.elapsedMs / 1000).toStringAsFixed(1)} s · '
          '${metrics.interruptionCount} interruptions'),
      const SizedBox(height: 8),
      Text(
          'Touches ${metrics.totalTouches} · Correct ${metrics.correctTouches} · '
          'Wrong region ${metrics.wrongRegionTouches} · Background ${metrics.openSpaceTouches}'),
      Text(
          'Hit rate ${rate == null ? 'N/A (no touches)' : '${(rate * 100).toStringAsFixed(1)}%'} '
          '(correct / all touches)'),
      Text('Mean correct target latency '
          '${metrics.meanCorrectResponseLatencyMs?.toStringAsFixed(0) ?? 'N/A'} ms '
          '(${metrics.validCorrectLatencySampleCount} uninterrupted correct samples)'),
      Text('Mean normalized spatial error '
          '${metrics.meanNormalizedSpatialError?.toStringAsFixed(3) ?? 'N/A'} '
          '(${metrics.spatialSampleCount} positioned touches; radius units)'),
      const SizedBox(height: 8),
      const Text(
          'Position uses rendered logical pixels. Spatial error is distance '
          'from the active circle centre divided by its radius. Finger labels '
          'identify screen regions only; actual finger identity is not verified.'),
      const SizedBox(height: 8),
      const Text('Gameplay measures only. Different devices, layouts or task '
          'settings may not be comparable; no clinical interpretation is provided.'),
    ]);
  }
}

String sessionEndLabel(String reason) => switch (reason) {
      'completed' => 'maximum hits reached',
      'timeUp' => 'time limit reached',
      'outOfLives' => 'lives exhausted',
      'abandoned' => 'ended early',
      _ => reason,
    };

String _date(DateTime time) =>
    '${time.year}-${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')} '
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
