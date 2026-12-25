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
import 'package:tracker/domain/models/superset_layout.dart';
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

  testWidgets('a superset logs one exercise after the other, in both layouts', (
    tester,
  ) async {
    useTallWindow(tester);
    late TrackerRepository repo;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        WorkoutSessionSchema,
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
      ], name: 'workout_superset');
      repo = TrackerRepository(isar);
      final ids = [
        for (final title in ['Curl', 'Pushdown'])
          await repo.exercises.put(
            Exercise(
              title: title,
              primaryMuscle: [Muscle.biceps],
              equipment: [Equipment.dumbbell],
            ),
          ),
      ];
      final splitId = await repo.splits.put(
        WorkoutSplit(
          title: 'Arms',
          order: 0,
          splitDays: [
            WorkoutSplitDay(
              title: 'Day 1',
              exercises: [
                for (final (i, id) in ids.indexed)
                  ExerciseItem(
                    exerciseId: id,
                    order: i,
                    supersetWithNext: i == 0,
                    sets: [
                      for (var s = 0; s < 2; s++)
                        PlannedSet(order: s, minReps: 10),
                    ],
                  ),
              ],
            ),
          ],
        ),
      );
      await repo.sessions.put(
        WorkoutSession(
          title: 'Last week',
          startTime: DateTime.now().subtract(const Duration(days: 7)),
          splitId: splitId,
          splitDayIndex: 0,
          sets: [
            WorkoutSet(exerciseId: ids[0], weight: 14, reps: 10),
            WorkoutSet(exerciseId: ids[0], weight: 14, reps: 9, order: 1),
            WorkoutSet(exerciseId: ids[1], weight: 25, reps: 10, order: 2),
            WorkoutSet(exerciseId: ids[1], weight: 25, reps: 9, order: 3),
          ],
        ),
      );
    });
    final app = await pumpRealApp(tester, repo);
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(2);
    await pumpUntil(tester, find.text('Start Day 1'));
    await tester.tap(find.text('Start Day 1'));
    await pumpUntil(tester, find.text('Continue superset'));
    await tester.tap(find.text('Continue superset'));

    Future<void> log(String label) async {
      await pumpUntil(tester, find.text(label).hitTestable());
      await tester.tap(find.text(label));
      await tester.pump();
    }

    // The list: the first round, with no rest in the middle of it.
    await log('Log 14 kg × 10');
    expect(app.workout.state.lastSetAt, isNull);
    await log('Log 25 kg × 10');
    expect(app.workout.state.lastSetAt, isNotNull);

    // The tabs go on where the list was.
    app.settings.setSupersetLayout(SupersetLayout.tabs);
    await log('Log 14 kg × 9');
    await log('Log 25 kg × 9');
    await pumpUntil(tester, find.text('Finish workout'));

    expect(app.workout.state.sets.map((s) => (s.exerciseName, s.reps)), [
      ('Curl', 10),
      ('Pushdown', 10),
      ('Curl', 9),
      ('Pushdown', 9),
    ]);
  });
}
