// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/TESTING_ISAR_CI.md).

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/history/widgets/history_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  testWidgets('History shows the block, then reveals earlier workouts', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9);
    final blockStart = today.subtract(const Duration(days: 15));
    late TrackerRepository repo;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSessionSchema,
      ], name: 'history_block');
      repo = TrackerRepository(isar);
      final bench = await repo.exercises.put(
        Exercise(
          title: 'Bench Press',
          primaryMuscle: [Muscle.chest],
          equipment: [Equipment.barbell],
          movementPattern: MovementPattern.push,
        ),
      );
      Future<void> session(String title, DateTime start) => repo.sessions.put(
        WorkoutSession(
          title: title,
          startTime: start,
          endTime: start.add(const Duration(hours: 1)),
          sets: [WorkoutSet(exerciseId: bench, weight: 80, reps: 8)],
        ),
      );
      await session(
        'Old workout A',
        blockStart.subtract(const Duration(days: 8)),
      );
      await session(
        'Old workout B',
        blockStart.subtract(const Duration(days: 3)),
      );
      await session('Block workout A', blockStart.add(const Duration(days: 3)));
      await session('Block workout B', blockStart.add(const Duration(days: 8)));
    });

    HydratedBloc.storage = InMemoryStorage();
    final settings = SettingsCubit()..startTrainingBlock(start: blockStart);
    addTearDown(settings.close);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            FTheme(data: FTheme.neutral.light.touch, child: child!),
        home: BlocProvider<SettingsCubit>.value(
          value: settings,
          child: RepositoryScope(
            repository: repo,
            child: const Scaffold(body: HistoryPage()),
          ),
        ),
      ),
    );
    await tester.pump();

    // Only the block shows, ending in its divider and the reveal row.
    expect(find.text('Block workout A'), findsOneWidget);
    expect(find.text('Block workout B'), findsOneWidget);
    expect(find.text('Old workout A'), findsNothing);
    expect(find.text('Old workout B'), findsNothing);
    expect(
      find.text('Training block started ${shortDateLabel(blockStart)}'),
      findsOneWidget,
    );
    expect(find.text('Show 2 earlier workouts'), findsOneWidget);

    await tester.ensureVisible(find.text('Show 2 earlier workouts'));
    await tester.tap(find.text('Show 2 earlier workouts'));
    await tester.pump();

    // Revealed in place, still under the divider, and the row is spent.
    expect(find.text('Old workout A'), findsOneWidget);
    expect(find.text('Old workout B'), findsOneWidget);
    expect(find.text('Show 2 earlier workouts'), findsNothing);
    expect(
      find.text('Training block started ${shortDateLabel(blockStart)}'),
      findsOneWidget,
    );
    // The divider stands between the block and the older workouts.
    expect(
      tester.getTopLeft(find.text('Block workout A')).dy,
      lessThan(
        tester
            .getTopLeft(
              find.text('Training block started ${shortDateLabel(blockStart)}'),
            )
            .dy,
      ),
    );
    expect(
      tester
          .getTopLeft(
            find.text('Training block started ${shortDateLabel(blockStart)}'),
          )
          .dy,
      lessThan(tester.getTopLeft(find.text('Old workout B')).dy),
    );
  });
}
