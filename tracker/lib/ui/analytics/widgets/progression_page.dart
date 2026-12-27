import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/analytics/widgets/graph_panel.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

class ProgressionPage extends StatefulWidget {
  const ProgressionPage({super.key});

  @override
  State<ProgressionPage> createState() => _ProgressionPageState();
}

class _ProgressionPageState extends State<ProgressionPage> with DataRefresh {
  List<WorkoutSession> _sessions = const [];
  bool _didLoad = false;
  bool _loading = false;
  Object? _loadError;
  int _reads = 0;
  final AnalyticsService _analytics = AnalyticsService();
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
  GraphSeries? _volume;
  GraphSeries? _best1rm;

  DateTime? _blockStart;
  StreamSubscription<DateTime?>? _blockSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didLoad) {
      _didLoad = true;
      _blockStart = blockStartOf(context);
      _loading = true;
      // A new (or undone) block re-reads this page scoped to it.
      _blockSub = SettingsCubit.maybeOf(context)?.stream
          .map((state) => state.blockStart)
          .distinct()
          .listen((start) {
            if (start == _blockStart) return;
            _blockStart = start;
            unawaited(_load());
          });
      // didChangeDependencies runs during the mount/build phase. Defer the
      // first state update until that phase completes.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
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
    if (mounted) setState(() => _loading = true);
    try {
      final repo = RepositoryScope.maybeOf(context);
      _blockStart ??= blockStartOf(context);
      final sessionsRepo = repo == null || _blockStart == null
          ? repo?.sessions
          : repo.sessions.since(_blockStart);
      final sessions = await sessionsRepo?.getAll() ?? const <WorkoutSession>[];
      // Every workout, so a PR of the block only reads as a Block PR.
      final allSessions = _blockStart == null
          ? sessions
          : await repo?.sessions.getAll() ?? const <WorkoutSession>[];
      final gyms = await repo?.gyms.getAll() ?? const [];
      final exercises = await repo?.exercises.getAll() ?? const [];
      if (!mounted || read != _reads) return;
      // A timed exercise's reps are seconds: no volume, no 1RM.
      final timed = {
        for (final exercise in exercises)
          if (exercise.timed) exercise.id,
      };
      setState(() {
        _sessions = sessions;
        final weights = HomeWeights(gyms, exercises);
        _snapshot = _analytics.snapshot(
          sessions: withoutTimedSets(sessions, timed),
          weights: weights,
          exerciseId: null,
          revision: sessions.length,
        );
        final measured = withoutTimedSets(allSessions, timed);
        GraphSeries series(GraphMetric metric) => graphSeries(
          sessions: measured,
          exerciseId: null,
          metric: metric,
          range: GraphTimeframe.all,
          now: DateTime.now(),
          notBefore: _blockStart,
          weights: weights,
        );
        _volume = series(GraphMetric.volume);
        _best1rm = series(GraphMetric.best1rm);
        _loading = false;
        _loadError = null;
      });
    } catch (error, stackTrace) {
      AppLog.error('progression', error, stackTrace);
      if (!mounted || read != _reads) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Widget _content(BuildContext context) {
    if (_loading && _sessions.isEmpty) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(32), child: FCircularProgress()),
      );
    }
    if (_loadError != null && _sessions.isEmpty) {
      return LoadError(
        message: 'Could not load progression data.',
        onRetry: _load,
      );
    }

    final theme = context.theme;
    final summary = _snapshot.summary;
    final totalVolume = _snapshot.volume.fold<double>(
      0,
      (sum, point) => sum + point.value,
    );
    final volume = _volume;
    final best1rm = _best1rm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_loadError != null) ...[
          LoadError(
            message: 'Could not refresh progression data.',
            onRetry: _load,
          ),
          const SizedBox(height: 16),
        ],
        if (_sessions.isEmpty && _blockStart != null) ...[
          Text(
            'No workouts in this block yet. This block started '
            '${shortDateLabel(_blockStart!, dateFormatOf(context))}.',
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
        ],
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Stat(label: 'Workouts', value: '${summary.sessionCount}'),
              const SizedBox(width: 8),
              _Stat(
                label: 'Best 1RM',
                value: switch (summary.best1rm) {
                  final best? => formatWeight(context, best),
                  null => '-',
                },
              ),
              const SizedBox(width: 8),
              _Stat(
                label: 'Peak volume',
                value: summary.peakVolume != Volume.zero
                    ? formatVolume(context, summary.peakVolume)
                    : '-',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _Stat(
              label: 'Total volume',
              value: totalVolume > 0
                  ? formatVolume(context, Volume(totalVolume))
                  : '-',
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Working volume over time',
          style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (volume != null) GraphPanel(series: volume),
        const SizedBox(height: 24),
        Text(
          'Best estimated 1RM over time',
          style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (best1rm != null) GraphPanel(series: best1rm),
        const SizedBox(height: 16),
        Text(
          'Warm-up sets are excluded. $homeWeightsNote',
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: 'Progression'),
        SliverToBoxAdapter(
          child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _content(context),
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
