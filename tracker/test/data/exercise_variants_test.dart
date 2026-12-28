// One Isar-backed case per file (docs/internals/14_isar-tests.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

import '../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  test('every set keeps its variant as variants and gyms change', () async {
    final isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ], name: 'isar_exercise_variants');
    addTearDown(() => isar.close(deleteFromDisk: true));
    final repo = TrackerRepository(isar);
    final id = await repo.exercises.put(
      Exercise(
        title: 'Chest Press',
        primaryMuscle: [Muscle.chest],
        equipment: [Equipment.machine],
      ),
    );
    final home = await repo.gyms.put(Gym(name: 'Home', isPrimary: true));
    final hotel = await repo.gyms.put(Gym(name: 'Hotel'));
    Future<int> log(int day, int gymId, int? machineId) => repo.sessions.put(
      WorkoutSession(
        startTime: DateTime(2026, 6, day),
        gymId: gymId,
        sets: [
          WorkoutSet(
            exerciseId: id,
            machineId: machineId,
            weight: 80,
            reps: 10,
          ),
        ],
      ),
    );
    Future<Exercise> press() async => (await repo.exercises.getById(id))!;
    Future<String?> variantAt(int sessionId) async {
      final session = (await repo.sessions.getById(sessionId))!;
      final exercise = await press();
      return variantOf(
        exercise,
        machineSlotOf(
          exercise,
          machineId: session.sets.single.machineId,
          gymId: session.gymId,
        ),
      )?.name;
    }

    final before = await log(1, home, null);
    final second = (await repo.exercises.addVariant(id, name: 'Converging'))!;
    // What was logged so far is the first one, and only at its gym.
    expect((await press()).variants.map((v) => v.name), [
      'Variant 1',
      'Converging',
    ]);
    expect(await variantAt(before), 'Variant 1');

    final atHotel = (await repo.exercises.placeVariant(id, second, hotel))!;
    expect(await repo.exercises.placeVariant(id, second, hotel), atHotel);
    final away = await log(3, hotel, atHotel);
    expect(await variantAt(away), 'Converging');

    // A workout moved to the other gym takes its variant along.
    final moved = await repo.exercises.followGym(
      [(id, null), (id, atHotel)],
      from: home,
      to: hotel,
    );
    expect(moved.keys, [(id, null)]);
    expect(
      variantOf(await press(), (
        machineId: moved.values.single,
        gymId: null,
      ))?.name,
      'Variant 1',
    );

    // Told to be the other one after all, it joins the one already there.
    final to = await repo.exercises.moveMachine(id, atHotel, 1);
    expect(to, moved.values.single);
    expect(await variantAt(away), 'Variant 1');

    await repo.splits.put(
      WorkoutSplit(
        title: 'Push',
        splitDays: [
          WorkoutSplitDay(
            title: 'Push',
            exercises: [
              ExerciseItem(exerciseId: id, variantId: second, sets: []),
            ],
          ),
        ],
      ),
    );
    expect(await repo.exercises.removeVariant(id, 1), isFalse);
    expect(await repo.exercises.removeVariant(id, second), isTrue);
    expect(
      (await repo.splits.getAll())
          .single
          .splitDays
          .single
          .exercises
          .single
          .variantId,
      isNull,
    );
    expect(await variantAt(before), 'Variant 1');
  });
}
