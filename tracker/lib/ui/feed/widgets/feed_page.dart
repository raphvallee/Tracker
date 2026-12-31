import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_editor.dart';
import 'package:tracker/ui/analytics/widgets/graph_page.dart';
import 'package:tracker/ui/analytics/widgets/graph_range_control.dart';
import 'package:tracker/ui/analytics/widgets/graph_scope_view.dart';
import 'package:tracker/ui/analytics/widgets/graph_tile.dart';
import 'package:tracker/ui/analytics/widgets/progression_page.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';
import 'package:tracker/ui/feed/view_models/feed_cubit.dart';
import 'package:tracker/ui/feed/widgets/trained_week.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/workout_dock.dart';

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage>
    with DataRefresh, BuildsWhenSeen, NewDay {
  FeedCubit? _cubit;
  Map<int, String> _gymNames = const {};

  /// What the body and the graphs are drawn from; null until first read.
  AnalyticsData? _analytics;

  /// In saved order.
  List<WorkoutSplit> _splits = const [];

  /// Whether the workouts, and the graphs, are still to be shown for the first
  /// time: they are then built over a few frames, from the top down.
  bool _workoutsArriving = true;
  bool _graphsArriving = true;

  /// About how tall a workout's row is.
  static const double _rowHeight = 60;
  bool _didLoad = false;
  Object? _analyticsError;
  int _analyticsReads = 0;

  SettingsCubit? get _settings => SettingsCubit.maybeOf(context);

  /// The block the recent workouts come from; null reads everything.
  DateTime? _blockStart;
  StreamSubscription<DateTime?>? _blockSub;

  /// Reads again; a read overtaken by a newer one is dropped, failed or not.
  Future<void> _loadAnalyticsData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final read = ++_analyticsReads;
    try {
      // Every workout, not only the block's: the graphs show both.
      final (data, splits) = await (
        AnalyticsData.load(repo),
        repo.splits.getAll(),
      ).wait;
      if (!mounted || read != _analyticsReads) return;
      setState(() {
        _analytics = data;
        _splits = splits..sort((a, b) => a.order.compareTo(b.order));
        _gymNames = data.gymNames;
        _analyticsError = null;
      });
      if (!_graphsArriving) return;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _graphsArriving = false,
      );
    } catch (error, stackTrace) {
      AppLog.error('feed-analytics', error, stackTrace);
      if (!mounted || read != _analyticsReads) return;
      // Without this the page silently reads as if nothing was trained.
      setState(() => _analyticsError = error);
    }
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
    repo.splits.watchChanges(),
  ];

  /// "Yesterday" and the last 7 days depend on the day they are built on.
  @override
  void onNewDay() => setWhenSeen();

  @override
  Future<void> refreshData() => _loadAnalyticsData();

  Future<void> _addGraph() async {
    final settings = _settings;
    if (settings == null) return;
    final result = await GraphEditor.show(
      context,
      exercises: _analytics?.exercises ?? const [],
      isAssisted: _analytics?.isAssisted,
    );
    if (!mounted || result == null) return;
    settings.addGraph(result);
  }

  Future<void> _openGraph(int index, AnalyticsData data) => pushTo<void>(
    context,
    GraphPage(index: index, data: data, stale: _analyticsError != null),
  );

  Widget _analyticsSection(BuildContext context) {
    final settings = _settings;
    Widget header([Widget? scope]) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Graphs',
              style: context.theme.typography.body.xl.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?scope,
        ],
      ),
    );
    if (settings == null) {
      return _column(
        const EdgeInsets.fromLTRB(16, 16, 16, 32),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header()],
        ),
      );
    }
    final data = _shownData;
    if (data == null) return const SizedBox.shrink();
    // Its own builder, so a graph saved, or a range picked, builds only the
    // section again.
    return _column(
      const EdgeInsets.fromLTRB(16, 16, 16, 24),
      Builder(
        builder: (context) {
          final state = settingsOf(context, DisplaySetting.graphs)!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header(switch (state.currentBlock) {
                final block? when state.graphs.isNotEmpty => GraphScopeMenu(
                  value: state.graphScope,
                  block: block,
                  firstWorkout: data.firstWorkout,
                  onChange: settings.setGraphScope,
                ),
                _ => null,
              }),
              if (state.graphs.isNotEmpty) ...[
                LaterFrame(
                  arriving: _graphsArriving,
                  frames: 2,
                  height: GraphRangeControl.height,
                  child: GraphRangeControl(
                    value: state.graphRange,
                    onChange: settings.setGraphRange,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              LaterFrame(
                arriving: _graphsArriving,
                frames: 3,
                height: 300,
                child: GraphGrid(
                  arriving: _graphsArriving,
                  onAdd: _addGraph,
                  tiles: [
                    // A graph of a deleted exercise has nothing to name.
                    for (var i = 0; i < state.graphs.length; i++)
                      if (data.hasExercise(state.graphs[i].exerciseId))
                        GraphTile(
                          name: data.nameOf(state.graphs[i]),
                          series: data.graph(
                            state.graphs[i],
                            state.graphRange,
                            blockStart: state.blockStart,
                            scope: state.graphScope,
                          ),
                          onPress: () => _openGraph(i, data),
                        ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didLoad) {
      _didLoad = true;
      _blockStart = blockStartOf(context);
      final repo = RepositoryScope.maybeOf(context);
      if (repo != null) {
        _cubit = FeedCubit(repository: repo)..load(blockStart: _blockStart);
      }
      // A new (or undone) block re-scopes the recent list; the graphs follow
      // the settings.
      _blockSub = _settings?.stream
          .map((state) => state.blockStart)
          .distinct()
          .listen((start) {
            if (start == _blockStart) return;
            setState(() => _blockStart = start);
            _cubit?.setBlockStart(start);
          });
      _loadGyms();
      _loadAnalyticsData();
    }
  }

  @override
  void dispose() {
    unawaited(_blockSub?.cancel() ?? Future.value());
    _cubit?.close();
    super.dispose();
  }

  Future<void> _loadGyms() async {
    final gyms =
        await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? const [];
    if (!mounted) return;
    setState(() => _gymNames = {for (final gym in gyms) gym.id: gym.name});
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    if (cubit == null) {
      return _buildBody(context, const FeedState(status: FeedStatus.ready));
    }
    return BlocBuilder<FeedCubit, FeedState>(
      bloc: cubit,
      builder: (context, state) => _buildBody(context, state),
    );
  }

  // Always the same two: what is read while the app starts builds the page
  // again a few times.
  late final Widget _titleBar = CustomAppBar(
    context,
    title: 'Your last 7 days',
    actions: [
      .text('Settings', onPress: () => pushTo(context, const SettingsPage())),
    ],
  );

  late final Widget _progression = SliverToBoxAdapter(
    child: _column(
      const EdgeInsets.fromLTRB(16, 0, 16, 32),
      FItem(
        prefix: const AppIcon(FLucideIcons.chartLine),
        title: const NameText('Progression'),
        subtitle: const NameText('Volume over time across all exercises'),
        suffix: const AppIcon(FLucideIcons.chevronRight),
        onPress: () => pushTo(context, const ProgressionPage()),
      ),
    ),
  );

  static Widget _column(EdgeInsets padding, Widget child) => MaxWidth(
    child: SizedBox(
      width: double.infinity,
      child: Padding(padding: padding, child: child),
    ),
  );

  /// What was read last. Null until the first read, and when it failed with
  /// nothing read before it: the page would say that nothing was trained.
  AnalyticsData? get _shownData =>
      _analyticsError != null && (_analytics?.sessions.isEmpty ?? true)
      ? null
      : _analytics;

  Future<void> _retry() async {
    await (_loadAnalyticsData(), _cubit?.retry() ?? Future.value()).wait;
  }

  Widget _buildBody(BuildContext context, FeedState state) {
    final data = _shownData;
    final failed = _analyticsError != null || state.status == FeedStatus.error;
    final sessions = state.sessions;
    final arriving = _workoutsArriving && sessions.isNotEmpty;
    if (arriving) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _workoutsArriving = false,
      );
    }
    final page = CustomScrollView(
      slivers: <Widget>[
        _titleBar,
        if (failed)
          SliverToBoxAdapter(
            child: _column(
              const EdgeInsets.fromLTRB(16, 0, 16, 16),
              LoadError(
                what: 'your workouts',
                stale: data != null,
                onRetry: _retry,
              ),
            ),
          ),
        if (!failed || data != null)
          SliverToBoxAdapter(
            child: _column(
              const EdgeInsets.fromLTRB(16, 4, 16, 0),
              TrainedWeek(
                data: data,
                splits: _splits,
                blockStart: _blockStart,
                now: now(),
              ),
            ),
          ),
        if (sessions.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _column(
              const EdgeInsets.fromLTRB(16, 28, 16, 4),
              Text(
                'Lately',
                style: context.theme.typography.body.xl.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: sessions.length,
            itemBuilder: (context, index) => _column(
              EdgeInsets.zero,
              LaterFrame(
                arriving: arriving,
                frames: index,
                height: _rowHeight,
                child: _RecentWorkout(
                  session: sessions[index],
                  gymName: _gymNames[sessions[index].gymId],
                  now: now(),
                ),
              ),
            ),
          ),
        ],
        // Not before the workouts over them, which would push them down.
        if (state.status != FeedStatus.loading)
          SliverToBoxAdapter(child: _analyticsSection(context)),
        _progression,
      ],
    );
    return Column(
      children: <Widget>[
        Expanded(child: page),
        BlocSelector<WorkoutCubit, WorkoutState, bool>(
          selector: (state) => state.isInProgress,
          builder: (context, running) => !running
              ? const SizedBox.shrink()
              : WorkoutDock(
                  child: AccentButton(
                    large: true,
                    label: 'Go to current workout',
                    prefix: FLucideIcons.dumbbell,
                    onPress: () =>
                        HomePageSingleton().changeTab(TabName.currentWorkout),
                  ),
                ),
        ),
      ],
    );
  }
}

/// One of the last workouts: what it was, when, and what it came to.
class _RecentWorkout extends StatelessWidget {
  const _RecentWorkout({
    required this.session,
    required this.gymName,
    required this.now,
  });

  final WorkoutSession session;
  final String? gymName;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final facts = SessionFacts(
      sets: session.sets,
      timed:
          RepositoryScope.maybeOf(context)?.exercises
              .getTimedSync(session.sets.map((set) => set.exerciseId)) ??
          const {},
      start: session.startTime,
      end: session.endTime,
    );
    final theme = context.theme;
    final muted = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
      height: 1.4,
    );
    final day = dayLabel(session.startTime, dateFormatOf(context), now: now);
    return FItem.raw(
      onPress: () => pushTo(
        context,
        SessionDetailPage(session: session, gymName: gymName),
      ),
      child: Padding(
        // In line with the headings.
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: NameWithRecords(
                    name: session.title,
                    sessionId: session.id,
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${day[0].toUpperCase()}${day.substring(1)}',
                  style: muted,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              [
                plural('set', facts.workingSets),
                if (facts.length case final length?) lengthLabel(length),
                ?liftedLabel(context, facts.volume),
                ?gymName,
              ].join(' · '),
              style: muted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
