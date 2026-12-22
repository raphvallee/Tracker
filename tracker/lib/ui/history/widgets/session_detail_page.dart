import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/plan_bar.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/core/ui/set_note.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'session_edit_page.dart';

/// A past workout, as it was logged: when and where, how much, and every set
/// under its exercise. Each exercise folds to its best set. Edit opens the
/// workout as a draft; Restore (when the cubit can) makes it live again.
class SessionDetailPage extends StatefulWidget {
  const SessionDetailPage({super.key, required this.session, this.gymName});

  final WorkoutSession session;

  final String? gymName;

  @override
  State<SessionDetailPage> createState() => _SessionDetailPageState();
}

class _SessionDetailPageState extends State<SessionDetailPage>
    with DataRefresh {
  late WorkoutSession _session;
  String? _gymName;
  Map<int, String> _names = const {};

  /// The exercises held for a time: their sets read as times.
  Set<int> _timed = const {};
  bool _didLoad = false;
  bool _restoring = false;

  /// Exercises folded to one line, while the page is open.
  final Set<int> _folded = {};

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _gymName = widget.gymName;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _readNames();
    if (_gymName == null) _resolveGymName();
  }

  // The same workout can be open, and edited, on another tab.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    final fresh = repo?.sessions.getByIdsSync([_session.id]).firstOrNull;
    if (fresh == null) {
      // Deleted, or restored, on another tab: nothing is left to show. From
      // this page, [_edit] and [_restore] see to leaving it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _restoring) return;
        if (ModalRoute.of(context)?.isCurrent ?? false) {
          Navigator.of(context).pop();
        }
      });
      return;
    }
    setState(() {
      _session = fresh;
      _readNames();
    });
    await _resolveGymName();
  }

  /// A handful of names, read at once: the first frame shows them.
  void _readNames() {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final ids = _session.sets.map((set) => set.exerciseId);
    _names = repo.exercises.getTitlesSync(ids);
    _timed = repo.exercises.getTimedSync(ids);
  }

  Future<void> _resolveGymName() async {
    final gymId = _session.gymId;
    if (gymId == null) {
      setState(() => _gymName = null);
      return;
    }
    final gym = await RepositoryScope.maybeOf(context)?.gyms.getById(gymId);
    if (!mounted) return;
    setState(() => _gymName = gym?.name);
  }

  String _nameOf(int exerciseId) =>
      _names[exerciseId] ?? 'Exercise $exerciseId';

  Future<void> _edit() async {
    final result = await pushTo<SessionEditResult>(
      context,
      SessionEditPage(session: _session),
    );
    if (!mounted || result == null) return;
    switch (result) {
      case SessionDeleted():
        // The workout is gone: back to where it was listed.
        Navigator.of(context).pop();
      case SessionSaved(:final session):
        setState(() {
          _session = session;
          _readNames();
        });
        await _resolveGymName();
    }
  }

  bool _canRestore(WorkoutState state) =>
      !state.isInProgress && state.savedSessionId == _session.id;

  Future<void> _restore() async {
    final cubit = context.read<WorkoutCubit>();
    final navigator = Navigator.of(context);
    _restoring = true;
    await cubit.restoreSavedWorkout();
    if (!mounted) return;
    _restoring = false;
    if (!cubit.state.isInProgress) {
      showFToast(
        context: context,
        title: const Text('Could not restore the workout.'),
        duration: const Duration(seconds: 4),
      );
      return;
    }
    // It left History and is running again: go and see it.
    navigator.pop();
    HomePageSingleton().changeTab(TabName.currentWorkout);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final groups = groupByExercise(session.sets);
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: session.title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FButton(
                variant: .outline,
                size: .sm,
                mainAxisSize: .min,
                onPress: _edit,
                child: const Text('Edit'),
              ),
              _menu(context),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _Facts(session: session, gymName: _gymName, timed: _timed),
                  const SizedBox(height: 12),
                  _Bar(groups: groups, sets: session.sets),
                  const SizedBox(height: 4),
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No sets were logged in this workout.',
                        style: context.theme.typography.body.xs.copyWith(
                          color: context.theme.colors.mutedForeground,
                        ),
                      ),
                    ),
                  for (final (i, group) in groups.indexed)
                    _ExerciseBlock(
                      name: _nameOf(group.exerciseId),
                      group: group,
                      timed: _timed.contains(group.exerciseId),
                      first: i == 0,
                      folded: _folded.contains(group.exerciseId),
                      onToggle: () => setState(() {
                        if (!_folded.remove(group.exerciseId)) {
                          _folded.add(group.exerciseId);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Restore, only while the cubit can bring this workout back.
  Widget _menu(BuildContext context) {
    WorkoutCubit? cubit;
    try {
      cubit = context.read<WorkoutCubit>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      bloc: cubit,
      buildWhen: (a, b) =>
          a.isInProgress != b.isInProgress ||
          a.savedSessionId != b.savedSessionId,
      builder: (context, state) {
        if (!_canRestore(state)) return const SizedBox.shrink();
        final live = TrackerAccents.of(context).live;
        return FPopoverMenu.tiles(
          menuAnchor: .topRight,
          childAnchor: .bottomRight,
          menuBuilder: (menuContext, controller, _) => [
            .group(
              children: [
                .tile(
                  prefix: Icon(FLucideIcons.rotateCcw, color: live),
                  title: const Text('Restore workout'),
                  onPress: () {
                    controller.hide();
                    _restore();
                  },
                ),
              ],
            ),
          ],
          builder: (_, controller, _) => AppIconButton(
            icon: FLucideIcons.ellipsis,
            tooltip: 'Workout options',
            onPress: controller.toggle,
          ),
        );
      },
    );
  }
}

/// When it ran, then how long, where and how much was lifted.
class _Facts extends StatelessWidget {
  const _Facts({
    required this.session,
    required this.gymName,
    required this.timed,
  });

  final WorkoutSession session;
  final String? gymName;
  final Set<int> timed;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final start = session.startTime;
    final end = session.endTime;
    final where = [
      if (end != null) lengthLabel(end.difference(start)),
      if (gymName != null) 'at $gymName',
    ].join(' ');
    final volume = workingVolumeOf(session.sets, timed: timed);
    final details = [
      if (where.isNotEmpty) '${where[0].toUpperCase()}${where.substring(1)}',
      // Nothing but holds lifts nothing.
      if (volume != 0) '${formatVolume(context, volume)} lifted',
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          timeRangeLabel(start, end),
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w500,
            height: 1.3,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          details,
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

/// The workout's shape, finished: a segment per exercise as wide as its
/// working sets, all in ink, with their count beside it.
class _Bar extends StatelessWidget {
  const _Bar({required this.groups, required this.sets});

  final List<ExerciseSets> groups;
  final List<WorkoutSet> sets;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Row(
      children: <Widget>[
        Expanded(
          child: PlanBar(
            ink: true,
            segments: [
              for (final group in groups)
                PlanSegment(sets: group.workingCount, progress: 1),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          plural('set', workingSetCount(sets)),
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.mutedForeground,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// An exercise and its sets; a tap on its name folds it to its best set.
class _ExerciseBlock extends StatelessWidget {
  const _ExerciseBlock({
    required this.name,
    required this.group,
    required this.timed,
    required this.first,
    required this.folded,
    required this.onToggle,
  });

  final String name;
  final ExerciseSets group;

  /// Held for a time: its sets read as times.
  final bool timed;
  final bool first;
  final bool folded;
  final VoidCallback onToggle;

  /// The longest working hold, with a weight or without.
  double get _longest => [
    for (final set in group.sets)
      if (!set.isWarmup) set.reps,
  ].fold(0, math.max);

  @override
  Widget build(BuildContext context) {
    final best = group.topSet;
    var working = 0;
    final rows = <Widget>[
      for (final set in group.sets)
        _SetLine(
          set: set,
          label: set.isWarmup ? 'W' : '${++working}',
          timed: timed,
        ),
    ];
    return RowMotion(
      open: !folded,
      builder: (context, motion) => _block(context, rows, best, motion),
    );
  }

  /// [child] at [factor] of its height, fading with its room; [gone] while
  /// it leaves: no taps, no semantics.
  static Widget _share(
    double factor, {
    required bool gone,
    required Widget child,
  }) => IgnorePointer(
    ignoring: gone,
    child: ExcludeSemantics(
      excluding: gone,
      child: ClipRect(
        child: Align(
          alignment: AlignmentDirectional.topStart,
          heightFactor: factor,
          child: Opacity(
            opacity: ((factor - 0.3) / 0.7).clamp(0.0, 1.0),
            child: child,
          ),
        ),
      ),
    ),
  );

  Widget _block(
    BuildContext context,
    List<Widget> rows,
    WorkoutSet? best,
    RowMotionValues motion,
  ) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              button: true,
              expanded: !folded,
              hint: folded ? 'Shows every set' : 'Folds to the best set',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.sm.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        timed && best != null
                            ? '${setCountsLabel(group.workingCount, group.warmupCount)}, '
                                  'longest ${formatDuration(_longest)}'
                            : setCountsLabel(
                                group.workingCount,
                                group.warmupCount,
                              ),
                        style: theme.typography.body.xs.copyWith(color: muted),
                      ),
                      const SizedBox(width: 6),
                      // Turns with the fold, on its clock.
                      Transform.rotate(
                        angle: math.pi * motion.open,
                        child: Icon(
                          FLucideIcons.chevronDown,
                          size: 15,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // The sets and the best set trade places on one clock: what
            // one gives up the other takes, each fading with its room.
            if (motion.open > 0)
              _share(
                motion.open,
                gone: folded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rows,
                ),
              ),
            if (best != null && motion.open < 1)
              _share(
                1 - motion.open,
                gone: !folded,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Best set '
                    '${setLabel(context, best.weight, best.reps, timed: timed)}',
                    style: theme.typography.body.xs.copyWith(color: muted),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One set in shared columns: badge, weight, unit, times sign, reps, and
/// its rating at the end when it has one, its note under them.
class _SetLine extends StatelessWidget {
  const _SetLine({required this.set, required this.label, required this.timed});

  final WorkoutSet set;
  final String label;

  /// Held for a time: the time leads, with the weight added to it when
  /// there is one, and no times sign.
  final bool timed;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    const tabular = [FontFeature.tabularFigures()];
    final number = theme.typography.body.xs.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: tabular,
    );
    final quiet = theme.typography.body.xs.copyWith(
      color: muted,
      fontFeatures: tabular,
    );
    final rpe = set.rpe;
    final line = SizedBox(
      height: 30,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 30,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SetBadge(label: label, warmup: set.isWarmup, size: 20),
            ),
          ),
          if (timed) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: 52,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(formatDuration(set.reps), style: number),
              ),
            ),
            if (set.weight != 0)
              Text(addedWeightLabel(context, set.weight), style: quiet),
          ] else ...[
            SizedBox(
              width: 56,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  formatDecimal(displayWeightOf(context, set.weight)),
                  style: number,
                ),
              ),
            ),
            SizedBox(
              width: 28,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Text(weightUnitOf(context).symbol, style: quiet),
              ),
            ),
            SizedBox(
              width: 16,
              child: Text('×', textAlign: TextAlign.center, style: quiet),
            ),
            SizedBox(
              width: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(formatReps(set.reps), style: number),
              ),
            ),
          ],
          Expanded(
            child: Text(
              rpe == null ? '' : effortLabel(effortScaleOf(context), rpe),
              textAlign: TextAlign.end,
              maxLines: 1,
              style: quiet,
            ),
          ),
        ],
      ),
    );
    final note = set.setNote;
    if (note == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        line,
        SetNoteLine(
          note: note,
          showsNextTime: false,
          padding: const EdgeInsetsDirectional.only(start: 30, bottom: 8),
        ),
      ],
    );
  }
}
