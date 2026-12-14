// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/TESTING_ISAR_CI.md).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  testWidgets("an exercise's rest shows beside its menu and is saved", (
    tester,
  ) async {
    // Narrow enough that a long name leaves room for the timer alone (the
    // test font draws every glyph a full em wide).
    tester.view.physicalSize = const Size(520, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late TrackerRepository repo;
    late int splitId;
    late int benchId;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSessionSchema,
        WorkoutSplitSchema,
      ], name: 'split_day_rest');
      repo = TrackerRepository(isar);
      benchId = await repo.exercises.put(
        Exercise(
          title: 'Bench Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.barbell],
        ),
      );
      final raise = await repo.exercises.put(
        Exercise(
          title: 'Single Arm Cable Lateral Raise',
          primaryMuscle: [Muscle.sideDelts],
          equipment: [Equipment.cable],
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
                for (final id in [benchId, raise])
                  ExerciseItem(
                    exerciseId: id,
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
      await repo.sessions.put(
        WorkoutSession(
          title: 'PPL · Push',
          startTime: DateTime.now().subtract(const Duration(days: 1)),
          splitId: splitId,
          splitDayIndex: 0,
        ),
      );
    });

    final app = await pumpRealApp(tester, repo);
    app.settings.setRestClock(RestClock.timer);
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(3);
    await pumpUntil(tester, find.text('Push'));
    await tester.tap(find.text('Push'));
    await pumpUntil(tester, find.text('Bench Press'));
    await pumpRounds(tester, 3);

    // Both follow the default: the short name keeps the time beside its
    // timer, the long one leaves the timer alone.
    expect(find.byIcon(FLucideIcons.timer), findsNWidgets(2));
    expect(find.text('2:00'), findsOneWidget);
    expect(labelled('Rest 2:00, the default'), findsOneWidget);

    await tester.tap(find.text('2:00'));
    await pumpUntil(tester, find.text('Bench Press, rest'));
    await pumpRounds(tester, 4);
    expect(find.text('Push. Saved with the default rest.'), findsOneWidget);
    expect(find.text('Use the default'), findsOneWidget);
    expect(find.text('2:00, from Settings'), findsOneWidget);
    await tester.tap(labelled('Rest 3:00'));
    await pumpRounds(tester, 2);
    await tester.tap(find.text('Done'));
    await pumpUntil(tester, find.text('1 unsaved change'));
    await pumpRounds(tester, 3);

    expect(labelled('Rest 3:00'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('Edited'), findsOneWidget);

    await tester.tap(find.text('Review and save'));
    await pumpUntil(tester, find.text('Review changes'));
    await pumpRounds(tester, 4);
    expect(find.text('Bench Press, rest'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    await tester.tap(find.text('Save 1 change'));
    await pumpWhile(tester, () => app.drafts.state.entries.isNotEmpty);
    await pumpWhile(
      tester,
      () => find.text('Review changes').evaluate().isNotEmpty,
    );
    final saved = await tester.runAsync(() => repo.splits.getById(splitId));
    final items = saved!.splitDays.single.exercises;
    expect(items.first.exerciseId, benchId);
    expect(items.first.restSeconds, 180);
    expect(items.last.restSeconds, isNull);

    // With the stopwatch there is no rest to show.
    app.settings.setRestClock(RestClock.stopwatch);
    await pumpRounds(tester, 3);
    expect(find.byIcon(FLucideIcons.timer), findsNothing);
  });
}
