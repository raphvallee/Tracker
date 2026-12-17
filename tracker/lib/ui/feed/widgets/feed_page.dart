import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_editor.dart';
import 'package:tracker/ui/analytics/widgets/graph_page.dart';
import 'package:tracker/ui/analytics/widgets/graph_range_control.dart';
import 'package:tracker/ui/analytics/widgets/graph_scope_view.dart';
import 'package:tracker/ui/analytics/widgets/graph_tile.dart';
import 'package:tracker/ui/analytics/widgets/progression_page.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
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

class _FeedPageState extends State<FeedPage> {
  FeedCubit? _cubit;
  Map<int, String> _gymNames = const {};

  /// What the graphs are drawn from; null until first read.
  AnalyticsData? _analytics;
  bool _didLoad = false;
  bool _wasActive = true;
  Object? _analyticsError;

  SettingsCubit? get _settings => SettingsCubit.maybeOf(context);

  /// The block the recent workouts come from; null reads everything.
  DateTime? _blockStart;
  StreamSubscription<DateTime?>? _blockSub;

  Future<void> _loadAnalyticsData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    try {
      // Every workout, not only the block's: the graphs show both.
      final data = await AnalyticsData.load(repo);
      if (!mounted) return;
      setState(() {
        _analytics = data;
        _gymNames = data.gymNames;
        _analyticsError = null;
      });
    } catch (error, stackTrace) {
      AppLog.error('feed-analytics', error, stackTrace);
      if (!mounted) return;
      // Without this the graphs silently read "No sessions".
      setState(() => _analyticsError = error);
    }
  }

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

  Future<void> _openGraph(int index, AnalyticsData data) async {
    await pushTo<void>(context, GraphPage(index: index, data: data));
    // A past workout may have been edited from the graph.
    if (mounted) await _loadAnalyticsData();
  }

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
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header()],
        ),
      );
    }
    final data = _analytics;
    // BlocBuilder so a saved graph appears immediately: `context.read`
    // alone never re-renders when the settings state changes.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: BlocBuilder<SettingsCubit, SettingsState>(
        bloc: settings,
        builder: (context, state) => Column(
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
            if (_analyticsError != null)
              _FeedMessage(
                icon: FLucideIcons.circleAlert,
                message: 'Could not load analytics.',
                action: FButton(
                  variant: .ghost,
                  onPress: _loadAnalyticsData,
                  child: const Text('Retry'),
                ),
              )
            else if (data != null) ...[
              if (state.graphs.isNotEmpty) ...[
                GraphRangeControl(
                  value: state.graphRange,
                  onChange: settings.setGraphRange,
                ),
                const SizedBox(height: 12),
              ],
              GraphGrid(
                onAdd: _addGraph,
                tiles: [
                  for (var i = 0; i < state.graphs.length; i++)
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
            ],
          ],
        ),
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
    // Tabs stay mounted, so returning to Feed must re-read sessions and gyms
    // that were edited or deleted on another tab.
    final isActive = TabVisibilityScope.isActiveOf(context);
    if (isActive && !_wasActive) _loadAnalyticsData();
    _wasActive = isActive;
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

  Widget _buildBody(BuildContext context, FeedState state) {
    final slivers = <Widget>[
      CustomAppBar(
        context,
        title: 'Feed',
        actionButton: (
          title: 'Settings',
          onPressed: () => pushTo(context, const SettingsPage()),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            'Recent activity',
            style: context.theme.typography.body.xl.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ];
    switch (state.status) {
      case FeedStatus.error:
        slivers.add(
          SliverToBoxAdapter(
            child: _FeedMessage(
              icon: FLucideIcons.circleAlert,
              message: 'Could not load recent activity.',
              action: FButton(
                variant: .ghost,
                onPress: () => _cubit?.retry(),
                child: const Text('Retry'),
              ),
            ),
          ),
        );
      case FeedStatus.loading:
        slivers.add(
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: FCircularProgress()),
          ),
        );
      case FeedStatus.ready:
        final sessions = state.sessions;
        if (sessions.isEmpty) {
          slivers.add(
            SliverToBoxAdapter(child: _FeedEmpty(blockStart: _blockStart)),
          );
        } else {
          slivers.add(
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: sessions.length,
                itemBuilder: (context, index) => _ActivityCard(
                  session: sessions[index],
                  gymName: sessions[index].gymId == null
                      ? null
                      : _gymNames[sessions[index].gymId],
                  onReturn: _loadAnalyticsData,
                ),
              ),
            ),
          );
        }
    }
    slivers.add(
      BlocBuilder<WorkoutCubit, WorkoutState>(
        builder: (context, state) {
          if (!state.isInProgress) return const SliverToBoxAdapter();
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FButton(
                onPress: () =>
                    HomePageSingleton().changeTab(TabName.currentWorkout),
                prefix: const Icon(FLucideIcons.dumbbell),
                child: const Text('Go to Current Workout'),
              ),
            ),
          );
        },
      ),
    );
    slivers.add(SliverToBoxAdapter(child: _analyticsSection(context)));
    slivers.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: FItem(
            prefix: const Icon(FLucideIcons.chartLine),
            title: const Text('Progression'),
            subtitle: const Text(
              'Strength and volume trends across all exercises',
            ),
            suffix: const Icon(FLucideIcons.chevronRight),
            onPress: () => pushTo(context, const ProgressionPage()),
          ),
        ),
      ),
    );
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: FCard(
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
              const SizedBox(height: 4),
              Text(
                inBlock == null
                    ? 'Complete a workout to see activity here.'
                    : 'This block started ${shortDateLabel(inBlock)}. '
                          'Complete a workout to see activity here.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => FCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
          ?action,
        ],
      ),
    ),
  );
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.session,
    required this.onReturn,
    this.gymName,
  });

  final WorkoutSession session;
  final String? gymName;
  final Future<void> Function() onReturn;

  @override
  Widget build(BuildContext context) {
    final working = session.sets.where((set) => !set.isWarmup);
    final volume = working.fold<double>(
      0,
      (sum, set) => sum + set.weight * set.reps,
    );
    final duration = session.endTime == null
        ? Duration.zero
        : session.endTime!.difference(session.startTime);
    return FItem.raw(
      onPress: () async {
        await pushTo(
          context,
          SessionDetailPage(session: session, gymName: gymName),
        );
        await onReturn();
      },
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(FLucideIcons.circleCheck),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${session.title}\n${_date(session.startTime)}${gymName == null ? '' : ' · $gymName'}\n'
                '${plural('set', session.sets.length)} · ${_duration(duration)} · ${formatWeight(context, volume)}',
              ),
            ),
            const Icon(FLucideIcons.chevronRight),
          ],
        ),
      ),
    );
  }

  String _date(DateTime value) {
    final date = value.toLocal();
    return '${date.year}-${_pad(date.month)}-${_pad(date.day)}';
  }

  String _duration(Duration value) => value.inHours > 0
      ? '${value.inHours}h ${value.inMinutes % 60}m'
      : '${value.inMinutes}m';

  String _pad(int value) => value.toString().padLeft(2, '0');
}
