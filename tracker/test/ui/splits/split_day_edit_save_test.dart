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
import 'package:tracker/domain/models/workout_split.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  testWidgets('a set target edit is marked and saved in one tap', (
    tester,
  ) async {
    useTallWindow(tester);
    late TrackerRepository repo;
    late int splitId;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSessionSchema,
        WorkoutSplitSchema,
      ], name: 'split_day_edit_save');
      repo = TrackerRepository(isar);
      final bench = await repo.exercises.put(
        Exercise(
          title: 'Bench Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.barbell],
        ),
      );
      splitId = await repo.splits.put(
        WorkoutSplit(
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
          ],
        ),
      );
    });

    final app = await pumpRealApp(tester, repo);
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(3);
    await pumpUntil(tester, find.text('Push'));

    await tester.tap(find.text('Push'));
    await pumpUntil(tester, find.text('Bench Press'));
    // The day is on its page while that slides in.
    await pumpRounds(tester, 4);

    // Set 2 becomes 10 fixed reps.
    await tester.tap(labelled('Set 2, 8-12 reps'));
    await pumpUntil(tester, find.text('Bench Press, set 2'));
    await pumpRounds(tester, 4);
    await tester.tap(labelled('Fixed reps'));
    await pumpRounds(tester, 2);
    await tester.tap(labelled('Increase reps'));
    await tester.tap(labelled('Increase reps'));
    await pumpRounds(tester, 2);
    await tester.tap(find.text('Done'));
    await pumpUntil(tester, find.text('1 unsaved change'));
    await pumpRounds(tester, 3);

    expect(labelled('Set 2, 10 reps'), findsOneWidget);
    expect(app.drafts.state.entries.containsKey(splitId), isTrue);

    // Set 1 becomes a warm-up.
    await tester.tap(labelled('Set 1, 8-12 reps'));
    await pumpUntil(tester, find.text('Bench Press, set 1'));
    await pumpRounds(tester, 4);
    await tester.tap(find.text('Warm-up set'));
    await pumpRounds(tester, 2);
    await tester.tap(find.text('Done'));
    await pumpUntil(tester, find.text('2 unsaved changes'));
    await pumpRounds(tester, 3);
    expect(labelled('Set 1, 8-12 warm-up reps'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await pumpWhile(tester, () => app.drafts.state.entries.isNotEmpty);

    expect(app.drafts.state.entries, isEmpty);
    await pumpRounds(tester, 3);
    expect(labelled('Set 2, 10 reps'), findsOneWidget);
    final saved = await runWithApp(tester, () => repo.splits.getById(splitId));
    final sets = saved!.splitDays.single.exercises.single.sets;
    expect(sets.map((s) => (s.minReps, s.maxReps, s.isWarmup)), [
      (8, 12, true),
      (10, null, false),
      (8, 12, false),
    ]);
  });
}
