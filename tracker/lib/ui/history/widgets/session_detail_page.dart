import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/plan_bar.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/core/ui/set_note.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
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
  Map<int, Exercise> _exercises = const {};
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
    _exercises = repo.exercises.getByIdsSync(ids);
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

  String _nameOf(int exerciseId) => _names[exerciseId] ?? unknownExerciseName;

  Future<void> _edit() async {
    final result = await pushTo<SessionEditResult>(
      context,
      SessionEditPage(session: _session),
    );
    if (!mounted || result == null) return;
    switch (result) {
      case SessionDeleted():
        // The workout is gone: back to where it was listed.
        closeOwnRoute(context);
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
    _restoring = true;
    final result = await cubit.restoreSavedWorkout(
      defaultRest:
          context.read<SettingsCubit?>()?.state.defaultRestSeconds ??
          initialDefaultRestSeconds,
    );
    if (!mounted) return;
    _restoring = false;
    if (result != RestoreResult.restored) {
      showFailureToast(
        context,
        result == RestoreResult.workoutRunning
            ? 'A workout is already running, so this one stays in History.'
            : 'Could not restore the workout.',
      );
      return;
    }
    // It left History and is running again: go and see it.
    closeOwnRoute(context);
    HomePageSingleton().changeTab(TabName.currentWorkout);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final groups = groupByExercise(session.sets);
    final records = personalRecordsOf(context).inSession(session.id);
    final frames = _framesOf(groups, MediaQuery.sizeOf(context).height);
    return CustomScrollView(
      slivers: <Widget>[
        _titleBar(context),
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
                    LaterFrame(
                      frames: frames[i],
                      height: _heightOf(group),
                      child: _ExerciseBlock(
                        name: _nameOf(group.exerciseId),
                        machines: machinesUsedLabel(
                          _exercises[group.exerciseId],
                          _machinesOf(group),
                        ),
                        group: group,
                        record: records[group.exerciseId],
                        timed: _timed.contains(group.exerciseId),
                        first: i == 0,
                        folded: _folded.contains(group.exerciseId),
                        onToggle: () => setState(() {
                          if (!_folded.remove(group.exerciseId)) {
                            _folded.add(group.exerciseId);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// About how tall [group] is with its sets shown, and never more.
  /// The machines [group]'s sets were done on. A set without one names its
  /// variant by the gym, where somebody said which that is.
  List<int?> _machinesOf(ExerciseSets group) {
    final exercise = _exercises[group.exerciseId];
    return [
      for (final set in group.sets)
        exercise == null || exercise.variants.isEmpty
            ? set.machineId
            : machineSlotOf(
                exercise,
                machineId: set.machineId,
                gymId: _session.gymId,
              ).machineId,
    ];
  }

  static double _heightOf(ExerciseSets group) => 44 + 30.0 * group.sets.length;

  /// The frame each of [groups] is built in as the page opens: the first
  /// ones off the screen, then what else can be in view, then the rest.
  static List<int> _framesOf(List<ExerciseSets> groups, double height) {
    var top = 150.0;
    return [
      for (final group in groups)
        () {
          final frame = top < height * 0.4
              ? 0
              : top < height
              ? 1
              : 2;
          top += _heightOf(group);
          return frame;
        }(),
    ];
  }

  /// Restore is there only while the cubit can bring this workout back.
  Widget _titleBar(BuildContext context) {
    Widget bar({required bool canRestore}) => CustomAppBar(
      context,
      title: _session.title,
      actions: [
        .text('Edit', onPress: _edit),
        if (canRestore)
          .menu(
            tooltip: 'Workout options',
            actions: [
              MenuAction(
                icon: FLucideIcons.rotateCcw,
                iconColor: TrackerAccents.of(context).live,
                label: 'Restore workout',
                onPress: _restore,
              ),
            ],
          ),
      ],
    );
    WorkoutCubit? cubit;
    try {
      cubit = context.read<WorkoutCubit>();
    } on ProviderNotFoundException {
      return bar(canRestore: false);
    }
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      bloc: cubit,
      buildWhen: (a, b) =>
          a.isInProgress != b.isInProgress ||
          a.savedSessionId != b.savedSessionId,
      builder: (_, state) => bar(canRestore: _canRestore(state)),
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
    final facts = SessionFacts(
      sets: session.sets,
      timed: timed,
      start: start,
      end: end,
    );
    final where = [
      if (facts.length case final length?) lengthLabel(length),
      if (gymName != null) 'at $gymName',
    ].join(' ');
    final details = [
      if (where.isNotEmpty) '${where[0].toUpperCase()}${where.substring(1)}',
      ?liftedLabel(context, facts.volume),
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          timeRangeLabel(start, end, dateFormatOf(context)),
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
    required this.machines,
    required this.group,
    required this.record,
    required this.timed,
    required this.first,
    required this.folded,
    required this.onToggle,
  });

  final String name;

  /// Which of its machines it was done on, when they have names.
  final String? machines;
  final ExerciseSets group;

  /// The PR set in this workout, if one was.
  final PersonalRecord? record;

  /// Held for a time: its sets read as times.
  final bool timed;
  final bool first;
  final bool folded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    // Found by the rule itself, so a set just edited keeps the mark only
    // while it still beats what it was held against.
    final place = record?.bests.recordIn(group.sets);
    final beaten = place == null
        ? null
        : record?.bests.on(group.sets[place].machineId);
    final top = topSetOf(group.sets, timed: timed);
    var working = 0;
    final rows = <Widget>[
      for (final (i, set) in group.sets.indexed)
        _SetLine(
          set: set,
          label: set.isWarmup ? 'W' : '${++working}',
          timed: timed,
          beaten: i == place ? beaten : null,
        ),
    ];
    return RowMotion(
      open: !folded,
      builder: (context, motion) =>
          _block(context, rows, top, motion, isRecord: place != null),
    );
  }

  /// [best] as its row words it when the sets show: "0:45 +10 kg".
  String _bestLabel(BuildContext context, WorkoutSet best) =>
      timed && best.weight != 0
      ? '${formatDuration(best.reps)} ${addedWeightLabel(context, best.weight)}'
      : setLabel(context, best.weight, best.reps, timed: timed);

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
        clipper: const _RowsClipper(),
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
    WorkoutSet? top,
    RowMotionValues motion, {
    required bool isRecord,
  }) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final tight = isTightOf(context);
    final counts = Text(
      timed && top != null
          ? '${setCountsLabel(group.workingCount, group.warmupCount)}, '
                'longest ${formatDuration(top.reps)}'
          : setCountsLabel(group.workingCount, group.warmupCount),
      style: theme.typography.body.xs.copyWith(color: muted),
    );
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: NameText(
                                    name,
                                    style: theme.typography.body.sm.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                // Folded, the PR shows on the exercise: its
                                // set need not be the best set below.
                                if (isRecord && motion.open < 1) ...[
                                  const SizedBox(width: 8),
                                  Opacity(
                                    opacity: 1 - motion.open,
                                    child: const RecordMark(size: 20),
                                  ),
                                ],
                              ],
                            ),
                            // Large text: beside the name the counts
                            // leave it half a word a line.
                            if (tight) counts,
                            if (machines case final machines?)
                              Text(
                                machines,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.body.xs.copyWith(
                                  color: muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!tight) ...[const SizedBox(width: 8), counts],
                      const SizedBox(width: 6),
                      // Turns with the fold, on its clock.
                      Transform.rotate(
                        angle: math.pi * motion.open,
                        child: AppIcon(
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
            if (top != null && motion.open < 1)
              _share(
                1 - motion.open,
                gone: !folded,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Best set ${_bestLabel(context, top)}',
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

/// How far a PR's fill reaches past the columns on either side.
const double _fillBleed = 8;

/// Clips the height a fold takes, and leaves a PR's fill its reach.
class _RowsClipper extends CustomClipper<Rect> {
  const _RowsClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-_fillBleed, 0, size.width + _fillBleed, size.height);

  @override
  bool shouldReclip(_RowsClipper oldClipper) => false;
}

/// One set in shared columns: badge, weight, unit, times sign, reps, and
/// its rating at the end when it has one, its note under them. A PR is
/// filled with ink and says what it beat right after its reps; its columns
/// stay where every other set has them.
class _SetLine extends StatelessWidget {
  const _SetLine({
    required this.set,
    required this.label,
    required this.timed,
    this.beaten,
  });

  final WorkoutSet set;
  final String label;

  /// Held for a time: the time leads, with the weight added to it when
  /// there is one, and no times sign.
  final bool timed;

  /// The best before this workout, when this set is the PR that beat it.
  final PersonalBest? beaten;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final beaten = this.beaten;
    final isRecord = beaten != null;
    final ink = isRecord ? theme.colors.background : theme.colors.foreground;
    final muted = isRecord
        ? ink.withValues(alpha: 0.8)
        : theme.colors.mutedForeground;
    const tabular = [FontFeature.tabularFigures()];
    final number = theme.typography.body.xs.copyWith(
      fontWeight: FontWeight.w600,
      color: ink,
      fontFeatures: tabular,
    );
    final quiet = theme.typography.body.xs.copyWith(
      color: muted,
      fontFeatures: tabular,
    );
    // The columns grow with the text, or large text cuts the unit short.
    final scaler = rowTextScalerOf(context);
    final rpe = set.rpe;
    final reps = Text(formatReps(set.reps), style: number);
    // What it beat follows on the line, or goes under it where large text
    // leaves that no room: a weight is never cut short.
    final tight = isTightOf(context);
    final under = beaten != null && tight;
    final beat = beaten == null
        ? null
        : Text(
            'was ${personalBestLabel(context, beaten)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: quiet,
          );
    final was = [
      if (beat != null) ...[
        const SizedBox(width: 8),
        const RecordMark(inverted: true),
        const SizedBox(width: 8),
        if (!under) Flexible(child: beat),
      ],
    ];
    final effort = Text(
      rpe == null ? '' : effortLabel(effortScaleOf(context), rpe),
      maxLines: 1,
      style: quiet,
    );
    final badge = SizedBox(
      width: AppIcon.sizeOf(context, 30),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SetBadge(
          label: label,
          warmup: set.isWarmup,
          size: 20,
          onInk: isRecord,
        ),
      ),
    );
    // Large text has no room for columns: the set reads as one phrase, as
    // Edit workout writes it.
    final lead = tight
        ? <Widget>[
            badge,
            Text.rich(
              TextSpan(
                style: number,
                children: <InlineSpan>[
                  if (timed) ...[
                    TextSpan(text: formatDuration(set.reps)),
                    if (set.weight != 0)
                      TextSpan(
                        text: ' ${addedWeightLabel(context, set.weight)}',
                        style: quiet,
                      ),
                  ] else if (set.weight == 0) ...[
                    TextSpan(text: formatReps(set.reps)),
                    TextSpan(
                      text: set.reps == 1 ? ' rep' : ' reps',
                      style: quiet,
                    ),
                  ] else ...[
                    TextSpan(
                      text: formatDecimal(displayWeightOf(context, set.weight)),
                    ),
                    TextSpan(
                      text: ' ${weightUnitOf(context).symbol} × ',
                      style: quiet,
                    ),
                    TextSpan(text: formatReps(set.reps)),
                  ],
                ],
              ),
              maxLines: 1,
            ),
          ]
        : <Widget>[
            badge,
            if (timed) ...[
              const SizedBox(width: 6),
              SizedBox(
                width: isRecord ? null : scaler.scale(52),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(formatDuration(set.reps), style: number),
                ),
              ),
              if (set.weight != 0) ...[
                if (isRecord) const SizedBox(width: 8),
                Text(addedWeightLabel(context, set.weight), style: quiet),
              ],
            ] else if (set.weight == 0) ...[
              // Nothing to show for a weight: the reps keep their column.
              SizedBox(width: scaler.scale(56 + 28 + 16)),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: scaler.scale(72)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(text: formatReps(set.reps), style: number),
                        TextSpan(
                          text: set.reps == 1 ? ' rep' : ' reps',
                          style: quiet,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: scaler.scale(56),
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
                width: scaler.scale(28),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: Text(weightUnitOf(context).symbol, style: quiet),
                ),
              ),
              SizedBox(
                width: scaler.scale(16),
                child: Text('×', textAlign: TextAlign.center, style: quiet),
              ),
              // The mark follows the reps, so they take only their own width.
              if (isRecord)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: scaler.scale(48)),
                  child: FittedBox(fit: BoxFit.scaleDown, child: reps),
                )
              else
                SizedBox(
                  width: scaler.scale(48),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: reps,
                  ),
                ),
            ],
          ];
    final row = SizedBox(
      height: scaler.scale(30),
      child: !tight
          ? Row(
              children: <Widget>[
                ...lead,
                Expanded(child: Row(children: was)),
                if (isRecord) const SizedBox(width: 8),
                effort,
              ],
            )
          // Large text: the rating keeps its size at the end of the line,
          // and a long set gives a little back rather than run into it.
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[...lead, ...was],
                    ),
                  ),
                ),
                if (rpe != null) const SizedBox(width: 8),
                effort,
              ],
            ),
    );
    final line = !isRecord
        ? row
        : Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              PositionedDirectional(
                start: -_fillBleed,
                end: -_fillBleed,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.foreground,
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
              if (!under)
                row
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    row,
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 30,
                        bottom: 6,
                      ),
                      child: beat,
                    ),
                  ],
                ),
            ],
          );
    final note = set.setNote;
    return RowTextScale(
      child: note == null
          ? line
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                line,
                SetNoteLine(
                  note: note,
                  showsNextTime: false,
                  padding: const EdgeInsetsDirectional.only(
                    start: 30,
                    bottom: 8,
                  ),
                ),
              ],
            ),
    );
  }
}
