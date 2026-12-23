import 'dart:math' as math;

import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/analytics/widgets/graph_panel.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/exercises/widgets/across_gyms.dart';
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
  final AnalyticsService _analytics = AnalyticsService();
  late Exercise _exercise = widget.exercise;
  AnalyticsSnapshot _snapshot = AnalyticsSnapshot(
    best1rm: const [],
    peakWeight: const [],
    volume: const [],
    summary: const ExerciseSummary(
      best1rm: 0,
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
  StreamSubscription<DateTime?>? _blockSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didLoad) {
      _didLoad = true;
      _blockStart = blockStartOf(context);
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

  Future<void> _load() async {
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
    if (!mounted) return;
    setState(() {
      _exercise = exercise ?? _exercise;
      _allSessions = allSessions;
      _gyms = gyms;
      final exerciseMultipliers = machineFactors(gyms, [_exercise]);
      _snapshot = _analytics.snapshot(
        sessions: sessions,
        multipliers: const {},
        exerciseMultipliers: exerciseMultipliers,
        exerciseId: widget.exercise.id,
        revision: sessions.length,
      );
      // Every workout, so a PR of the block only reads as a Block PR.
      _best1rm = graphSeries(
        sessions: allSessions,
        exerciseId: widget.exercise.id,
        metric: _exercise.timed ? GraphMetric.longestHold : GraphMetric.best1rm,
        range: GraphTimeframe.all,
        now: DateTime.now(),
        notBefore: _blockStart,
        exerciseMultipliers: exerciseMultipliers,
      );
    });
  }

  /// Opens the editor for this exercise. The editor pops the saved exercise,
  /// or nothing when it deleted the exercise (verified against the repository,
  /// since cancelling also pops without a result).
  Future<void> _edit() async {
    final updated = await pushTo<Exercise>(
      context,
      NewExercisePage(exercise: _exercise),
    );
    if (!mounted) return;
    final repo = RepositoryScope.maybeOf(context);
    final fresh = await repo?.exercises.getById(_exercise.id);
    if (!mounted) return;
    if (fresh == null) {
      Navigator.of(context).pop();
    } else if (updated != null) {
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
                    value: exercise.primaryMuscle
                        .map((m) => m.scientificName)
                        .join(', '),
                  ),
                  if (exercise.secondaryMuscle != null &&
                      exercise.secondaryMuscle!.isNotEmpty)
                    _InfoRow(
                      label: 'Secondary muscles',
                      value: exercise.secondaryMuscle!
                          .map((m) => m.scientificName)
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
                  if (_blockStart case final started?) ...[
                    const SizedBox(height: 4),
                    Text(
                      summary.sessionCount == 0
                          ? 'No workouts in this block yet. This block '
                                'started ${shortDateLabel(started)}.'
                          : 'Since this block started '
                                '${shortDateLabel(started)}.',
                      style: theme.typography.body.xs.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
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
                            label: 'Best 1RM',
                            value: formatWeight(context, summary.best1rm),
                          ),
                          const SizedBox(width: 8),
                          _Stat(
                            label: 'Peak volume',
                            value: formatVolume(context, summary.peakVolume),
                          ),
                        ],
                        const SizedBox(width: 8),
                        _Stat(
                          label: 'Sessions',
                          value: '${summary.sessionCount}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    exercise.timed
                        ? 'Longest hold over time'
                        : 'Best working-set 1RM over time',
                    style: theme.typography.body.sm,
                  ),
                  const SizedBox(height: 8),
                  if (best1rm != null) GraphPanel(series: best1rm),
                  if (AcrossGyms.showsFor(exercise, _gyms)) ...[
                    const SizedBox(height: 24),
                    AcrossGyms(
                      exercise: exercise,
                      sessions: _allSessions,
                      gyms: _gyms,
                      onChanged: _load,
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
