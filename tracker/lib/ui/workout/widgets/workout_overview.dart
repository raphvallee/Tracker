import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/swap_style.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/core/ui/motion.dart';

import 'block_previous.dart';
import 'choose_exercise_page.dart';
import 'elapsed_clock.dart';
import 'exercise_at_gym.dart';
import 'exercise_page.dart';
import 'exercise_picker_page.dart';
import 'finish_workout.dart';
import 'gym_picker.dart';
import 'plan_bar.dart';
import 'swap_exercise.dart';
import 'swap_parts.dart';
import 'workout_dock.dart';
import 'workout_entries.dart';

export 'workout_entries.dart';

class _Overview {
  _Overview(WorkoutState state, this.missing, this.style)
    : title = state.planTitle ?? 'Free workout',
      gymId = state.gymId,
      gymName = state.gymName,
      startTime = state.startTime ?? DateTime.now(),
      isPlan = state.planTitle != null,
      entries = workoutEntries(state),
      swapping = state.swapping,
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
  final SwapStyle style;

  /// The row opened on what to do in its place ([SwapStyle.list]).
  final int? swapping;

  /// Nothing is logged for [entry] and the gym does not have it: it waits
  /// to be replaced.
  bool isMissing(WorkoutEntry entry) =>
      entry.listed &&
      entry.sets.isEmpty &&
      missing.contains(entry.exercise.exerciseId);

  /// The exercise whose row is open on the choice of another one: the one
  /// asked for, else the next one up when the gym does not have it.
  WorkoutEntry? get open {
    if (style != SwapStyle.list) return null;
    for (final entry in entries) {
      if (entry.exercise.exerciseId == swapping &&
          entry.listed &&
          entry.sets.isEmpty) {
        return entry;
      }
    }
    final next = upNext;
    return next != null && isMissing(next) ? next : null;
  }

  ({int done, int total}) get progress => plannedProgress(entries);

  /// The plan exercise to do next: the first one with planned sets left.
  int? get current {
    if (!isPlan) return null;
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].planned > 0 && !entries[i].isDone) return i;
    }
    return null;
  }

  /// The exercise the dock's Continue opens: the plan's current one; in a
  /// free workout the exercise just added, until its first set is logged.
  WorkoutEntry? get upNext {
    final at = current;
    if (at != null) return entries[at];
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

class _WorkoutOverviewState extends State<WorkoutOverview> {
  /// What is selected in the open row, for the dock to use.
  final _picked = ValueNotifier<RowPick?>(null);

  @override
  void dispose() {
    _picked.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = swapStyleIn(context);
    return WithMissingExercises(
      gymId: context.select((WorkoutCubit cubit) => cubit.state.gymId),
      builder: (context, missing) => _overview(context, missing, style),
    );
  }

  Widget _overview(BuildContext context, Set<int> missing, SwapStyle style) {
    return BlocSelector<WorkoutCubit, WorkoutState, _Overview>(
      selector: (state) => _Overview(state, missing, style),
      builder: (context, overview) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Header(overview: overview),
          Expanded(
            child: MaxWidth(
              child: overview.entries.isEmpty
                  ? const _NoExercises()
                  : _ExerciseList(
                      overview: overview,
                      picked: _picked,
                      onAdd: () => _addExercise(context),
                    ),
            ),
          ),
          WorkoutDock(child: _nextStep(context, overview)),
        ],
      ),
    );
  }

  /// The one next step: the exercise to carry on with, Finish once the plan
  /// is done, and in a free workout the next exercise to add.
  Widget _nextStep(BuildContext context, _Overview overview) {
    final upNext = overview.upNext;
    if (overview.open case final open?) return _useInstead(context, open);
    if (upNext != null && overview.isMissing(upNext)) {
      return AccentButton(
        large: true,
        label: 'Replace ${upNext.exercise.name}',
        labelKey: ('replace', upNext.exercise.exerciseId),
        onPress: () => _replace(context, overview, upNext),
      );
    }
    if (upNext != null) {
      final prefill = SettingsCubit.maybeOf(context)?.state.prefillSets ?? true;
      // The set the page opens on rides on the side: "Set 3".
      return _WithPrevious(
        exerciseId: upNext.exercise.exerciseId,
        builder: (context, atGym) => AccentButton(
          large: true,
          label: upNext.exercise.isOpen
              ? 'Choose ${upNext.exercise.pattern!.inSentence}'
              : 'Continue ${upNext.exercise.name}',
          labelKey: ('continue', upNext.exercise.exerciseId),
          trailing: _nextSetName(upNext, prefill ? atGym?.previous : null),
          onPress: () =>
              pushTo<void>(context, workoutRowPage(upNext.exercise.exerciseId)),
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

  /// Uses what is selected in the open row in its exercise's place.
  Widget _useInstead(BuildContext context, WorkoutEntry open) {
    final id = open.exercise.exerciseId;
    return ValueListenableBuilder<RowPick?>(
      valueListenable: _picked,
      builder: (context, picked, _) {
        final exercise = picked?.forId == id ? picked?.exercise : null;
        return AccentButton(
          large: true,
          label: exercise == null
              ? 'Choose an exercise'
              : 'Use ${exercise.title}',
          labelKey: ('use', exercise?.id),
          onPress: exercise == null
              ? () => pushTo<void>(context, ChooseExercisePage(slotId: id))
              : () => swapTo(context, id, exercise),
        );
      },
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

/// Opens the choice of what to do in [entry]'s place, the way Settings say.
Future<void> _replace(
  BuildContext context,
  _Overview overview,
  WorkoutEntry entry,
) async {
  final row = entry.exercise;
  switch (overview.style) {
    case SwapStyle.menu:
      await pushTo<void>(context, ChooseExercisePage(slotId: row.exerciseId));
    case SwapStyle.sheet:
      await swapInSheet(context, row, missing: overview.isMissing(entry));
    case SwapStyle.list:
      context.read<WorkoutCubit>().setSwapping(row.exerciseId);
  }
}

/// Finish from the overview: an open exercise picked in the sheet opens
/// over it.
Future<void> _finish(BuildContext context) => finishWorkout(
  context,
  openExercise: (id) => pushTo<void>(context, workoutRowPage(id)),
);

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

  Widget _menu(BuildContext context) {
    final destructive = context.theme.colors.destructive;
    return FPopoverMenu.tiles(
      menuAnchor: .topRight,
      childAnchor: .bottomRight,
      menuBuilder: (menuContext, controller, _) => [
        .group(
          children: [
            .tile(
              prefix: const Icon(FLucideIcons.mapPin),
              title: const Text('Change gym'),
              onPress: () {
                controller.hide();
                _changeGym(context);
              },
            ),
            .tile(
              prefix: Icon(FLucideIcons.trash2, color: destructive),
              title: Text(
                'Discard workout',
                style: TextStyle(color: destructive),
              ),
              onPress: () {
                controller.hide();
                _discard(context);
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
  }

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
      noteOf: overview.style == SwapStyle.list
          ? (gym) => gymLacks(gym, [
              for (final entry in overview.entries)
                if (entry.sets.isEmpty) entry.exercise,
            ])
          : null,
    );
    if (picked is Gym) cubit.setGym(picked);
  }

  Future<void> _discard(BuildContext context) async {
    final cubit = context.read<WorkoutCubit>();
    if (await confirmDiscardWorkout(context) && context.mounted) {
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
  const _ExerciseList({
    required this.overview,
    required this.picked,
    required this.onAdd,
  });

  final _Overview overview;
  final ValueNotifier<RowPick?> picked;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<WorkoutCubit>();
    final current = overview.current;
    final entries = overview.entries;
    final reorderable = entries.where((entry) => entry.listed).length;
    final figures = entries.any((entry) => entry.exercise.pattern != null);
    // Straight on the page: the red never shows at rest, and the row's own
    // background slides over it.
    final surface = context.theme.colors.background;
    final open = overview.open;
    final keys = _rowKeys(entries);
    return ReorderableListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      buildDefaultDragHandles: false,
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
        for (final (index, entry) in entries.indexed)
          // Removed the way a set is: the first swipe opens the row on a red
          // Delete, the second slides it out, and it resists past each of
          // them. The difference is that an exercise asks first, because its
          // logged sets go with it.
          SwipeToDelete(
            key: keys[index],
            canDelete: true,
            confirm: () => _confirmRemove(context, entry),
            onDelete: () => cubit.removeExercise(entry.exercise.exerciseId),
            surface: surface,
            child: ReorderableDelayedDragStartListener(
              index: index,
              enabled: entry.listed,
              child: _row(
                context,
                entry,
                isOpen: entry.exercise.exerciseId == open?.exercise.exerciseId,
                figures: figures,
                tile: _EntryTile(
                  index: index,
                  entry: entry,
                  isCurrent: index == current,
                  figures: figures,
                  onOpen: () => pushTo<void>(
                    context,
                    workoutRowPage(entry.exercise.exerciseId),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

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

  /// [tile], or while the exercise cannot be done here the row to replace
  /// it in, open on the choice when [isOpen].
  Widget _row(
    BuildContext context,
    WorkoutEntry entry, {
    required bool isOpen,
    required bool figures,
    required Widget tile,
  }) {
    final row = entry.exercise;
    final missing = overview.isMissing(entry);
    if (!missing && !isOpen && row.swappedFrom == null) return tile;
    final cubit = context.read<WorkoutCubit>();
    final gymId = overview.gymId;
    return AnimatedSwap(
      child: KeyedSubtree(
        key: ValueKey((row.exerciseId, missing || isOpen)),
        child: !missing && !isOpen
            ? tile
            : MissingExerciseRow(
                name: row.name,
                reason: !missing
                    ? 'Taken, do this instead:'
                    : 'Not at ${overview.gymName ?? 'this gym'}'
                          '${isOpen ? ', do this instead:' : ''}',
                leadingWidth: figures ? 40 : 24,
                onReplace: () => _replace(context, overview, entry),
                options: !isOpen
                    ? null
                    : RowSwapOptions(
                        key: ValueKey(row.exerciseId),
                        row: row,
                        gymId: gymId,
                        missing: missing,
                        picked: picked,
                        onMore: () => pushTo<void>(
                          context,
                          ChooseExercisePage(slotId: row.exerciseId),
                        ),
                        onKeep: () {
                          cubit.setSwapping(null);
                          if (!missing || gymId == null) return;
                          setExerciseAvailable(
                            context,
                            gymId: gymId,
                            exerciseId: row.exerciseId,
                            available: true,
                          );
                        },
                      ),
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
  });

  final int index;
  final WorkoutEntry entry;
  final bool isCurrent;

  /// The workout plans movements: every row leaves their figures' room.
  final bool figures;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final changes = Motion.of(context, Motion.state);
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final Widget subtitle;
    if (entry.isDone) {
      final best = _bestSet(entry.sets);
      final movement = entry.exercise.pattern?.inSentence;
      subtitle = Text(
        best == null
            ? 'Done'
            : '${movement == null ? 'Best set' : 'For $movement, best'} '
                  '${formatWeight(context, best.weight)} × '
                  '${formatReps(best.reps)}',
        style: muted,
      );
    } else if (entry.exercise.isOpen) {
      subtitle = Text(
        isCurrent ? 'Choose your exercise' : _upcomingDetail(entry),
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
          final detail = _upcomingDetail(entry);
          // Converted from another gym's machine: about that much here.
          final about = atGym?.conversion == null ? '' : '≈ ';
          final carried = carryOverLabel(atGym?.previous);
          return Text(
            top == null
                ? detail
                : carried == null
                ? '$detail, last $about${formatWeight(context, top.weight)} × '
                      '${formatReps(top.reps)}'
                : '$detail, ${carried[0].toLowerCase()}${carried.substring(1)}: '
                      '$about${formatWeight(context, top.weight)} × '
                      '${formatReps(top.reps)}',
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
              ? const Center(child: _DoneMark())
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
  static String _upcomingDetail(WorkoutEntry entry) {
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
    final reps = working.every((target) => target == working.first)
        ? '${working.first.label} ${working.first.unit}'
        : '${working.map((target) => target.label).join(', ')} reps';
    return warmups == 0 ? reps : '${plural('warm-up', warmups)}, then $reps';
  }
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

class _DoneMark extends StatelessWidget {
  const _DoneMark();

  @override
  Widget build(BuildContext context) {
    final accents = TrackerAccents.of(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(shape: BoxShape.circle, color: accents.live),
      child: Icon(FLucideIcons.check, size: 14, color: accents.liveForeground),
    );
  }
}

/// The row the exercise page opens [entry] on, named as its badge names it:
/// "Set 3", or "Warm-up". Null without a plan to count against.
String? _nextSetName(WorkoutEntry entry, PreviousPerformance? previous) {
  if (entry.planned == 0) return null;
  final index = entry.sets.length;
  final lead = leadingWarmupRows(entry.exercise.sets, previous);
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
    final prefill = SettingsCubit.maybeOf(context)?.state.prefillSets ?? true;
    return _WithPrevious(
      exerciseId: entry.exercise.exerciseId,
      builder: (context, loaded) {
        final index = entry.sets.length;
        final last = entry.sets.isEmpty ? null : entry.sets.last;
        final previous = prefill ? loaded?.previous : null;
        final lead = leadingWarmupRows(entry.exercise.sets, previous);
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
            'Next set ${formatWeight(context, weight)} × ${formatReps(reps)}',
            style: style,
          );
        }
        final planned = plannedForRow(index, entry.exercise.sets, lead: lead);
        final target = planned == null
            ? null
            : SetTarget.fromPlanned(planned).description;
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
