// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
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
    ], name: 'backup_replace');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test('export then replace brings back exactly what was exported', () async {
    final squat = await repo.exercises.put(
      Exercise(
        title: 'Squat',
        primaryMuscle: [Muscle.quadriceps],
        equipment: [Equipment.barbell],
      ),
    );
    final gym = await repo.gyms.put(Gym(name: 'Home', isPrimary: true));
    await repo.splits.put(WorkoutSplit(title: 'Legs'));
    await repo.sessions.put(
      WorkoutSession(
        startTime: DateTime(2026, 11, 10, 18),
        gymId: gym,
        sets: [WorkoutSet(exerciseId: squat, weight: 100, reps: 5, rpe: 8)],
      ),
    );
    final zip = backupArchive(await readBackup(repo));

    // Things change after the backup.
    await repo.exercises.put(
      Exercise(
        title: 'Lunge',
        primaryMuscle: [Muscle.glutes],
        equipment: [Equipment.dumbbell],
      ),
    );
    await repo.sessions.put(WorkoutSession(startTime: DateTime(2026, 11, 12)));

    await restoreByReplacing(repo, readBackupFile(zip));

    final exercises = await repo.exercises.getAll();
    expect(exercises.map((e) => (e.id, e.title)), [(squat, 'Squat')]);
    final sessions = await repo.sessions.getAll();
    expect(sessions, hasLength(1));
    expect(sessions.single.gymId, gym);
    expect(sessions.single.sets.single.weight, 100);
    expect(sessions.single.sets.single.rpe, 8);
    expect(sessions.single.startTime, DateTime(2026, 11, 10, 18));
    expect((await repo.splits.getAll()).single.title, 'Legs');

    // A backup without exercises leaves none, at the next launch too.
    await restoreByReplacing(
      repo,
      Backup(
        exportedAt: DateTime(2026, 11, 13),
        exercises: const [],
        gyms: const [],
        splits: const [],
        sessions: const [],
      ),
    );
    await seedExercisesIfNeeded(repo);
    expect(await repo.exercises.getAll(), isEmpty);
  });
}
