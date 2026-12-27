// One Isar-backed case per file (docs/internals/14_isar-tests.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('picking another machine converts the weight and logs on it', (
    tester,
  ) async {
    useTallWindow(tester);
    late TrackerRepository repo;
    late int press;
    late Gym home;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        WorkoutSessionSchema,
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
      ], name: 'workout_machine');
      repo = TrackerRepository(isar);
      final homeId = await repo.gyms.put(
        Gym(name: 'Iron Temple', isPrimary: true),
      );
      home = (await repo.gyms.getById(homeId))!;
      press = await repo.exercises.put(
        Exercise(
          title: 'Chest Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.machine],
          machines: [
            ExerciseMachine(
              id: 1,
              name: 'Old stack',
              gymId: homeId,
              isBaseline: true,
            ),
            ExerciseMachine(
              id: 2,
              name: 'Plate press',
              gymId: homeId,
              factor: 0.8,
              samples: 4,
            ),
            ExerciseMachine(id: 3, name: 'New cable', gymId: homeId),
          ],
        ),
      );
      await repo.sessions.put(
        WorkoutSession(
          title: 'Push',
          startTime: DateTime.now().subtract(const Duration(days: 5)),
          gymId: homeId,
          sets: [
            WorkoutSet(exerciseId: press, machineId: 1, weight: 80, reps: 10),
          ],
        ),
      );
    });

    final app = await pumpRealApp(tester, repo);
    app.settings.setUnit(WeightUnit.kilograms);
    app.workout
      ..startWorkout(gym: home)
      ..addExercise(exerciseId: press, name: 'Chest Press');
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(2);
    await pumpUntil(tester, find.text('Chest Press'));
    await tester.tap(find.text('Chest Press').first);

    // It opens on the one used last time.
    await pumpUntil(tester, find.text('Log 80 kg × 10'));
    await tester.tap(find.text('Change'));
    await pumpUntil(tester, find.text('Which machine?'));
    // The sheet has to be in place to be tapped.
    await pumpRounds(tester, 6);
    expect(find.text('≈ 100 kg'), findsOneWidget);
    expect(find.text('No weight yet'), findsOneWidget);
    await tester.tap(find.text('Plate press'));

    await pumpUntil(tester, find.text('Log 100 kg × 10'));
    await tester.tap(find.text('Log 100 kg × 10'));
    await pumpRounds(tester);
    expect(app.workout.state.sets.single.machineId, 2);
  });
}
