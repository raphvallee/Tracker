// One Isar-backed case per file (docs/internals/14_isar-tests.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

import '../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  test('a second machine keeps the sets of the first apart', () async {
    final isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
    ], name: 'isar_exercise_machines');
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
    final start = DateTime(2026, 6, 1);
    WorkoutSession session(int day, double weight, int? machineId) =>
        WorkoutSession(
          startTime: start.add(Duration(days: day)),
          gymId: home,
          sets: [
            WorkoutSet(
              exerciseId: id,
              machineId: machineId,
              weight: weight,
              reps: 10,
            ),
          ],
        );
    await repo.sessions.putAll([
      for (var day = 0; day <= 60; day += 3) session(day, 80, null),
    ]);
    await repo.gyms.setMachineSetup(home, id, 'Seat 4');

    final plates = (await repo.exercises.addMachine(
      id,
      name: 'Plates',
      loading: MachineLoading.plates,
      gymId: home,
    ))!;
    var press = (await repo.exercises.getById(id))!;
    final first = press.machines.firstWhere((machine) => machine.earlier);
    expect(press.machines, hasLength(2));
    // What was there before is still the one that opens, with its note.
    expect(await repo.sessions.getLastMachine(press, home), first.id);
    expect(
      setupNoteOf(
        (await repo.gyms.getById(home))!,
        id,
        setupId: setupIdOf(first),
      ),
      'Seat 4',
    );

    await repo.sessions.put(session(40, 100, plates));
    await refreshGymFactors(repo, now: start.add(const Duration(days: 61)));
    press = (await repo.exercises.getById(id))!;
    final gyms = await repo.gyms.getAll();
    expect(baselineSlotOf(press, gyms), (machineId: first.id, gymId: null));
    expect(
      machineFactorOf(press, gyms, (machineId: plates, gymId: null)).value,
      closeTo(0.8, 0.001),
    );
    final last = await repo.sessions.getPreviousPerformanceWhere(
      press,
      (slot) => slot == (machineId: plates, gymId: null),
    );
    expect(last!.topSet(timed: false)!.weight, 100);

    // Both were logged on, so neither can go; an unused one can.
    expect(await repo.exercises.removeMachine(id, plates), isFalse);
    expect(await repo.exercises.removeMachine(id, first.id), isFalse);
    final cable = (await repo.exercises.addMachine(
      id,
      name: 'Cable',
      loading: MachineLoading.cable,
      gymId: home,
    ))!;
    expect(await repo.exercises.removeMachine(id, cable), isTrue);
    expect((await repo.exercises.getById(id))!.machines, hasLength(2));
  });
}
