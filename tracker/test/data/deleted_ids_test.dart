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

    await isar.close(deleteFromDisk: true);
  });
}
