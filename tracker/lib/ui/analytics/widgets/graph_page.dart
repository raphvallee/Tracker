import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_editor.dart';
import 'package:tracker/ui/analytics/widgets/graph_range_control.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/analytics/widgets/graph_scope_view.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/graph_chart.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// One graph, full screen: the headline, the chart (tap, drag or hold to
/// read a session or a week), the range, and the sessions behind it, each
/// opening its past workout. Its menu edits or deletes the graph.
class GraphPage extends StatefulWidget {
  const GraphPage({
    super.key,
    required this.index,
    required this.data,
    this.stale = false,
  });

  /// The graph's place in the saved graphs.
  final int index;

  /// What the Feed read; read again when it changes.
  final AnalyticsData data;

  /// Whether the Feed could not refresh [data].
  final bool stale;

  @override
  State<GraphPage> createState() => _GraphPageState();
}

class _GraphPageState extends State<GraphPage> with DataRefresh {
  late AnalyticsData _data = widget.data;
  late bool _failed = widget.stale;
  int _reads = 0;

  /// The point read on the chart. Only the headline follows it: building the
  /// page and its sessions again for every point would drop frames.
  final _read = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _read.dispose();
    super.dispose();
  }

  /// Reads again; a read overtaken by a newer one is dropped, failed or not.
  Future<void> _reload() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final read = ++_reads;
    try {
      final data = await AnalyticsData.load(repo);
      if (!mounted || read != _reads) return;
      _read.value = null;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (error, stackTrace) {
      AppLog.error('graph-page', error, stackTrace);
      if (!mounted || read != _reads) return;
      setState(() => _failed = true);
    }
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _reload();

  Future<void> _openSession(GraphSession point) async {
    final session = _data.session(point.sessionId);
    if (session == null) return;
    final gymId = session.gymId;
    await pushTo<void>(
      context,
      SessionDetailPage(
        session: session,
        gymName: gymId == null ? null : _data.gymNames[gymId],
      ),
    );
  }

  Future<void> _edit(GraphConfig config) async {
    final result = await GraphEditor.show(
      context,
      initial: _data.fitting(config),
      exercises: _data.exercises,
      isAssisted: _data.isAssisted,
    );
    if (!mounted || result == null) return;
    _read.value = null;
    SettingsCubit.maybeOf(context)?.updateGraph(widget.index, result);
  }

  Future<void> _delete(GraphConfig config) async {
    final settings = SettingsCubit.maybeOf(context);
    final shown = _data.fitting(config);
    final confirmed = await showConfirmSheet(
      context,
      title: 'Delete graph?',
      message:
          '${_data.nameOf(config)} · '
          '${graphMetricLabel(shown.metric, assisted: _data.isAssisted(shown.exerciseId, shown.variantId))} leaves Home. You can add it '
          'again with Add graph.',
      confirmLabel: 'Delete graph',
      cancelLabel: 'Keep graph',
      tone: ConfirmTone.destructive,
    );
    if (!mounted || !confirmed) return;
    // Leave first: this page shows the graph by its place in the list.
    Navigator.of(context).pop();
    settings?.removeGraph(widget.index);
  }

  void _setRange(GraphTimeframe range) {
    _read.value = null;
    SettingsCubit.maybeOf(context)?.setGraphRange(range);
  }

  void _setScope(GraphScope scope) {
    _read.value = null;
    SettingsCubit.maybeOf(context)?.setGraphScope(scope);
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsCubit.maybeOf(context);
    if (settings == null) return const SizedBox.shrink();
    return BlocConsumer<SettingsCubit, SettingsState>(
      bloc: settings,
      // Its exercise was deleted on another tab: its place in the list is now
      // the next graph's, or nobody's.
      listenWhen: (a, b) =>
          b.graphs.length < a.graphs.length &&
          b.graphs.elementAtOrNull(widget.index) !=
              a.graphs.elementAtOrNull(widget.index),
      listener: (context, _) => closeOwnRoute(context),
      buildWhen: (a, b) => DisplaySetting.graphs.changed(a, b),
      builder: (context, state) {
        if (widget.index >= state.graphs.length) {
          return const SizedBox.shrink();
        }
        final config = state.graphs[widget.index];
        return _body(
          context,
          config,
          _data.graph(
            config,
            state.graphRange,
            blockStart: state.blockStart,
            scope: state.graphScope,
          ),
          state.currentBlock,
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    GraphConfig config,
    GraphSeries series,
    TrainingBlock? block,
  ) {
    final scope = series.comparison?.scope;
    final started = scope == GraphScope.block ? block?.start : null;
    final theme = context.theme;
    final name = _data.nameOf(config);
    final variant = _data.variantName(config);
    final sessions = series.sessions.reversed.toList();
    final nothing =
        series.isEmpty &&
        !(series.metric == GraphMetric.record1rm && series.bestBefore != null);
    // Nothing to keep: an empty graph would read as never logged.
    final unread = _failed && nothing && series.bestBefore == null;
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: _data.exerciseName(config.exerciseId),
          actions: [_menu(config)],
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_failed) ...[
                    LoadError(
                      what: 'this graph',
                      stale: !unread,
                      onRetry: _reload,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          [
                            graphMetricLabel(
                              series.metric,
                              assisted: series.assisted,
                            ),
                            ?variant,
                          ].join(' on '),
                          style: theme.typography.body.sm.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ),
                      if (block != null && scope != null)
                        GraphScopeMenu(
                          value: scope,
                          block: block,
                          firstWorkout: _data.firstWorkout,
                          onChange: _setScope,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  if (!unread) ...[
                    ValueListenableBuilder(
                      valueListenable: _read,
                      builder: (context, read, _) => GraphHeadlineView(
                        headline: graphHeadline(
                          context,
                          series,
                          selected: read,
                        ),
                        step: (series.range, scope),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (unread)
                    const SizedBox(height: _chartHeight)
                  else if (nothing)
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: _chartHeight,
                      ),
                      child: Center(
                        child: Text(
                          series.bestBefore == null
                              ? emptyGraphNote(series) ??
                                    (started != null
                                        ? 'No workouts in this block yet. This '
                                              'block started '
                                              '${shortDateLabel(started, dateFormatOf(context))}. Log '
                                              '$name in a workout to fill this graph.'
                                        : 'Log $name in a workout to fill this graph.')
                              : emptyGraphNote(series) ??
                                    'Nothing in this range. Try a longer one.',
                          textAlign: TextAlign.center,
                          style: theme.typography.body.sm.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ),
                    )
                  else
                    GraphChart(
                      series: series,
                      unit: weightUnitOf(context),
                      height: _chartHeight,
                      onSelect: (read) => _read.value = read,
                    ),
                  if (scope != null) ...[
                    const SizedBox(height: 10),
                    GraphComparisonRow(series: series),
                  ],
                  const SizedBox(height: 14),
                  GraphRangeControl(value: series.range, onChange: _setRange),
                  for (final note in [
                    if (series.converted)
                      homeWeightsNote
                    else if (series.leftOut && !nothing)
                      someLeftOutNote,
                    if (!nothing) ?noEstimateNote(series),
                    if (!nothing) ?assistedNote(series),
                  ]) ...[
                    const SizedBox(height: 10),
                    Text(
                      note,
                      style: theme.typography.body.xs.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                  if (sessions.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    () {
                      final heading = Text(
                        'Workouts',
                        style: theme.typography.body.md.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      );
                      final count = Text(
                        '${sessions.length} '
                        '${series.metric == GraphMetric.volume && series.unlisted ? 'with volume ' : ''}'
                        '${graphSpanWords(series)}',
                        style: theme.typography.body.xs.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      );
                      // In large text the count goes under the heading when
                      // the line has no room for both: beside it the heading
                      // breaks inside the word.
                      return isTightOf(context)
                          ? Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.end,
                              children: <Widget>[heading, count],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: <Widget>[
                                Expanded(child: heading),
                                count,
                              ],
                            );
                    }(),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (sessions.isNotEmpty)
          SliverPadding(
            // The same width as the column above (MaxWidth). From the
            // screen's width, which the page fills: a layout builder would
            // build every row again with each frame of a scroll.
            padding: EdgeInsets.symmetric(
              horizontal: math.max(
                16,
                (MediaQuery.widthOf(context) - MaxWidth.defaultMaxWidth) / 2,
              ),
            ),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                border: Border.all(color: theme.colors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              sliver: SliverPadding(
                padding: const EdgeInsets.all(4),
                sliver: SliverList.separated(
                  itemCount: sessions.length,
                  itemBuilder: (context, i) =>
                      _sessionRow(context, series.metric, sessions[i]),
                  separatorBuilder: (context, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      height: 1,
                      child: ColoredBox(color: theme.colors.border),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  static const double _chartHeight = 220;

  Widget _sessionRow(
    BuildContext context,
    GraphMetric metric,
    GraphSession point,
  ) {
    final theme = context.theme;
    final set = point.set;
    final volume = metric == GraphMetric.volume;
    final record = volume ? null : point.record;
    final tight = isTightOf(context);
    final value = Text(
      volume
          ? formatVolume(context, Volume(point.value))
          : graphValueLabel(context, metric, point.value),
      style: theme.typography.body.sm.copyWith(
        fontWeight: FontWeight.w600,
        color: theme.colors.foreground,
      ),
    );
    final detail = Text(
      volume || set == null
          ? plural('set', point.sets)
          : setLabel(
              context,
              set.weight,
              set.reps,
              timed: metric == GraphMetric.longestHold,
            ),
      style: theme.typography.body.xs.copyWith(
        color: theme.colors.mutedForeground,
      ),
    );
    final date = shortDateLabel(point.date, dateFormatOf(context));
    if (tight) {
      // No room for a value beside the date: the row reads down, the date,
      // the workout, then what it reached.
      return FItem(
        title: NameText(date),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            NameText(point.title),
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (record != null) RecordTag(record: record),
                value,
                detail,
              ],
            ),
          ],
        ),
        onPress: () => _openSession(point),
      );
    }
    return FItem(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: Text(date, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (record != null) ...[
            const SizedBox(width: 6),
            RecordTag(record: record),
          ],
        ],
      ),
      subtitle: Text(point.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      suffix: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[value, detail],
      ),
      onPress: () => _openSession(point),
    );
  }

  TitleBarAction _menu(GraphConfig config) => .menu(
    tooltip: 'Graph options',
    actions: [
      MenuAction(
        icon: FLucideIcons.pencil,
        label: 'Edit graph',
        onPress: () => _edit(config),
      ),
      MenuAction.destructive(
        label: 'Delete graph',
        onPress: () => _delete(config),
      ),
    ],
  );
}
