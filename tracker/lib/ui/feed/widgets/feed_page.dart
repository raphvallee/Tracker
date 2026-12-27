import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_session.dart';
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
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/feed/view_models/feed_cubit.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> with DataRefresh {
  FeedCubit? _cubit;
  Map<int, String> _gymNames = const {};

  /// What the graphs are drawn from; null until first read.
  AnalyticsData? _analytics;

  /// Whether the workouts, and the graphs, are still to be shown for the first
  /// time: they are then built over a few frames, from the top down.
  bool _workoutsArriving = true;
  bool _graphsArriving = true;

  /// About how tall a workout's card is.
  static const double _cardHeight = 100;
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
      final data = await AnalyticsData.load(repo);
      if (!mounted || read != _analyticsReads) return;
      setState(() {
        _analytics = data;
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
      // Without this the graphs silently read "No sessions".
      setState(() => _analyticsError = error);
    }
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _loadAnalyticsData();

  Future<void> _addGraph() async {
    final settings = _settings;
    if (settings == null) return;
    final result = await GraphEditor.show(
      context,
      exercises: _analytics?.exercises ?? const [],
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
              'Analytics',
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
    final failed = _analyticsError != null;
    final data = failed && (_analytics?.sessions.isEmpty ?? true)
        ? null
        : _analytics;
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
                final block? when data != null && state.graphs.isNotEmpty =>
                  GraphScopeMenu(
                    value: state.graphScope,
                    block: block,
                    firstWorkout: data.firstWorkout,
                    onChange: settings.setGraphScope,
                  ),
                _ => null,
              }),
              if (failed)
                LoadError(
                  message: data == null
                      ? 'Could not load analytics.'
                      : 'Could not refresh analytics.',
                  onRetry: _loadAnalyticsData,
                ),
              if (failed && data != null) const SizedBox(height: 12),
              if (data != null) ...[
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
                            name: data.exerciseName(state.graphs[i].exerciseId),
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
    title: 'Feed',
    actionButton: (
      title: 'Settings',
      onPressed: () => pushTo(context, const SettingsPage()),
    ),
  );

  late final Widget _progression = SliverToBoxAdapter(
    child: _column(
      const EdgeInsets.fromLTRB(16, 0, 16, 32),
      FItem(
        prefix: const Icon(FLucideIcons.chartLine),
        title: const Text('Progression'),
        subtitle: const Text('Strength and volume trends across all exercises'),
        suffix: const Icon(FLucideIcons.chevronRight),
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

  Widget _buildBody(BuildContext context, FeedState state) {
    final slivers = <Widget>[
      _titleBar,
      SliverToBoxAdapter(
        child: _column(
          const EdgeInsets.fromLTRB(16, 8, 16, 8),
          Text(
            'Recent activity',
            style: context.theme.typography.body.xl.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ];
    final failed = state.status == FeedStatus.error;
    if (failed) {
      slivers.add(
        SliverToBoxAdapter(
          child: _column(
            EdgeInsets.fromLTRB(16, 0, 16, state.sessions.isEmpty ? 0 : 12),
            LoadError(
              message: state.sessions.isEmpty
                  ? 'Could not load recent activity.'
                  : 'Could not refresh recent activity.',
              onRetry: () => _cubit?.retry(),
            ),
          ),
        ),
      );
    }
    switch (state.status) {
      case FeedStatus.loading:
        slivers.add(
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: FCircularProgress()),
          ),
        );
      case FeedStatus.ready || FeedStatus.error:
        final sessions = state.sessions;
        if (sessions.isEmpty) {
          if (!failed) {
            slivers.add(
              SliverToBoxAdapter(
                child: _column(
                  const EdgeInsets.symmetric(horizontal: 16),
                  _FeedEmpty(blockStart: _blockStart),
                ),
              ),
            );
          }
        } else {
          final arriving = _workoutsArriving;
          if (arriving) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _workoutsArriving = false,
            );
          }
          slivers.add(
            SliverList.builder(
              itemCount: sessions.length,
              itemBuilder: (context, index) => _column(
                const EdgeInsets.symmetric(horizontal: 16),
                LaterFrame(
                  arriving: arriving,
                  frames: index,
                  height: _cardHeight,
                  child: _ActivityCard(
                    session: sessions[index],
                    gymName: sessions[index].gymId == null
                        ? null
                        : _gymNames[sessions[index].gymId],
                  ),
                ),
              ),
            ),
          );
        }
    }
    slivers.add(
      BlocBuilder<WorkoutCubit, WorkoutState>(
        buildWhen: (a, b) => a.isInProgress != b.isInProgress,
        builder: (context, state) {
          if (!state.isInProgress) return const SliverToBoxAdapter();
          return SliverToBoxAdapter(
            child: _column(
              const EdgeInsets.fromLTRB(16, 16, 16, 0),
              AccentButton(
                label: 'Go to current workout',
                prefix: FLucideIcons.dumbbell,
                onPress: () =>
                    HomePageSingleton().changeTab(TabName.currentWorkout),
              ),
            ),
          );
        },
      ),
    );
    slivers.add(SliverToBoxAdapter(child: _analyticsSection(context)));
    slivers.add(_progression);
    return CustomScrollView(slivers: slivers);
  }
}

class _FeedEmpty extends StatelessWidget {
  const _FeedEmpty({this.blockStart});

  /// When the current block started; null without one.
  final DateTime? blockStart;

  @override
  Widget build(BuildContext context) {
    final inBlock = blockStart;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(FLucideIcons.dumbbell, size: 40),
            const SizedBox(height: 8),
            Text(
              inBlock == null
                  ? 'No workouts logged yet.'
                  : 'No workouts in this block yet.',
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.session, this.gymName});

  final WorkoutSession session;
  final String? gymName;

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
    final details = [
      plural('set', facts.workingSets),
      if (facts.length case final length?) lengthLabel(length),
      ?liftedLabel(context, facts.volume),
    ].join(' · ');
    return FItem.raw(
      onPress: () => pushTo(
        context,
        SessionDetailPage(session: session, gymName: gymName),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(FLucideIcons.circleCheck),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameWithRecords(name: session.title, sessionId: session.id),
                  const SizedBox(height: 2),
                  // Each on its own: cut short, one line keeps the next.
                  Text(
                    '${shortDateLabel(session.startTime, dateFormatOf(context))}'
                    '${gymName == null ? '' : ' · $gymName'}',
                  ),
                  const SizedBox(height: 2),
                  Text(details),
                ],
              ),
            ),
            const Icon(FLucideIcons.chevronRight),
          ],
        ),
      ),
    );
  }
}
