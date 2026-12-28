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
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';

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
    ], name: 'backup_add');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test('adding a backup keeps what is here and adds what is not', () async {
    final squat = await repo.exercises.put(
      Exercise(
        title: 'Squat',
        primaryMuscle: [Muscle.quadriceps],
        equipment: [Equipment.barbell],
      ),
    );
    await repo.sessions.put(
      WorkoutSession(
        startTime: DateTime(2026, 11, 10, 18),
        sets: [WorkoutSet(exerciseId: squat, weight: 100, reps: 5)],
      ),
    );

    final backup = Backup(
      exportedAt: DateTime(2026, 11, 17),
      exercises: [
        Exercise(
          title: 'squat',
          primaryMuscle: [Muscle.quadriceps],
          equipment: [Equipment.barbell],
        )..id = 1,
        Exercise(
          title: 'Row',
          primaryMuscle: [Muscle.lats],
          equipment: [Equipment.cable],
        )..id = 2,
      ],
      gyms: const [],
      splits: const [],
      sessions: [
        // Already here.
        WorkoutSession(
          startTime: DateTime(2026, 11, 10, 18),
          sets: [WorkoutSet(exerciseId: 1, weight: 100, reps: 5)],
        )..id = 1,
        WorkoutSession(
          startTime: DateTime(2026, 11, 12, 18),
          sets: [
            WorkoutSet(exerciseId: 1, weight: 105, reps: 5),
            WorkoutSet(exerciseId: 2, weight: 50, reps: 10, order: 1),
          ],
        )..id = 2,
      ],
    );

    final merge = await restoreByAdding(repo, backup);
    expect(merge.skippedSessions, 1);

    final exercises = await repo.exercises.getAll();
    expect(exercises.map((e) => e.title), ['Squat', 'Row']);
    final sessions = await repo.sessions.getAll();
    expect(sessions, hasLength(2));
    final added = sessions.firstWhere((s) => s.startTime.day == 12);
    expect(added.sets.map((s) => s.exerciseId), [squat, exercises.last.id]);

    // A second time adds nothing.
    final again = await restoreByAdding(repo, backup);
    expect(again.isEmpty, isTrue);
    expect(await repo.sessions.getAll(), hasLength(2));

    // Other numbers for a workout that is here only land when chosen, and on
    // the stored one.
    backup.sessions.first.sets.single.weight = 102.5;
    expect((await restoreByAdding(repo, backup)).isEmpty, isTrue);
    await restoreByAdding(
      repo,
      backup,
      choices: const ImportChoices().withPick([
        (kind: ImportKind.workout, id: 1),
      ], ImportPick.theirs),
    );
    final stored = await repo.sessions.getAll();
    expect(stored, hasLength(2));
    final changed = stored.firstWhere((s) => s.startTime.day == 10);
    expect(changed.sets.single.weight, 102.5);
  });
}
