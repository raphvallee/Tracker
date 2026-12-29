// A temporary test on the whole app with a seeded library, two gyms, a split
// and past workouts. Copy it, change what it does, and run the copy:
//
//   cp testing/templates/probe.dart test/scratch/probe_test.dart
//   fvm flutter test test/scratch/probe_test.dart
//
// See docs/internals/13_testing.md#temporary-probes.
// ignore_for_file: avoid_print
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';

import '../../testing/fakes/in_memory_storage.dart';
import '../../testing/isar_app_helpers.dart';
import '../../testing/test_fixtures.dart';
import '../../testing/test_fonts.dart';
import '../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  // One case per file: see docs/internals/14_isar-tests.md.
  testWidgets('probe', (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    HydratedBloc.storage = InMemoryStorage();

    late TrackerRepository repo;
    late SweepFixtures fixtures;
    await tester.runAsync(() async {
      // Without the real fonts every letter is a wide box and rows overflow.
      await loadTestFonts();
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
        WorkoutSessionSchema,
      ]);
      repo = TrackerRepository(isar);
      await seedExercisesIfNeeded(repo);
      fixtures = await seedSweepFixtures(repo);
    });

    final app = await pumpRealApp(tester, repo);
    startSweepWorkout(app.workout, fixtures);
    await pumpRounds(tester);

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      pushTo<void>(
        navigator.context,
        ExerciseDetailPage(exercise: fixtures.bench),
      ),
    );
    await pumpUntil(tester, find.text('Bench Press'));

    // With the app on screen, every database call goes through runWithApp.
    final sessions = await runWithApp(tester, repo.sessions.getAll);
    print('PROBE sessions: ${sessions.length}');

    // Lets the timers that save the cubits fire before the test ends.
    await tester.pump(const Duration(seconds: 5));
  });
}
