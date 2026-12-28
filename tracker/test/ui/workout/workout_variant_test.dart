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
import 'package:tracker/domain/services/gym_equivalence.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('a variant added mid-workout takes no weight and no set', (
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
      ], name: 'workout_variant');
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
        ),
      );
      await repo.sessions.put(
        WorkoutSession(
          title: 'Push',
          startTime: DateTime.now().subtract(const Duration(days: 5)),
          gymId: homeId,
          sets: [WorkoutSet(exerciseId: press, weight: 80, reps: 10)],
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
    await pumpUntil(tester, find.text('Log 80 kg × 10'));
    await tester.tap(find.text('Log 80 kg × 10'));
    await pumpRounds(tester);

    await tester.tap(find.byIcon(FLucideIcons.ellipsis).last);
    await pumpUntil(tester, find.text('New variant'));
    await pumpRounds(tester, 6);
    await tester.tap(find.text('New variant'));
    await pumpUntil(
      tester,
      find.text('Your 1 workout so far becomes Variant 1'),
    );
    await pumpRounds(tester, 6);
    await tester.tap(find.text('Add variant'));

    await pumpUntil(
      tester,
      find.text('First time on this variant, so no weight is suggested.'),
    );
    await pumpRounds(tester, 6);
    expect(find.textContaining('Log 80 kg'), findsNothing);

    late Exercise now;
    await runWithApp(
      tester,
      () async => now = (await repo.exercises.getById(press))!,
    );
    final state = app.workout.state;
    expect(
      variantOf(
        now,
        machineSlotOf(
          now,
          machineId: state.sets.single.machineId,
          gymId: home.id,
        ),
      )?.name,
      'Variant 1',
    );
    expect(
      variantOf(now, (
        machineId: state.plan.single.machineId,
        gymId: null,
      ))?.name,
      'Variant 2',
    );
    // The set logged before says which one it was on.
    expect(find.text('Variant 1'), findsOneWidget);
  });
}
