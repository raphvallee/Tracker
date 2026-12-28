import 'dart:math' as math;

import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/ui/analytics/widgets/graph_panel.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/exercises/widgets/across_gyms.dart';
import 'package:tracker/ui/exercises/widgets/exercise_machines.dart';
import 'package:tracker/ui/exercises/widgets/new_exercise_page.dart';

class ExerciseDetailPage extends StatefulWidget {
  const ExerciseDetailPage({super.key, required this.exercise});

  final Exercise exercise;

  @override
  State<ExerciseDetailPage> createState() => _ExerciseDetailPageState();
}

class _ExerciseDetailPageState extends State<ExerciseDetailPage>
    with DataRefresh {
  bool _didLoad = false;
  bool _failed = false;
  int _reads = 0;
  final AnalyticsService _analytics = AnalyticsService();
  late Exercise _exercise = widget.exercise;
  AnalyticsSnapshot _snapshot = AnalyticsSnapshot(
    best1rm: const [],
    peakWeight: const [],
    volume: const [],
    summary: const ExerciseSummary(
      best1rm: null,
      peakVolume: Volume.zero,
      sessionCount: 0,
    ),
    exerciseId: null,
    revision: null,
  );
  GraphSeries? _best1rm;

  /// Every session, for Across gyms: machine factors keep learning from
  /// all history, block or not.
  List<WorkoutSession> _allSessions = const [];
  List<Gym> _gyms = const [];

  DateTime? _blockStart;

  /// The block the numbers on screen were read for: still the last one when
  /// reading a new one failed.
  DateTime? _shownBlockStart;
  StreamSubscription<DateTime?>? _blockSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didLoad) {
      _didLoad = true;
      _shownBlockStart = _blockStart = blockStartOf(context);
      _blockSub = SettingsCubit.maybeOf(context)?.stream
          .map((state) => state.blockStart)
          .distinct()
          .listen((start) {
            if (start == _blockStart) return;
            _blockStart = start;
            unawaited(_load());
          });
      _load();
    }
  }

  @override
  void dispose() {
    unawaited(_blockSub?.cancel() ?? Future.value());
    super.dispose();
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _load();

  /// Reads everything again; a read overtaken by a newer one is dropped,
  /// failed or not.
  Future<void> _load() async {
    final read = ++_reads;
    try {
      final repo = RepositoryScope.maybeOf(context);
      _blockStart ??= blockStartOf(context);
      final sessionsRepo = repo == null || _blockStart == null
          ? repo?.sessions
          : repo.sessions.since(_blockStart);
      final sessions = await sessionsRepo?.getAll() ?? const <WorkoutSession>[];
      final allSessions = _blockStart == null
          ? sessions
          : await repo?.sessions.getAll() ?? const <WorkoutSession>[];
      final gyms = await repo?.gyms.getAll() ?? const [];
      final exercise = await repo?.exercises.getById(_exercise.id);
      if (!mounted || read != _reads) return;
      setState(() {
        _failed = false;
        _shownBlockStart = _blockStart;
        _exercise = exercise ?? _exercise;
        _allSessions = allSessions;
        _gyms = gyms;
        final weights = HomeWeights(gyms, [_exercise]);
        _snapshot = _analytics.snapshot(
          sessions: sessions,
          weights: weights,
          exerciseId: widget.exercise.id,
          revision: sessions.length,
        );
        // Every workout, so a PR of the block only reads as a Block PR.
        _best1rm = graphSeries(
          sessions: allSessions,
          exerciseId: widget.exercise.id,
          metric: _exercise.timed
              ? GraphMetric.longestHold
              : GraphMetric.best1rm,
          range: GraphTimeframe.all,
          now: DateTime.now(),
          notBefore: _blockStart,
          weights: weights,
          assisted:
              !_exercise.timed &&
              assistedExercisesIn(allSessions).contains(_exercise.id),
        );
      });
    } catch (error, stackTrace) {
      AppLog.error('exercise-detail', error, stackTrace);
      if (!mounted || read != _reads) return;
      setState(() => _failed = true);
    }
  }

  /// Opens the editor for this exercise. The editor pops the saved exercise,
  /// or nothing when it deleted the exercise (verified against the repository,
  /// since cancelling also pops without a result).
  Future<void> _edit() async {
    await pushTo<Exercise>(context, NewExercisePage(exercise: _exercise));
    if (!mounted) return;
    final repo = RepositoryScope.maybeOf(context);
    final fresh = await repo?.exercises.getById(_exercise.id);
    if (!mounted) return;
    if (fresh == null) {
      Navigator.of(context).pop();
    } else {
      // Also without a save: a failed one has already changed the object the
      // editor was given.
      final retimed = fresh.timed != _exercise.timed;
      setState(() => _exercise = fresh);
      // Its sets now read as reps or as seconds: the graph changes measure.
      if (retimed) await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final exercise = _exercise;
    final best1rm = _best1rm;
    final summary = _snapshot.summary;
    final assisted = best1rm?.assisted ?? false;
    final records = personalRecordsOf(context).ofExercise(exercise.id);
    // Without a session on screen, zeros and an empty graph would read as
    // never done.
    final unread = _failed && summary.sessionCount == 0;

    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: exercise.title,
          actionButton: (title: 'Edit', onPressed: _edit),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (exercise.description != null) ...[
                    Text(
                      exercise.description!,
                      style: theme.typography.body.lg,
                    ),
                    const SizedBox(height: 16),
                  ],
                  _InfoRow(
                    label: 'Movement',
                    value: exercise.movementPatterns.isEmpty
                        ? 'None'
                        : exercise.movementPatterns
                              .map((m) => m.label)
                              .join(', '),
                  ),
                  _InfoRow(
                    label: 'Primary muscles',
                    value: exercise.primaryMuscle.map(muscleLabel).join(', '),
                  ),
                  if (exercise.secondaryMuscle != null &&
                      exercise.secondaryMuscle!.isNotEmpty)
                    _InfoRow(
                      label: 'Secondary muscles',
                      value: exercise.secondaryMuscle!
                          .map(muscleLabel)
                          .join(', '),
                    ),
                  _InfoRow(
                    label: 'Equipment',
                    value: exercise.equipment
                        .map((e) => e.displayName)
                        .join(', '),
                  ),
                  const SizedBox(height: 16),
                  const FDivider(),
                  const SizedBox(height: 16),
                  Text(
                    'Performance history',
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_shownBlockStart case final started? when !unread) ...[
                    const SizedBox(height: 4),
                    Text(
                      summary.sessionCount == 0
                          ? 'No workouts in this block yet. This block '
                                'started ${shortDateLabel(started, dateFormatOf(context))}.'
                          : 'Since this block started '
                                '${shortDateLabel(started, dateFormatOf(context))}.',
                      style: theme.typography.body.xs.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (_failed) ...[
                    LoadError(
                      what: 'your performance',
                      stale: !unread,
                      onRetry: _load,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!unread) ...[
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (exercise.timed)
                            _Stat(
                              label: 'Longest hold',
                              value: formatDuration(
                                best1rm?.sessions
                                        .map((session) => session.value)
                                        .fold<double>(0, math.max) ??
                                    0,
                              ),
                            )
                          else ...[
                            _Stat(
                              label: 'Best est. 1RM',
                              value: switch (summary.best1rm) {
                                final best? => graphValueLabel(
                                  context,
                                  GraphMetric.best1rm,
                                  best,
                                ),
                                null => '-',
                              },
                            ),
                            const SizedBox(width: 8),
                            if (assisted)
                              _Stat(
                                label: 'Least help',
                                value: _snapshot.peakWeight.isEmpty
                                    ? '-'
                                    : formatWeight(
                                        context,
                                        _snapshot.peakWeight
                                            .map((point) => point.value)
                                            .reduce(math.max),
                                      ),
                              )
                            else
                              _Stat(
                                label: 'Peak volume',
                                value: summary.peakVolume != Volume.zero
                                    ? formatVolume(context, summary.peakVolume)
                                    : '-',
                              ),
                          ],
                          const SizedBox(width: 8),
                          _Stat(
                            label: 'Workouts',
                            value: '${summary.sessionCount}',
                          ),
                        ],
                      ),
                    ),
                    if (best1rm?.converted ?? false) ...[
                      const SizedBox(height: 8),
                      Text(
                        homeWeightsNote,
                        style: theme.typography.body.xs.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                  if (records.isNotEmpty) ...[
                    _Records(records: records, assisted: assisted),
                    const SizedBox(height: 24),
                  ],
                  if (!unread) ...[
                    Text(
                      exercise.timed
                          ? 'Longest hold over time'
                          : 'Estimated 1RM over time',
                      style: theme.typography.body.sm,
                    ),
                    const SizedBox(height: 8),
                    if (best1rm != null) GraphPanel(series: best1rm),
                  ],
                  if (convertsAcrossGyms(exercise)) ...[
                    const SizedBox(height: 24),
                    ExerciseMachines(
                      exercise: exercise,
                      sessions: _allSessions,
                      gyms: _gyms,
                    ),
                  ],
                  if (AcrossGyms.showsFor(exercise, _gyms)) ...[
                    const SizedBox(height: 24),
                    AcrossGyms(
                      exercise: exercise,
                      sessions: _allSessions,
                      gyms: _gyms,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Every PR of the exercise, newest first, the older ones behind Show more:
/// the set, its day and how much it beat the best before it by. Only the one
/// that still stands has the mark.
class _Records extends StatefulWidget {
  const _Records({required this.records, required this.assisted});

  final List<PersonalRecord> records;

  /// Whether the exercise was only ever done with help.
  final bool assisted;

  /// How many show before "Show N more".
  static const int shownAtFirst = 5;

  @override
  State<_Records> createState() => _RecordsState();
}

class _RecordsState extends State<_Records> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final records = widget.records;
    final quiet = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final divider = ColoredBox(
      color: theme.colors.border,
      child: const SizedBox(height: 1, width: double.infinity),
    );
    final rows = [
      for (final (i, record) in records.indexed) ...[
        if (i > 0) divider,
        _row(context, record, quiet, stands: i == 0),
      ],
    ];
    // Each row after the first comes with the divider over it.
    const first = _Records.shownAtFirst * 2 - 1;
    final hidden = records.length - _Records.shownAtFirst;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'PRs',
                style: theme.typography.body.md.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              graphMetricLabel(
                records.first.beaten.timed
                    ? GraphMetric.longestHold
                    : GraphMetric.peakWeight,
                assisted: widget.assisted,
              ),
              style: quiet,
            ),
          ],
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: <Widget>[
              ...rows.take(first),
              AnimatedReveal(
                child: _showAll && hidden > 0
                    ? Column(children: rows.skip(first).toList())
                    : null,
              ),
              AnimatedReveal(
                child: _showAll || hidden <= 0
                    ? null
                    : Column(
                        children: <Widget>[
                          divider,
                          Semantics(
                            button: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _showAll = true),
                              child: SizedBox(
                                height: 44,
                                child: Center(
                                  child: Text(
                                    'Show $hidden more',
                                    style: theme.typography.body.sm.copyWith(
                                      color: theme.colors.mutedForeground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    PersonalRecord record,
    TextStyle quiet, {
    required bool stands,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      setLabel(
                        context,
                        record.set.weight,
                        record.set.reps,
                        timed: record.beaten.timed,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.theme.typography.body.sm.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (stands) ...const [
                    SizedBox(width: 8),
                    RecordMark(size: 20),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                shortDateLabel(record.date, dateFormatOf(context)),
                style: quiet,
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(recordGainLabel(context, record), style: quiet),
      ],
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Expanded(
      child: FCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: <Widget>[
              Text(
                value,
                style: theme.typography.body.md.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 175,
            child: Text(
              label,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.typography.body.sm)),
        ],
      ),
    );
  }
}
