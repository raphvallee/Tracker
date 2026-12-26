// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/split_share.dart';

import '../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  test('no new record takes a deleted id, after a restart either', () async {
    const schemas = [
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ];
    var isar = await openTestIsar(schemas, name: 'deleted_ids');
    var repo = TrackerRepository(isar);
    Exercise exercise(String title) => Exercise(
      title: title,
      primaryMuscle: [Muscle.chest],
      equipment: [Equipment.machine],
    );
    WorkoutSplit split(String title) =>
        WorkoutSplit(title: title, order: 0, splitDays: const []);

    final exerciseId = await repo.exercises.put(exercise('Old press'));
    final gymId = await repo.gyms.put(Gym(name: 'Hotel'));
    final splitId = await repo.splits.put(split('Old split'));
    final homeId = await repo.gyms.put(
      Gym(
        name: 'Home',
        perExerciseMultipliers: [
          GymExerciseMultiplier(exerciseId: exerciseId, manual: true),
        ],
        machineSetups: [
          GymMachineSetup(exerciseId: exerciseId, note: 'Seat 4'),
        ],
        unavailableExercises: [exerciseId],
      ),
    );
    await repo.exercises.delete(exerciseId);
    final home = (await repo.gyms.getById(homeId))!;
    expect(home.perExerciseMultipliers, isEmpty);
    expect(home.machineSetups, isEmpty);
    expect(home.unavailableExercises, isEmpty);
    await repo.gyms.delete(gymId);
    await repo.gyms.delete(homeId);
    await repo.splits.delete(splitId);

    // A restart: Isar counts again from what is stored.
    final directory = isar.directory!;
    await isar.close();
    isar = await Isar.open(
      [...schemas, IdMarkSchema],
      directory: directory,
      name: 'deleted_ids',
    );
    repo = TrackerRepository(isar);

    expect(await repo.exercises.put(exercise('New press')), exerciseId + 1);
    // And the next one counts on from what is stored now.
    expect(await repo.exercises.put(exercise('Another')), exerciseId + 2);
    expect(await repo.gyms.put(Gym(name: 'New gym')), homeId + 1);
    final imported = await importSplits(
      repo,
      await planImport(repo, SplitBundle.of([split('Shared')], const {})),
    );
    expect(imported, [splitId + 1]);

    // A backup from another phone names a split that was deleted there.
    await restoreByReplacing(
      repo,
      Backup(
        exportedAt: DateTime(2026),
        exercises: const [],
        gyms: const [],
        splits: const [],
        sessions: [
          WorkoutSession(
            title: 'Orphan',
            startTime: DateTime(2026, 1, 1, 9),
            endTime: DateTime(2026, 1, 1, 10),
            splitId: 40,
            gymId: 30,
          )..id = 1,
        ],
      ),
    );
    expect(await repo.splits.put(split('After restore')), 41);
    expect(await repo.gyms.put(Gym(name: 'After restore')), 31);

    // A database from before the mark: only its records name deleted ids.
    await repo.sessions.put(
      WorkoutSession(
        title: 'Old',
        startTime: DateTime(2026, 2, 1, 9),
        endTime: DateTime(2026, 2, 1, 10),
        splitId: 60,
        gymId: 50,
        sets: [
          WorkoutSet(
            exerciseId: 70,
            weight: 20,
            reps: 5,
            type: SetType.working,
            order: 0,
          ),
        ],
      ),
    );
    expect(await repo.splits.put(split('Later')), 61);
    expect(await repo.gyms.put(Gym(name: 'Later')), 51);
    expect(await repo.exercises.put(exercise('Later')), 71);
    await repo.gyms.put(Gym(name: 'Rows', unavailableExercises: [80]));
    expect(await repo.exercises.put(exercise('Last')), 81);

    // An id planned before another record took it is not written over.
    await expectLater(
      repo.putEverything(
        exercises: [exercise('New')..id = 100],
        splits: [split('Stale')..id = 61],
      ),
      throwsStateError,
    );
    expect((await repo.splits.getById(61))!.title, 'Later');
    expect(await repo.exercises.getById(100), isNull);

    await isar.close(deleteFromDisk: true);
  });
}
