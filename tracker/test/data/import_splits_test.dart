// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_share.dart';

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
    ], name: 'import_splits');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test(
    'a shared split lands after the others, adding missing exercises',
    () async {
      await repo.exercises.put(
        Exercise(
          title: 'Bench Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.barbell],
        ),
      );
      await repo.splits.put(WorkoutSplit(title: 'PPL', order: 3));

      final bundle = parseSharedSplits(
        const SplitBundle(
          splits: [
            SharedSplit(
              title: 'PPL',
              days: [
                SharedDay(
                  title: 'Push',
                  items: [
                    SharedItem(exercise: 0, sets: [SharedSet(reps: 5)]),
                    SharedItem(
                      exercise: 1,
                      sets: [
                        SharedSet(reps: 12, warmup: true),
                        SharedSet(reps: 8, maxReps: 12),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
          exercises: [
            SharedExercise(
              title: 'bench press',
              primaryMuscles: [Muscle.chest],
            ),
            SharedExercise(
              title: 'Cable Y raise',
              primaryMuscles: [Muscle.sideDelts],
              equipment: [Equipment.cable],
            ),
          ],
        ).toCode(),
      );

      final plan = await planImport(repo, bundle);
      expect(plan.titles, ['PPL 2']);
      final ids = await importSplits(repo, plan);

      final exercises = await repo.exercises.getAll();
      expect(exercises.map((e) => e.title), ['Bench Press', 'Cable Y raise']);
      final raise = exercises.last;
      expect(raise.equipment, [Equipment.cable]);

      final split = (await repo.splits.getById(ids.single))!;
      expect(split.title, 'PPL 2');
      expect(split.order, 4);
      final items = split.splitDays.single.exercises;
      expect(items.map((e) => e.exerciseId), [exercises.first.id, raise.id]);
      expect(items.last.sets.first.isWarmup, isTrue);
      expect(items.last.sets.last.maxReps, 12);
    },
  );
}
