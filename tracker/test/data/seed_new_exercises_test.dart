// One Isar-backed case per file: see docs/internals/14_isar-tests.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../testing/fakes/in_memory_storage.dart';
import '../../testing/test_helpers.dart';

void main() {
  late Isar isar;

  setUpAll(initIsarCore);

  setUp(() async {
    isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ], name: 'seed_new_exercises');
  });

  tearDown(() => isar.close());

  test(
    'an existing library gets new built-in exercises exactly once',
    () async {
      final repo = TrackerRepository(isar);
      final storage = InMemoryStorage();
      final ownId = await repo.exercises.put(
        Exercise(
          title: 'smith squat',
          primaryMuscle: [Muscle.glutes],
          equipment: [Equipment.machine],
        ),
      );

      await seedExercisesIfNeeded(repo);
      await addNewSeedExercises(repo, storage);

      final added = await repo.exercises.getAll();
      expect(
        added.map((e) => e.title),
        containsAll(['Machine Preacher Curl', 'Smith Incline Bench Press']),
      );
      final squats = added.where((e) => e.title.toLowerCase() == 'smith squat');
      expect(squats.single.id, ownId);
      expect(squats.single.primaryMuscle, [Muscle.glutes]);

      final removed = added.firstWhere((e) => e.title == 'Smith Shrug');
      await repo.exercises.delete(removed.id);
      await addNewSeedExercises(repo, storage);
      expect(await repo.exercises.getAll(), hasLength(added.length - 1));
    },
  );
}
