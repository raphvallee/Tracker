import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/superset_frame.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';
import 'choose_exercise_page.dart';
import 'elapsed_clock.dart';
import 'exercise_at_gym.dart';
import 'exercise_page.dart';
import 'finish_workout.dart';
import 'gym_picker.dart';
import 'hold_clock.dart';
import 'personal_best.dart';
import 'plan_bar.dart';
import 'start_workout.dart';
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
      keepsEnd = state.keepsEndTime,
      endTime = state.endTime,
      isPlan = state.planTitle != null,
      entries = workoutEntries(state),
      setCounts = loggedCountsLabel(state.sets);

  final String title;
  final int? gymId;
  final String? gymName;
  final DateTime startTime;
  final bool keepsEnd;
  final DateTime? endTime;
  final bool isPlan;
  final List<WorkoutEntry> entries;

  /// What is logged: "2 sets, 1 warm-up".
  final String setCounts;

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
  /// free workout the exercise just added, until its first set is logged;
  /// else the first with work left, as the finish sheet lists them.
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
    if (!isPlan && (entries.lastOrNull?.sets.isEmpty ?? false)) {
      return entries.last;
    }
    final due = runs.map((run) => dueIn(entries, run)).nonNulls.firstOrNull;
    return due == null ? null : entries[due];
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
      // Under an exercise's page, where every set is logged, it keeps what it
      // shows: the frames are that page's.
      builder: (context, missing) =>
          WhenSeen<WorkoutCubit, WorkoutState, WorkoutState>(
            select: (state) => state,
            builder: (context, state) =>
                _overview(context, _Overview(state, missing)),
          ),
    );
  }

  Widget _overview(BuildContext context, _Overview overview) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PinnedTextScale(child: _Header(overview: overview)),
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
        label: 'Swap ${upNext.exercise.name}',
        labelKey: ('replace', upNext.exercise.exerciseId),
        onPress: () => _replace(context, upNext),
      );
    }
    if (upNext != null) {
      final prefill =
          settingsOf(context, DisplaySetting.prefillSets)?.prefillSets ?? true;
      // The set the page opens on rides on the side: "Set 3".
      return _WithPrevious(
        exercise: upNext.exercise,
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
      ExercisePickerPage(
        taken: takenIn(cubit.state),
        takenNote: takenInWorkout,
      ),
    );
    if (exercise == null || !context.mounted) return;
    final added = cubit.addExercise(
      exerciseId: exercise.id,
      name: exercise.title,
    );
    if (!added) {
      showFailureToast(
        context,
        '${exercise.title} is already in this workout',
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
    // Beside the title in large text, Finish leaves it a word a line: it
    // goes beside the clock, where a line is mostly empty.
    final tight = isTightOf(context);
    // Used once per workout: quiet here, and the dock turns into Finish when
    // the plan is done.
    final finish = AppButton.secondary(
      small: true,
      label: 'Finish',
      onPress: () => _finish(context),
    );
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
                        maxLines: tight ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xl.copyWith(
                          fontWeight: FontWeight.w600,
                          // Two lines of it stand closer.
                          height: tight ? 1.15 : null,
                        ),
                      ),
                    ),
                    if (!tight) ...[const SizedBox(width: 8), finish],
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
                        keepsEnd: overview.keepsEnd,
                        end: overview.endTime,
                        style: theme.typography.body.sm.copyWith(
                          color: accents.live,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (progress.total == 0 && !tight) ...[
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            overview.setCounts,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        ),
                      ],
                      if (tight) ...[
                        const Spacer(),
                        const SizedBox(width: 8),
                        finish,
                      ],
                      if (gymName != null && !tight) ...[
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
                // With little room the gym gets a line of its own, at the
                // size of everything else.
                if (gymName != null && tight)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _GymChip(
                        name: gymName,
                        onPress: () => _changeGym(context),
                      ),
                    ),
                  ),
                // Where a plan's count is: beside the clock and Finish it
                // has no room.
                if (progress.total == 0 && tight)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Text(overview.setCounts, style: muted),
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
    if (picked is! Gym || !context.mounted) return;
    await moveWorkoutTo(context, picked);
  }

  Future<void> _discard(BuildContext context) async {
    // No question asked. With nothing logged the start screen offers Undo;
    // with sets logged History offers the workout back for a while.
    final discarded = await context.read<WorkoutCubit>().discardWorkout();
    if (discarded || !context.mounted) return;
    showFailureToast(
      context,
      'The workout is being saved, so it was not discarded.',
    );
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
        constraints: const BoxConstraints(minHeight: 30),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          color: theme.colors.muted,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const AppIcon(FLucideIcons.mapPin, size: 14),
            const SizedBox(width: 5),
            Flexible(
              child: isTightOf(context)
                  ? Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    )
                  : ShrinkingText(
                      name,
                      style: theme.typography.body.xs.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            const SizedBox(width: 4),
            AppIcon(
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

/// The room around a row with an outline of its own.
const _outlinedRoom = EdgeInsets.symmetric(vertical: 8);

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
        cardRoom: (index) {
          final run = runs[index];
          if (run.isSuperset) {
            return _outlinedRoom +
                EdgeInsets.only(top: SupersetFrame.labelRoomOf(context));
          }
          if (overview.isMissing(entries[run.start])) {
            return MissingExerciseRow.room;
          }
          return run.start == current ? _outlinedRoom : EdgeInsets.zero;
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
                padding: _outlinedRoom,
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
  /// Remove, the second slides it out, and it resists past each of them. The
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
    action: 'Remove',
    confirm: () => _confirmRemove(context, entry),
    onDelete: () =>
        context.read<WorkoutCubit>().removeExercise(entry.exercise.exerciseId),
    // The row paints its own, and the room around an outlined one stays clear
    // while it is dragged over the others.
    surface: Colors.transparent,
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
  }) => RowTextScale(
    child: _swappedRow(context, entry, figures: figures, tile: tile),
  );

  Widget _swappedRow(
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
          : 'This will delete its '
                '${loggedCountsLabel(entry.sets, joiner: ' and ')} from this '
                'workout.',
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
        maxLines: isTightOf(context) ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: muted.copyWith(color: accents.live, fontWeight: FontWeight.w600),
      );
    } else if (entry.isDone) {
      final timed = isTimedExercise(context, entry.exercise.exerciseId);
      final best = topSetOf([
        for (final set in entry.sets) set.toWorkoutSet(),
      ], timed: timed);
      final movement = entry.exercise.pattern?.inSentence;
      subtitle = Text(
        best == null
            ? 'Done'
            : '${movement == null ? 'Best set' : 'For $movement, best'} '
                  '${setLabel(context, best.weight, best.reps, timed: timed)}',
        style: muted,
      );
    } else if (entry.exercise.isOpen) {
      subtitle = Text(
        isCurrent
            ? 'Choose your exercise'
            : _upcomingDetail(entry, timed: false),
        style: muted,
        maxLines: isTightOf(context) ? 2 : 1,
        overflow: TextOverflow.ellipsis,
      );
    } else if (isCurrent) {
      subtitle = _NextSet(entry: entry);
    } else {
      // What it asks for, and what it did last time: enough to go and load
      // the bar before its turn.
      subtitle = _WithPrevious(
        exercise: entry.exercise,
        builder: (context, atGym) {
          final timed = atGym?.exercise?.timed ?? false;
          final top = entry.sets.isEmpty
              ? atGym?.previous?.topSet(timed: timed)
              : null;
          final detail = _upcomingDetail(entry, timed: timed);
          // Converted from another gym's machine: about that much here.
          final about = atGym?.converted ?? false ? '≈ ' : '';
          final carried = carryOverLabel(atGym?.previous);
          final last = top == null
              ? null
              : unbrokenOf(
                  context,
                  '$about'
                  '${setLabel(context, top.weight, top.reps, timed: timed)}',
                );
          return Text(
            last == null
                ? detail
                : carried == null
                ? '$detail, last $last'
                : '$detail, ${carried[0].toLowerCase()}${carried.substring(1)}: '
                      '$last',
            style: muted,
            // Large text takes more lines before it cuts a weight short.
            maxLines: isTightOf(context) ? 3 : 1,
            overflow: TextOverflow.ellipsis,
          );
        },
      );
    }
    // In large text the count goes under the rest: beside the name it leaves
    // a word per line.
    final under = isTightOf(context) && entry.planned > 0;
    final Widget trailing = entry.planned > 0
        ? Text(
            '${entry.workingLogged} of ${entry.planned}${under ? ' sets' : ''}',
            style: isCurrent
                ? theme.typography.body.xs.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                : muted.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
          )
        : AppIcon(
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
                          height: isTightOf(context) ? 1.2 : null,
                        ),
                child: Text(entry.exercise.name),
              ),
              const SizedBox(height: 3),
              subtitle,
              if (under) ...[const SizedBox(height: 3), trailing],
            ],
          ),
        ),
        if (!under) ...[const SizedBox(width: 8), trailing],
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
      padding: isCurrent ? _outlinedRoom : EdgeInsets.zero,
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
          : '${loggedCountsLabel(entry.sets)} logged';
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

/// A finished exercise's tick, or PR when one of its sets is one.
class _DoneMark extends StatelessWidget {
  const _DoneMark(this.entry);

  final WorkoutEntry entry;

  @override
  Widget build(BuildContext context) => WithPersonalBest(
    exerciseId: entry.exercise.exerciseId,
    builder: (context, bests) {
      final record = bests?.recordIn([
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

/// Builds with what [exercise] did last time as it reads at the workout's
/// gym ([WithExerciseAtGym]): null until it loads.
class _WithPrevious extends StatelessWidget {
  const _WithPrevious({required this.exercise, required this.builder});

  final PlanExercise exercise;
  final Widget Function(BuildContext context, ExerciseAtGym? atGym) builder;

  @override
  Widget build(BuildContext context) => WithExerciseAtGym(
    exerciseId: exercise.exerciseId,
    gymId: context.select((WorkoutCubit cubit) => cubit.state.gymId),
    machineId: exercise.machineId,
    plannedVariant: exercise.plannedVariant,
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
      exercise: entry.exercise,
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
          final set = setLabel(
            context,
            weight,
            reps,
            timed: loaded?.exercise?.timed ?? false,
          );
          // A line that wraps in large text breaks before the set, not in it.
          return Text('Next set ${unbrokenOf(context, set)}', style: style);
        }
        final planned = plannedForRow(index, entry.exercise.sets, lead: lead);
        final target = planned == null
            ? null
            : SetTarget.fromPlanned(planned)
                  .describe(timed: loaded?.exercise?.timed ?? false);
        return Text(
          target == null
              ? 'Next: set ${entry.workingLogged + 1}'
              : 'Next set: $target',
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
        child: AppButton.quiet(
          prefix: FLucideIcons.plus,
          label: 'Add exercise',
          onPress: onPress,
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
