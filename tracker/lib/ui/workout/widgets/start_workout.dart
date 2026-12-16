import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/rep_mode.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// The rep target new planned sets start with: the Settings defaults.
SetTarget defaultSetTarget(SettingsState settings) =>
    settings.defaultRepMode == RepMode.fixed
    ? SetTarget(settings.defaultReps)
    : SetTarget(settings.defaultRepRangeMin, settings.defaultRepRangeMax);

SetTarget defaultSetTargetOf(BuildContext context) =>
    defaultSetTarget(SettingsCubit.maybeOf(context)?.state ?? SettingsState());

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
  final day = SplitDraft.fromSplit(split, fallback: fallback).days[dayIndex];
  return [
    for (final (i, exercise) in day.exercises.indexed)
      if (exercise.pattern case final pattern?)
        PlanExercise.open(
          pattern,
          order: i,
          sets: [
            for (final (k, set) in exercise.sets.indexed) set.toPlanned(k),
          ],
          restSeconds: ownRest(exercise.restSeconds),
        )
      else
        PlanExercise(
          exerciseId: exercise.exerciseId ?? 0,
          name: exercise.nameWith((id) => names[id] ?? 'Exercise $id'),
          order: i,
          sets: [
            for (final (k, set) in exercise.sets.indexed) set.toPlanned(k),
          ],
          restSeconds: ownRest(exercise.restSeconds),
        ),
  ];
}

/// Starts [split]'s day at [dayIndex] at once, at the home gym or the one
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
  final gyms = await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? [];
  // Never clobber an active session: it would drop every logged set.
  if (!context.mounted || cubit.state.isInProgress) return;
  cubit.startPlanWorkout(
    title: split.splitDays[dayIndex].title,
    splitTitle: split.title,
    splitId: split.id,
    splitDayIndex: dayIndex,
    gym: startGymOf(gyms, cubit.state.nextGymId),
    exercises: planOf(split, dayIndex, names, fallback: fallback),
  );
  HomePageSingleton().changeTab(TabName.currentWorkout);
}

/// Starts a workout with no plan, at the home gym or the one picked for this
/// workout.
Future<void> startEmptyWorkout(BuildContext context) async {
  final cubit = context.read<WorkoutCubit>();
  final gyms = await RepositoryScope.maybeOf(context)?.gyms.getAll() ?? [];
  if (!context.mounted || cubit.state.isInProgress) return;
  cubit.startWorkout(gym: startGymOf(gyms, cubit.state.nextGymId));
  HomePageSingleton().changeTab(TabName.currentWorkout);
}
