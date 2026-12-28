import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/rep_mode.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// The rep target new planned sets start with: the Settings defaults.
SetTarget defaultSetTarget(SettingsState settings) =>
    settings.defaultRepMode == RepMode.fixed
    ? SetTarget(settings.defaultReps)
    : SetTarget(settings.defaultRepRangeMin, settings.defaultRepRangeMax);

SetTarget defaultSetTargetOf(BuildContext context) => defaultSetTarget(
  settingsOf(context, DisplaySetting.defaultTarget) ?? SettingsState(),
);

/// What planned sets ask for instead when the exercise doing them goes from
/// reps to time ([to] true) or back; null when its kind stays.
SetTarget? retargetFor(
  BuildContext context, {
  required bool from,
  required bool to,
}) => from == to
    ? null
    : to
    ? timedSetTarget
    : defaultSetTargetOf(context);

/// The gym a new workout starts at: the home (primary) gym, unless another
/// one was picked for this workout ([pickedGymId]); the first gym when none
/// is home, null when no gym is saved.
Gym? startGymOf(List<Gym> gyms, int? pickedGymId) {
  if (gyms.isEmpty) return null;
  for (final gym in gyms) {
    if (gym.id == pickedGymId) return gym;
  }
  for (final gym in gyms) {
    if (gym.isPrimary) return gym;
  }
  return gyms.first;
}

/// The exercises (with their planned sets) a workout of [split]'s day at
/// [dayIndex] follows. [names] titles exercises by id.
List<PlanExercise> planOf(
  WorkoutSplit split,
  int dayIndex,
  Map<int, String> names, {
  SetTarget fallback = const SetTarget(8, 12),
}) {
  // A shared or restored split may list an exercise twice.
  final exercises = [
    for (final item in oneRowPerExercise(
      split.splitDays[dayIndex].exercises,
      emptySet: fallback.toPlanned(0),
    ))
      ExerciseDraft.fromItem(item, fallback: fallback),
  ];
  bool supersetWithNext(int i) =>
      exercises[i].supersetWithNext && i < exercises.length - 1;
  return [
    for (final (i, exercise) in exercises.indexed)
      if (exercise.pattern case final pattern?)
        PlanExercise.open(
          pattern,
          order: i,
          sets: [
            for (final (k, set) in exercise.sets.indexed) set.toPlanned(k),
          ],
          restSeconds: ownRest(exercise.restSeconds),
          supersetWithNext: supersetWithNext(i),
        )
      else
        PlanExercise(
          exerciseId: exercise.exerciseId ?? 0,
          name: exercise.nameWith((id) => names[id] ?? unknownExerciseName),
          order: i,
          sets: [
            for (final (k, set) in exercise.sets.indexed) set.toPlanned(k),
          ],
          restSeconds: ownRest(exercise.restSeconds),
          supersetWithNext: supersetWithNext(i),
          variantId: exercise.variantId,
        ),
  ];
}

/// Gives every variant [plan] asks for a machine at [gymId], so its sets can
/// name one from the first. Without it the workout asks which variant it is.
Future<void> placePlannedVariants(
  BuildContext context,
  List<PlanExercise> plan,
  int? gymId,
) async {
  try {
    await RepositoryScope.maybeOf(context)?.exercises.placeVariants([
      for (final row in plan)
        if (!row.isOpen)
          (
            exerciseId: row.exerciseId,
            picked: row.machineId,
            planned: row.plannedVariant,
          ),
    ], gymId);
  } catch (error, stackTrace) {
    // It never keeps a workout from starting or moving.
    AppLog.error('place-variants', error, stackTrace);
  }
}

/// Changes the gym of the running workout. Its sets keep the variant they
/// were done on ([ExerciseRepository.followGym]).
Future<void> moveWorkoutTo(BuildContext context, Gym gym) async {
  final cubit = context.read<WorkoutCubit>();
  final repo = RepositoryScope.maybeOf(context);
  var moved = const <(int, int?), int>{};
  try {
    moved =
        await repo?.exercises.followGym(
          [for (final set in cubit.state.sets) (set.exerciseId, set.machineId)],
          from: cubit.state.gymId,
          to: gym.id,
        ) ??
        moved;
  } catch (error, stackTrace) {
    AppLog.error('move-workout', error, stackTrace);
  }
  if (!context.mounted) return;
  await placePlannedVariants(context, cubit.state.plan, gym.id);
  cubit.setGym(gym, moved: moved);
}

/// After a long break, asks whether this workout starts a new training block
/// and does what was answered; either answer settles it until the next long
/// break. False when the sheet was closed without one: nothing starts then,
/// and the next start asks again.
Future<bool> _settleBlock(BuildContext context) async {
  final settings = SettingsCubit.maybeOf(context);
  final repo = RepositoryScope.maybeOf(context);
  if (settings == null || repo == null) return true;
  // Unscoped: the break is measured from the latest workout of all.
  final DateTime? lastWorkout;
  try {
    lastWorkout = repo.sessions.getStartTimesSync().firstOrNull;
  } catch (error, stackTrace) {
    // The question is extra: it never keeps a workout from starting.
    AppLog.error('settle-block', error, stackTrace);
    return true;
  }
  final now = DateTime.now();
  if (lastWorkout == null ||
      !suggestsNewBlock(
        lastWorkout: lastWorkout,
        blockStart: settings.state.blockStart,
        dismissedAt: settings.state.blockPromptDismissedAt,
        now: now,
      )) {
    return true;
  }
  final weeks = calendarDaysBetween(lastWorkout, now) ~/ 7;
  final startBlock = await askInSheet(
    context,
    title: '${plural('week', weeks)} since your last workout',
    message:
        'Start a new training block? Graphs, PRs and suggested weights '
        'start over from today. Past workouts stay in History.',
    confirmLabel: 'Start new block',
    cancelLabel: 'Keep my current progress',
  );
  if (startBlock == null) return false;
  if (startBlock) {
    settings.startTrainingBlock(start: DateTime.now());
  } else {
    settings.dismissBlockPrompt();
  }
  return true;
}

/// Starts [split]'s day at [dayIndex], at the home gym or the one
/// picked for this workout, and shows its exercise list in the Workout tab.
Future<void> startSplitDay(
  BuildContext context, {
  required WorkoutSplit split,
  required int dayIndex,
  required Map<int, String> names,
}) async {
  final cubit = context.read<WorkoutCubit>();
  if (dayIndex < 0 || dayIndex >= split.splitDays.length) return;
  final fallback = defaultSetTargetOf(context);
  if (!await _settleBlock(context) || !context.mounted) return;
  final gyms = await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? [];
  if (!context.mounted) return;
  final gym = startGymOf(gyms, cubit.state.nextGymId);
  final exercises = planOf(split, dayIndex, names, fallback: fallback);
  await placePlannedVariants(context, exercises, gym?.id);
  // Never clobber an active session: it would drop every logged set.
  if (!context.mounted || cubit.state.isInProgress) return;
  cubit.startPlanWorkout(
    title: split.splitDays[dayIndex].title,
    splitTitle: split.title,
    splitId: split.id,
    splitDayId: split.splitDays[dayIndex].id,
    gym: gym,
    exercises: exercises,
  );
  HomePageSingleton().changeTab(TabName.currentWorkout);
}

/// Starts a workout with no plan, at the home gym or the one picked for this
/// workout.
Future<void> startFreeWorkout(BuildContext context) async {
  final cubit = context.read<WorkoutCubit>();
  if (!await _settleBlock(context) || !context.mounted) return;
  final gyms = await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? [];
  if (!context.mounted || cubit.state.isInProgress) return;
  cubit.startWorkout(gym: startGymOf(gyms, cubit.state.nextGymId));
  HomePageSingleton().changeTab(TabName.currentWorkout);
}
