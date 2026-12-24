import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/superset_frame.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/core/ui/motion.dart';

import 'block_previous.dart';
import 'choose_exercise_page.dart';
import 'elapsed_clock.dart';
import 'exercise_at_gym.dart';
import 'exercise_page.dart';
import 'finish_workout.dart';
import 'hold_clock.dart';
import 'gym_picker.dart';
import 'personal_best.dart';
import 'plan_bar.dart';
import 'swap_exercise.dart';
import 'swap_parts.dart';
import 'workout_dock.dart';
import 'workout_entries.dart';

export 'workout_entries.dart';

class _Overview {
  _Overview(WorkoutState state, this.missing)
    : title = state.name,
      gymId = state.gymId,
      gymName = state.gymName,
      startTime = state.startTime ?? DateTime.now(),
      isPlan = state.planTitle != null,
      entries = workoutEntries(state),
      setCount = state.sets.length;

  final String title;
  final int? gymId;
  final String? gymName;
  final DateTime startTime;
  final bool isPlan;
  final List<WorkoutEntry> entries;
  final int setCount;

  /// The exercises the workout's gym does not have.
  final Set<int> missing;

  /// Nothing is logged for [entry] and the gym does not have it: it waits
  /// to be replaced.
  bool isMissing(WorkoutEntry entry) =>
      entry.listed &&
      entry.sets.isEmpty &&
      missing.contains(entry.exercise.exerciseId);

  ({int done, int total}) get progress => plannedProgress(entries);

  late final List<RowRun> runs = entryRuns(entries);

  /// The plan exercise to do next: the first one with planned sets left, or
  /// in a superset the one whose turn it is.
  late final int? current = _current();

  int? _current() {
    if (!isPlan) return null;
    for (final run in runs) {
      for (var i = run.start; i < run.end; i++) {
        if (entries[i].planned > 0 && !entries[i].isDone) {
          return dueIn(entries, run);
        }
      }
    }
    return null;
  }

  /// Whether the exercise to do next is in a superset.
  bool get inSuperset {
    final at = current;
    return at != null && runs.any((run) => run.isSuperset && run.contains(at));
  }

  /// The exercise the dock's Continue opens: the plan's current one; in a
  /// free workout the exercise just added, until its first set is logged.
  WorkoutEntry? get upNext {
    final at = current;
    if (at != null) {
      // Every movement of a superset gets its exercise before its first set.
      final run = runs.firstWhere((run) => run.contains(at));
      return entries
              .sublist(run.start, run.end)
              .where((entry) => entry.exercise.isOpen)
              .firstOrNull ??
          entries[at];
    }
    if (isPlan || entries.isEmpty) return null;
    return entries.last.sets.isEmpty ? entries.last : null;
  }
}

/// The running workout: its exercises in order, each opening its own page,
/// and the next step docked at the bottom.
class WorkoutOverview extends StatefulWidget {
  const WorkoutOverview({super.key});

  @override
  State<WorkoutOverview> createState() => _WorkoutOverviewState();
}

class _WorkoutOverviewState extends State<WorkoutOverview> with DataRefresh {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Renamed before this tab was first opened, on a workout still running.
    unawaited(refreshData());
  }

  // The workout keeps the names it started with: an exercise or a gym
  // renamed meanwhile is renamed in it too.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final (exercises, gyms) = await (
      repo.exercises.getAll(),
      repo.gyms.getAll(),
    ).wait;
    if (!mounted) return;
    context.read<WorkoutCubit>().rename(
      exercises: {
        for (final exercise in exercises) exercise.id: exercise.title,
      },
      gyms: {for (final gym in gyms) gym.id: gym.name},
    );
  }

  @override
  Widget build(BuildContext context) {
    return WithMissingExercises(
      gymId: context.select((WorkoutCubit cubit) => cubit.state.gymId),
      builder: (context, missing) => _WorkoutWhenSeen(
        builder: (context, state) =>
            _overview(context, _Overview(state, missing)),
      ),
    );
  }

  Widget _overview(BuildContext context, _Overview overview) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Header(overview: overview),
        Expanded(
          child: MaxWidth(
            child: overview.entries.isEmpty
                ? const _NoExercises()
                // Fills the height: a short list would shrink to its rows
                // and be centered.
                : SizedBox.expand(
                    child: _ExerciseList(
                      overview: overview,
                      onAdd: () => _addExercise(context),
                    ),
                  ),
          ),
        ),
        WorkoutDock(child: _nextStep(context, overview)),
      ],
    );
  }

  /// The one next step: the exercise to carry on with, Finish once the plan
  /// is done, and in a free workout the next exercise to add.
  Widget _nextStep(BuildContext context, _Overview overview) {
    final upNext = overview.upNext;
    if (upNext != null && overview.isMissing(upNext)) {
      return AccentButton(
        large: true,
        label: 'Replace ${upNext.exercise.name}',
        labelKey: ('replace', upNext.exercise.exerciseId),
        onPress: () => _replace(context, upNext),
      );
    }
    if (upNext != null) {
      final prefill =
          settingsOf(context, DisplaySetting.prefillSets)?.prefillSets ?? true;
      // The set the page opens on rides on the side: "Set 3".
      return _WithPrevious(
        exerciseId: upNext.exercise.exerciseId,
        builder: (context, atGym) => AccentButton(
          large: true,
          label: upNext.exercise.isOpen
              ? 'Choose ${upNext.exercise.pattern!.inSentence}'
              : overview.inSuperset
              ? 'Continue superset'
              : 'Continue ${upNext.exercise.name}',
          labelKey: overview.inSuperset
              ? 'superset'
              : ('continue', upNext.exercise.exerciseId),
          trailing: _nextSetName(upNext, prefill ? atGym?.previous : null),
          onPress: () => _openRow(context, upNext.exercise.exerciseId),
        ),
      );
    }
    if (overview.isPlan && overview.entries.isNotEmpty) {
      return AccentButton(
        large: true,
        label: 'Finish workout',
        labelKey: 'finish',
        onPress: () => _finish(context),
      );
    }
    return AccentButton(
      large: true,
      prefix: FLucideIcons.plus,
      label: 'Add exercise',
      labelKey: 'add',
      onPress: () => _addExercise(context),
    );
  }

  static Future<void> _addExercise(BuildContext context) async {
    final cubit = context.read<WorkoutCubit>();
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise == null || !context.mounted) return;
    final added = cubit.addExercise(
      exerciseId: exercise.id,
      name: exercise.title,
    );
    if (!added) {
      showFToast(
        context: context,
        title: Text('${exercise.title} is already in this workout'),
        duration: const Duration(seconds: 3),
      );
      return;
    }
    // A new exercise is about to be logged: open it straight away.
    pushTo<void>(context, ExercisePage(exerciseId: exercise.id));
  }
}

/// Opens the page of the workout row [id].
Future<void> _openRow(BuildContext context, int id) => pushTo<void>(
  context,
  workoutRowPage(context.read<WorkoutCubit>().state, id),
);

/// Opens the choice of what to do in [entry]'s place.
Future<void> _replace(BuildContext context, WorkoutEntry entry) => pushTo<void>(
  context,
  ChooseExercisePage(slotId: entry.exercise.exerciseId),
);

/// Finish from the overview: an open exercise picked in the sheet opens
/// over it.
Future<void> _finish(BuildContext context) =>
    finishWorkout(context, openExercise: (id) => _openRow(context, id));

/// Builds with the running workout. While a page covers it (an exercise's,
/// where every set is logged) it keeps what it shows: nobody sees it, and the
/// frames are the page's. It catches up in a frame of its own once the page
/// stands still, or as it comes back into view.
class _WorkoutWhenSeen extends StatefulWidget {
  const _WorkoutWhenSeen({required this.builder});

  final Widget Function(BuildContext context, WorkoutState state) builder;

  @override
  State<_WorkoutWhenSeen> createState() => _WorkoutWhenSeenState();
}

class _WorkoutWhenSeenState extends State<_WorkoutWhenSeen> {
  /// Longer than what a logged set moves on the page.
  static const _after = Duration(milliseconds: 300);

  late WorkoutState _state = context.read<WorkoutCubit>().state;
  bool _covered = false;
  Timer? _catchUp;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _covered = !TickerMode.valuesOf(context).enabled;
    if (!_covered) _read();
  }

  @override
  void dispose() {
    _catchUp?.cancel();
    super.dispose();
  }

  void _read() {
    _catchUp?.cancel();
    _state = context.read<WorkoutCubit>().state;
  }

  void _onChange() {
    if (!_covered) {
      setState(_read);
      return;
    }
    _catchUp?.cancel();
    _catchUp = Timer(_after, () {
      SchedulerBinding.instance.transientCallbackCount > 0
          ? _onChange()
          : setState(_read);
    });
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<WorkoutCubit, WorkoutState>(
        listener: (_, _) => _onChange(),
        child: Builder(builder: (context) => widget.builder(context, _state)),
      );
}

class _Header extends StatelessWidget {
  const _Header({required this.overview});

  final _Overview overview;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final progress = overview.progress;
    final gymName = overview.gymName;
    return ColoredBox(
      color: theme.colors.background,
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: MaxWidth(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        overview.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xl.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    // Used once per workout: quiet here, and the dock turns
                    // into Finish when the plan is done.
                    FButton(
                      variant: .outline,
                      size: .sm,
                      mainAxisSize: .min,
                      onPress: () => _finish(context),
                      child: const Text('Finish'),
                    ),
                    _menu(context),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: <Widget>[
                      ElapsedClock(
                        start: overview.startTime,
                        style: theme.typography.body.sm.copyWith(
                          color: accents.live,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (progress.total == 0) ...[
                        const SizedBox(width: 12),
                        Text(plural('set', overview.setCount), style: muted),
                      ],
                      if (gymName != null) ...[
                        const SizedBox(width: 12),
                        Flexible(
                          child: _GymChip(
                            name: gymName,
                            onPress: () => _changeGym(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (progress.total > 0) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: PlanBar(
                            segments: planSegments(
                              overview.entries,
                              current: overview.current,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${progress.done} of '
                          '${plural('set', progress.total)}',
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu(BuildContext context) => AppMenu(
    tooltip: 'Workout options',
    actions: [
      MenuAction(
        icon: FLucideIcons.mapPin,
        label: 'Change gym',
        onPress: () => _changeGym(context),
      ),
      MenuAction.destructive(
        label: 'Discard workout',
        onPress: () => _discard(context),
      ),
    ],
  );

  Future<void> _changeGym(BuildContext context) async {
    final cubit = context.read<WorkoutCubit>();
    final gyms =
        await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? <Gym>[];
    if (!context.mounted) return;
    final picked = await showGymPicker(
      context,
      gyms,
      currentId: cubit.state.gymId,
      oneWorkoutOnly: true,
    );
    if (picked is Gym) cubit.setGym(picked);
  }

  Future<void> _discard(BuildContext context) async {
    final cubit = context.read<WorkoutCubit>();
    // Nothing logged, nothing to lose: it ends at once, with an Undo.
    if (cubit.state.sets.isEmpty ||
        await confirmDiscardWorkout(context) && context.mounted) {
      await cubit.discardWorkout();
    }
  }
}

/// The gym the workout is at, in the header: a tap changes it.
class _GymChip extends StatelessWidget {
  const _GymChip({required this.name, required this.onPress});

  final String name;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FTappable(
      semanticsLabel: 'Gym: $name. Change gym',
      onPress: onPress,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: theme.colors.muted,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(FLucideIcons.mapPin, size: 14),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              FLucideIcons.chevronDown,
              size: 14,
              color: theme.colors.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseList extends StatelessWidget {
  const _ExerciseList({required this.overview, required this.onAdd});

  final _Overview overview;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<WorkoutCubit>();
    final current = overview.current;
    final entries = overview.entries;
    final runs = overview.runs;
    // Sets logged without a card of their own come last and stay there.
    final reorderable = runs.where((run) => entries[run.start].listed).length;
    final figures = entries.any((entry) => entry.exercise.pattern != null);
    final keys = _rowKeys(entries);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: ReorderList(
        onReorderItem: (oldIndex, newIndex) {
          if (oldIndex >= reorderable) return;
          cubit.reorderExercise(oldIndex, newIndex.clamp(0, reorderable - 1));
        },
        // Once a free workout has nothing waiting, the dock adds the next
        // exercise; the row would repeat it.
        footer: overview.isPlan || overview.upNext != null
            ? _AddExerciseRow(onPress: onAdd)
            : null,
        children: <Widget>[
          for (final (index, run) in runs.indexed)
            if (run.isSuperset)
              // One card, moved as one; its exercises still go one by one.
              Padding(
                key: ValueKey('superset-${keys[run.start]}'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: HoldToReorder(
                  index: index,
                  child: SupersetFrame(
                    accent: TrackerAccents.of(context).live,
                    current: current != null && run.contains(current),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SupersetFrame.radius),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (var i = run.start; i < run.end; i++)
                            _swipeable(
                              context,
                              entries[i],
                              key: keys[i],
                              child: _row(
                                context,
                                entries[i],
                                figures: figures,
                                tile: _tile(
                                  context,
                                  i,
                                  figures: figures,
                                  superset: run,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              _swipeable(
                context,
                entries[run.start],
                key: keys[run.start],
                child: HoldToReorder(
                  index: index,
                  enabled: entries[run.start].listed,
                  child: _row(
                    context,
                    entries[run.start],
                    figures: figures,
                    tile: _tile(context, run.start, figures: figures),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// Removed the way a set is: the first swipe opens the row on a red
  /// Delete, the second slides it out, and it resists past each of them. The
  /// difference is that an exercise asks first, because its logged sets go
  /// with it.
  Widget _swipeable(
    BuildContext context,
    WorkoutEntry entry, {
    required Key key,
    required Widget child,
  }) => SwipeToDelete(
    key: key,
    canDelete: true,
    confirm: () => _confirmRemove(context, entry),
    onDelete: () =>
        context.read<WorkoutCubit>().removeExercise(entry.exercise.exerciseId),
    // Straight on the page: the red never shows at rest, and the row's own
    // background slides over it.
    surface: context.theme.colors.background,
    child: child,
  );

  Widget _tile(
    BuildContext context,
    int index, {
    required bool figures,
    RowRun? superset,
  }) => _EntryTile(
    index: index,
    entry: overview.entries[index],
    isCurrent: index == overview.current,
    figures: figures,
    superset: superset,
    onOpen: () =>
        _openRow(context, overview.entries[index].exercise.exerciseId),
  );

  /// A swapped exercise keeps the key of the one it replaces, so its row
  /// changes in place; never one key twice.
  static List<Key> _rowKeys(List<WorkoutEntry> entries) {
    final used = {for (final entry in entries) entry.exercise.exerciseId};
    return [
      for (final WorkoutEntry(:exercise) in entries)
        ValueKey(
          'overview-${switch (exercise.swappedFrom) {
            final from? when used.add(from.id) => from.id,
            _ => exercise.exerciseId,
          }}',
        ),
    ];
  }

  /// [tile], or while the gym does not have the exercise the row to
  /// replace it from.
  Widget _row(
    BuildContext context,
    WorkoutEntry entry, {
    required bool figures,
    required Widget tile,
  }) {
    final row = entry.exercise;
    final missing = overview.isMissing(entry);
    if (!missing && row.swappedFrom == null) return tile;
    return AnimatedSwap(
      child: KeyedSubtree(
        key: ValueKey((row.exerciseId, missing)),
        child: !missing
            ? tile
            : MissingExerciseRow(
                name: row.name,
                reason: 'Not at ${overview.gymName ?? 'this gym'}',
                leadingWidth: figures ? 40 : 24,
                onReplace: () => _replace(context, entry),
              ),
      ),
    );
  }

  Future<bool> _confirmRemove(BuildContext context, WorkoutEntry entry) async {
    return showConfirmSheet(
      context,
      title: 'Remove ${entry.exercise.name}?',
      message: entry.sets.isEmpty
          ? 'This will remove it from this workout.'
          : 'This will delete its ${plural('set', entry.sets.length)} from '
                'this workout.',
      confirmLabel: 'Remove exercise',
      cancelLabel: 'Keep exercise',
      tone: ConfirmTone.destructive,
    );
  }
}

/// One exercise row: where it stands on the left, its sets count anchored
/// on the right ("2 of 4"). The current one is outlined in the live accent.
class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.index,
    required this.entry,
    required this.isCurrent,
    required this.figures,
    required this.onOpen,
    this.superset,
  });

  final int index;
  final WorkoutEntry entry;
  final bool isCurrent;

  /// The workout plans movements: every row leaves their figures' room.
  final bool figures;
  final VoidCallback onOpen;

  /// The superset the exercise is in, whose card then draws the outline.
  final RowRun? superset;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final changes = Motion.of(context, Motion.state);
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final Widget subtitle;
    final hold = context.select<WorkoutCubit, ActiveHold?>(
      (cubit) => cubit.state.hold,
    );
    if (hold != null && hold.exerciseId == entry.exercise.exerciseId) {
      // Left mid-hold: its clock runs on here.
      subtitle = HoldTicker(
        hold: hold,
        builder: (context, reading) => Text(
          hold.isRunning
              ? 'Holding ${holdClockLabel(reading!)}'
              : 'Held ${holdClockLabel(reading!)}, not logged yet',
          style: muted.copyWith(
            color: accents.live,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    } else if (entry.exercise.typed.isNotEmpty) {
      subtitle = Text(
        _typedLabel(context, entry.exercise),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: muted.copyWith(color: accents.live, fontWeight: FontWeight.w600),
      );
    } else if (entry.isDone) {
      final best = _bestSet(entry.sets);
      final movement = entry.exercise.pattern?.inSentence;
      subtitle = Text(
        best == null
            ? 'Done'
            : '${movement == null ? 'Best set' : 'For $movement, best'} '
                  '${setLabel(context, best.weight, best.reps, timed: isTimedExercise(context, entry.exercise.exerciseId))}',
        style: muted,
      );
    } else if (entry.exercise.isOpen) {
      subtitle = Text(
        isCurrent
            ? 'Choose your exercise'
            : _upcomingDetail(entry, timed: false),
        style: muted,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    } else if (isCurrent) {
      subtitle = _NextSet(entry: entry);
    } else {
      // What it asks for, and what it did last time: enough to go and load
      // the bar before its turn.
      subtitle = _WithPrevious(
        exerciseId: entry.exercise.exerciseId,
        builder: (context, atGym) {
          final top = entry.sets.isEmpty ? atGym?.previous?.topSet : null;
          final detail = _upcomingDetail(
            entry,
            timed: atGym?.exercise?.timed ?? false,
          );
          // Converted from another gym's machine: about that much here.
          final about = atGym?.converted ?? false ? '≈ ' : '';
          final carried = carryOverLabel(atGym?.previous);
          final timed = atGym?.exercise?.timed ?? false;
          return Text(
            top == null
                ? detail
                : carried == null
                ? '$detail, last $about'
                      '${setLabel(context, top.weight, top.reps, timed: timed)}'
                : '$detail, ${carried[0].toLowerCase()}${carried.substring(1)}: '
                      '$about'
                      '${setLabel(context, top.weight, top.reps, timed: timed)}',
            style: muted,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        },
      );
    }
    final Widget trailing = entry.planned > 0
        ? Text(
            '${entry.workingLogged} of ${entry.planned}',
            style: isCurrent
                ? theme.typography.body.xs.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                : muted.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
          )
        : Icon(
            FLucideIcons.chevronRight,
            size: 18,
            color: theme.colors.mutedForeground,
          );
    final row = Row(
      children: <Widget>[
        SizedBox(
          width: figures ? 40 : 24,
          child: entry.isDone
              ? Center(child: _DoneMark(entry))
              : entry.exercise.isOpen
              ? MovementFigure(
                  entry.exercise.pattern!,
                  size: 40,
                  color: isCurrent ? accents.live : null,
                )
              : Text('${index + 1}', textAlign: TextAlign.center, style: muted),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AnimatedDefaultTextStyle(
                duration: changes,
                curve: Motion.enter,
                style:
                    (isCurrent
                            ? theme.typography.body.md
                            : theme.typography.body.sm)
                        .copyWith(
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                child: Text(entry.exercise.name),
              ),
              const SizedBox(height: 3),
              subtitle,
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    );
    if (superset case final superset?) {
      return FTappable(
        onPress: onOpen,
        child: ColoredBox(
          color: theme.colors.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Between two exercises, from under their names.
              if (index > superset.start)
                Container(
                  height: 1,
                  margin: EdgeInsets.only(
                    left: 13 + (figures ? 40 : 24) + 12,
                    right: 13,
                  ),
                  color: theme.colors.border,
                ),
              Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                child: row,
              ),
            ],
          ),
        ),
      );
    }
    // Both shapes inset their content by 14, so the counts line up. When the
    // current exercise moves (a reorder, a removal), one row turns into the
    // other's shape and back on one clock instead of snapping.
    return AnimatedPadding(
      duration: changes,
      curve: Motion.enter,
      padding: EdgeInsets.symmetric(vertical: isCurrent ? 8 : 0),
      child: FTappable(
        onPress: onOpen,
        // The live outline fades in over the row's divider (a rounded
        // outline cannot morph into a bottom-only line).
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: isCurrent ? 1 : 0),
          duration: changes,
          curve: Motion.enter,
          builder: (context, t, child) {
            final divider = theme.colors.border;
            return Container(
              constraints: BoxConstraints(minHeight: 60 + 8 * t),
              padding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10 + 2 * t,
              ),
              decoration: BoxDecoration(
                color: theme.colors.background,
                border: Border(
                  bottom: BorderSide(
                    color: divider.withValues(alpha: divider.a * (1 - t)),
                  ),
                ),
              ),
              foregroundDecoration: t == 0
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accents.live.withValues(
                          alpha: accents.live.a * t,
                        ),
                        width: 2,
                      ),
                    ),
              child: child,
            );
          },
          child: row,
        ),
      ),
    );
  }

  /// What a waiting exercise asks for: its rep target ("8-12 reps"), the
  /// count being on the right; without a plan, what is logged so far.
  static String _upcomingDetail(WorkoutEntry entry, {required bool timed}) {
    if (entry.planned == 0) {
      return entry.sets.isEmpty
          ? 'No sets yet'
          : '${plural('set', entry.sets.length)} logged';
    }
    final targets = [
      for (final set in entry.exercise.sets) SetTarget.fromPlanned(set),
    ];
    final working = [
      for (final target in targets)
        if (!target.warmup) target,
    ];
    final warmups = targets.length - working.length;
    final reps = timed
        ? (working.every((target) => target.sameReps(working.first))
              ? working.first.timeLabel
              : working.map((target) => target.timeLabel).join(', '))
        : working.every((target) => target.sameReps(working.first))
        ? '${working.first.label} ${working.first.unit}'
        : '${working.map((target) => target.label).join(', ')} reps';
    return warmups == 0 ? reps : '${plural('warm-up', warmups)}, then $reps';
  }
}

/// What waits for Log in [exercise]'s rows: "Not logged yet: 80 kg × 8".
String _typedLabel(BuildContext context, PlanExercise exercise) {
  final typed = exercise.typed;
  final (:weight, :reps, place: _, rpe: _, note: _, warmup: _) = typed.first;
  final timed = isTimedExercise(context, exercise.exerciseId);
  final what = typed.length > 1
      ? plural('set', typed.length)
      : reps != null
      ? setLabel(context, weight ?? 0, reps, timed: timed)
      : weight != null
      ? formatWeight(context, weight)
      : plural('set', 1);
  return 'Not logged yet: $what';
}

ActiveSet? _bestSet(List<ActiveSet> sets) {
  ActiveSet? best;
  for (final set in sets) {
    if (set.isWarmup) continue;
    if (best == null ||
        set.weight > best.weight ||
        (set.weight == best.weight && set.reps > best.reps)) {
      best = set;
    }
  }
  return best;
}

/// A finished exercise's tick, or PR when one of its sets is one.
class _DoneMark extends StatelessWidget {
  const _DoneMark(this.entry);

  final WorkoutEntry entry;

  @override
  Widget build(BuildContext context) => WithPersonalBest(
    exerciseId: entry.exercise.exerciseId,
    builder: (context, best) {
      final record = best?.recordIn([
        for (final set in entry.sets) set.toWorkoutSet(),
      ]);
      return Semantics(
        label: record == null ? null : 'PR',
        excludeSemantics: true,
        child: LoggedMark(size: 24, record: record == null ? 0 : 1),
      );
    },
  );
}

/// The row the exercise page opens [entry] on, named as its badge names it:
/// "Set 3", or "Warm-up". Null without a plan to count against.
String? _nextSetName(WorkoutEntry entry, PreviousPerformance? previous) {
  if (entry.planned == 0) return null;
  final index = entry.sets.length;
  final lead = entry.exercise.leadOver(previous);
  final planned = plannedForRow(index, entry.exercise.sets, lead: lead);
  if (index < lead || (planned?.isWarmup ?? false)) return 'Warm-up';
  return 'Set ${entry.workingLogged + 1}';
}

/// Builds with what [exerciseId] did last time as it reads at the
/// workout's gym ([WithExerciseAtGym]): null until it loads.
class _WithPrevious extends StatelessWidget {
  const _WithPrevious({required this.exerciseId, required this.builder});

  final int exerciseId;
  final Widget Function(BuildContext context, ExerciseAtGym? atGym) builder;

  @override
  Widget build(BuildContext context) => WithExerciseAtGym(
    exerciseId: exerciseId,
    gymId: context.select((WorkoutCubit cubit) => cubit.state.gymId),
    builder: builder,
  );
}

/// "Next set 30 kg × 10" from the prefill, else the next planned target.
class _NextSet extends StatelessWidget {
  const _NextSet({required this.entry});

  final WorkoutEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final style = theme.typography.body.xs;
    final prefill =
        settingsOf(context, DisplaySetting.prefillSets)?.prefillSets ?? true;
    return _WithPrevious(
      exerciseId: entry.exercise.exerciseId,
      builder: (context, atGym) {
        final loaded = atGym?.beside(entry.exercise);
        final index = entry.sets.length;
        final last = entry.sets.isEmpty ? null : entry.sets.last;
        final previous = prefill ? loaded?.previous : null;
        final lead = entry.exercise.leadOver(previous);
        final ghost = correctedGhost(
          ghostForRow(
            index: index,
            previous: previous,
            planned: entry.exercise.sets,
            lead: lead,
            previousWeight: last?.weight,
            previousReps: last?.reps,
          ),
          index: index,
          logged: entry.sets,
          atGym: prefill ? loaded : null,
          unit: weightUnitOf(context),
        );
        final weight = ghost.weight;
        final reps = ghost.reps;
        if (prefill && weight != null && reps != null) {
          return Text(
            'Next set ${setLabel(context, weight, reps, timed: loaded?.exercise?.timed ?? false)}',
            style: style,
          );
        }
        final planned = plannedForRow(index, entry.exercise.sets, lead: lead);
        final target = planned == null
            ? null
            : SetTarget.fromPlanned(planned)
                  .describe(timed: loaded?.exercise?.timed ?? false);
        return Text(
          target == null ? 'Next: set ${index + 1}' : 'Next set: $target',
          style: style,
        );
      },
    );
  }
}

class _AddExerciseRow extends StatelessWidget {
  const _AddExerciseRow({required this.onPress});

  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FButton(
          variant: .ghost,
          mainAxisSize: .min,
          onPress: onPress,
          prefix: const Icon(FLucideIcons.plus),
          child: const Text('Add exercise'),
        ),
      ),
    );
  }
}

class _NoExercises extends StatelessWidget {
  const _NoExercises();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: <Widget>[
        Text(
          'Add an exercise to start logging sets.',
          textAlign: TextAlign.center,
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      ],
    );
  }
}
