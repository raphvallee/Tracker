// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';

void main() {
  late Isar isar;
  late TrackerRepository repo;
  late WorkoutCubit cubit;
  late FullStorage storage;

  setUpAll(initIsarCore);

  setUp(() async {
    HydratedBloc.storage = storage = FullStorage();
    isar = await openTestIsar([
      WorkoutSessionSchema,
      GymSchema,
      ExerciseSchema,
    ], name: 'workout_restore_saved');
    repo = TrackerRepository(isar);
    cubit = WorkoutCubit(repository: repo);
  });

  tearDown(() async {
    await cubit.close();
    await isar.close();
  });

  test('a saved workout is restored as History last had it', () async {
    cubit.startPlanWorkout(
      title: 'PPL · Push',
      exercises: [
        PlanExercise(
          exerciseId: 1,
          name: 'Bench Press',
          sets: [
            PlannedSet(minReps: 5),
            PlannedSet(order: 1, minReps: 5),
            PlannedSet(order: 2, minReps: 5),
          ],
        ),
      ],
    );
    final originalStart = cubit.state.startTime;
    cubit.logSet(
      exerciseId: 1,
      exerciseName: 'Bench Press',
      weight: 100,
      reps: 5,
    );
    await cubit.endWorkout();

    expect(cubit.state.isInProgress, isFalse);
    expect(cubit.state.savedSnapshot, isNotNull);
    expect(cubit.state.savedSessionId, isNotNull);

    await cubit.restoreSavedWorkout();

    expect(cubit.state.isInProgress, isTrue);
    expect(cubit.state.planTitle, 'PPL · Push');
    expect(cubit.state.plan.single.name, 'Bench Press');
    expect(cubit.state.sets.single.weight, 100);
    expect(cubit.state.sets.single.reps, 5);
    expect(cubit.state.savedSnapshot, isNull);
    expect(await repo.sessions.getAll(), isEmpty);

    await cubit.endWorkout();
    expect(cubit.state.isInProgress, isFalse);
    expect(cubit.state.savedSnapshot, isNotNull);
    final sessions = await repo.sessions.getAll();
    expect(sessions, hasLength(1));
    expect(sessions.single.sets, hasLength(1));
    expect(sessions.single.startTime, originalStart);

    // Edited in History: renamed, started earlier, the weight fixed, a set
    // added and an exercise the plan did not have.
    final start = originalStart!.subtract(const Duration(minutes: 10));
    final bench = sessions.single.sets.single..weight = 105;
    // The first one saved takes id 1, the bench press's.
    late int row;
    for (final title in ['Bench Press', 'Row']) {
      row = await repo.exercises.put(
        Exercise(
          title: title,
          primaryMuscle: [Muscle.lats],
          equipment: [Equipment.cable],
        ),
      );
    }
    await repo.sessions.put(
      sessions.single
        ..title = 'Heavy push'
        ..startTime = start
        ..sets = [
          bench,
          WorkoutSet(exerciseId: 1, weight: 100, reps: 4, order: 1),
          WorkoutSet(exerciseId: row, weight: 60, reps: 8, order: 2),
        ],
    );
    await cubit.restoreSavedWorkout();

    expect(cubit.state.name, 'Heavy push');
    expect(cubit.state.startTime, start);
    expect(cubit.state.sets.map((s) => s.weight), [105, 100, 60]);
    expect(cubit.state.sets.first.loggedAt, isNotNull);
    expect(cubit.state.plan.map((e) => e.name), ['Bench Press', 'Row']);
    expect(
      cubit.state.plan.first.sets,
      hasLength(3),
      reason: 'the added set was one of the two still open',
    );
    await cubit.endWorkout();
    final saved = (await repo.sessions.getAll()).single;
    expect(saved.title, 'Heavy push');
    expect(
      saved.endTime,
      sessions.single.endTime,
      reason: 'nothing was logged since it was restored',
    );

    // Its copy stays while the running one cannot be written, and is written
    // over in the end.
    storage.full = true;
    expect(await cubit.restoreSavedWorkout(), RestoreResult.restored);
    expect(await repo.sessions.getAll(), hasLength(1));
    storage.full = false;
    await cubit.endWorkout();
    expect(await repo.sessions.getAll(), hasLength(1));
  });
}
