// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../testing/test_helpers.dart';

void main() {
  late Isar isar;
  late TrackerRepository repo;

  setUpAll(initIsarCore);

  setUp(() async {
    isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ], name: 'retarget_exercise');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test(
    'switching a stored exercise rewrites the splits that plan it',
    () async {
      final exercise = Exercise(
        title: 'Plank',
        primaryMuscle: const [],
        equipment: const [],
      );
      exercise.id = await repo.exercises.put(exercise);
      await repo.splits.put(
        WorkoutSplit(
          splitDays: [
            WorkoutSplitDay(
              exercises: [
                ExerciseItem(
                  exerciseId: exercise.id,
                  sets: [PlannedSet(minReps: 8, maxReps: 12)],
                ),
              ],
            ),
          ],
        ),
      );

      await repo.retargetExercise(exercise..timed = true, const SetTarget(30));

      expect((await repo.exercises.getById(exercise.id))!.timed, isTrue);
      final split = (await repo.splits.getAll()).single;
      final set = split.splitDays.single.exercises.single.sets.single;
      expect((set.minReps, set.maxReps), (30, null));
    },
  );
}
