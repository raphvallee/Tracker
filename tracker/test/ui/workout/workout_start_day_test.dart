// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  testWidgets('the day due is open at home; a tap opens another day', (
    tester,
  ) async {
    useTallWindow(tester);
    late TrackerRepository repo;
    late WorkoutSplit split;
    late Gym home;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSessionSchema,
        WorkoutSplitSchema,
      ], name: 'workout_start_day');
      repo = TrackerRepository(isar);
      final bench = await repo.exercises.put(
        Exercise(
          title: 'Bench Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.barbell],
        ),
      );
      final row = await repo.exercises.put(
        Exercise(
          title: 'Barbell Row',
          primaryMuscle: [Muscle.lats],
          equipment: [Equipment.barbell],
        ),
      );
      await repo.gyms.put(Gym(name: 'Iron Temple', isPrimary: true, order: 0));
      home = Gym(name: 'Home', order: 1);
      await repo.gyms.put(home);
      split = WorkoutSplit(
        title: 'PPL',
        order: 0,
        splitDays: [
          WorkoutSplitDay(
            title: 'Push',
            exercises: [
              ExerciseItem(
                exerciseId: bench,
                sets: [
                  for (var i = 0; i < 3; i++)
                    PlannedSet(order: i, minReps: 8, maxReps: 12),
                ],
              ),
            ],
          ),
          WorkoutSplitDay(
            title: 'Pull',
            exercises: [
              ExerciseItem(exerciseId: row, sets: [PlannedSet(minReps: 10)]),
            ],
          ),
          WorkoutSplitDay(title: 'Legs'),
        ],
      );
      await repo.splits.put(split);
      // Push was trained yesterday, for 45 minutes: Pull is due.
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await repo.sessions.put(
        WorkoutSession(
          title: 'PPL · Push',
          startTime: yesterday,
          endTime: yesterday.add(const Duration(minutes: 45)),
          splitId: split.id,
          splitDayId: 1,
          sets: [
            WorkoutSet(exerciseId: bench, weight: 77.5, reps: 10),
            WorkoutSet(exerciseId: bench, weight: 80, reps: 8, order: 1),
          ],
        ),
      );
    });

    final app = await pumpRealApp(tester, repo);
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(2);
    await pumpUntil(tester, find.text('Start Pull'));
    // The row of days marks the one that was trained, not its neighbour.
    expect(
      find.byWidgetPredicate(
        (w) => w is FTappable && w.semanticsLabel == 'Push, yesterday',
      ),
      findsOneWidget,
    );

    // Tapping a day opens it in place; Start follows it and lands on the
    // exercise list.
    await tester.tap(find.text('Push'));
    await pumpUntil(tester, find.text('Start Push'));
    await tester.tap(find.text('Start Push'));
    await pumpUntil(tester, find.text('Continue Bench Press'));
    await pumpUntil(tester, find.text('Set 1'));
    final started = app.workout.state;
    expect(started.planTitle, 'Push');
    expect(started.splitTitle, 'PPL');
    expect(started.splitId, split.id);
    expect(started.splitDayId, 1);
    expect(started.gymName, 'Iron Temple');
    expect(started.plan.single.sets, hasLength(3));

    await app.workout.discardWorkout();
    await pumpUntil(tester, find.text('Start Pull'));

    // Pick another gym for the next workout, then open a day with nothing
    // planned and start it: it starts there.
    app.workout.pickNextGym(home);
    await pumpUntil(tester, find.text('Home'));
    await tester.tap(find.text('Legs'));
    await pumpUntil(tester, find.text('Start Legs'));
    await tester.tap(find.text('Start Legs'));
    await pumpUntil(tester, find.text('Finish'));
    expect(app.workout.state.planTitle, 'Legs');
    expect(app.workout.state.splitDayId, 3);
    expect(app.workout.state.gymName, 'Home');

    await app.workout.discardWorkout();
    await pumpUntil(tester, find.text('Start Pull'));

    // After eight weeks off, starting asks about a new training block.
    await runWithApp(tester, () async {
      final last = (await repo.sessions.getAll()).single;
      last
        ..startTime = last.startTime.subtract(const Duration(days: 56))
        ..endTime = last.endTime!.subtract(const Duration(days: 56));
      await repo.sessions.put(last);
    });
    final question = find.text('8 weeks since your last workout');
    await tester.tap(find.text('Start Pull'));
    await pumpUntil(tester, question);
    await pumpRounds(tester);

    // Closed without an answer: nothing starts, and it asks again.
    await tester.tapAt(const Offset(4, 4));
    await pumpWhile(tester, () => question.evaluate().isNotEmpty);
    expect(app.workout.state.isInProgress, isFalse);
    await tester.tap(find.text('Start Pull'));
    await pumpUntil(tester, question);
    await pumpRounds(tester);

    // A new block starts, and the workout on the day that was open.
    await tester.tap(find.text('Start new block'));
    await pumpUntil(tester, find.text('Finish'));
    expect(app.workout.state.planTitle, 'Pull');
    final block = app.settings.state.currentBlock!;
    expect(block.start.isAfter(app.workout.state.startTime!), isFalse);

    // Without that block it asks again; keeping the progress settles it.
    await app.workout.discardWorkout();
    app.settings.undoTrainingBlock();
    await pumpUntil(tester, find.text('Start Pull'));
    await tester.tap(find.text('Start Pull'));
    await pumpUntil(tester, question);
    await pumpRounds(tester);
    await tester.tap(find.text('Keep my current progress'));
    await pumpUntil(tester, find.text('Finish'));
    expect(app.settings.state.currentBlock, isNull);

    await app.workout.discardWorkout();
    await pumpUntil(tester, find.text('Start Pull'));
    await tester.tap(find.text('Start Pull'));
    await pumpUntil(tester, find.text('Finish'));
    expect(app.workout.state.isInProgress, isTrue);

    await app.workout.discardWorkout();
    await pumpUntil(tester, find.text('Start Pull'));
  });
}
