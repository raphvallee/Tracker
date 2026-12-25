// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('an exercise created on another tab can be chosen on return', (
    tester,
  ) async {
    useTallWindow(tester);
    Exercise squat(String title) => Exercise(
      title: title,
      primaryMuscle: [Muscle.quadriceps],
      equipment: [Equipment.barbell],
      movementPatterns: [MovementPattern.squat],
    );
    late TrackerRepository repo;
    late Exercise back;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        WorkoutSessionSchema,
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
      ], name: 'choose_exercise_refresh');
      repo = TrackerRepository(isar);
      back = squat('Back Squat');
      await repo.exercises.put(back);
    });

    Future<void> pumpUntil(Finder finder) async {
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        if (finder.evaluate().isNotEmpty) return;
      }
      fail('expected $finder to become visible');
    }

    // Never awaited: the pages' own reads only end between pumps, and until
    // then they can hold every worker of a 4 vCPU runner, so waiting here for
    // the write would hang. [pumpUntil] lets both through.
    Future<void> write(Exercise exercise) => tester.runAsync(() async {
      unawaited(repo.exercises.put(exercise));
    });

    final cubit = WorkoutCubit(repository: repo)
      ..startPlanWorkout(
        title: 'Legs',
        exercises: [
          PlanExercise.open(
            MovementPattern.squat,
            order: 0,
            sets: [PlannedSet(order: 0, minReps: 5)],
          ),
        ],
      );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RepositoryProvider<TrackerRepository>.value(
        value: repo,
        child: RepositoryScope(
          repository: repo,
          child: MultiBlocProvider(
            providers: [
              BlocProvider<WorkoutCubit>.value(value: cubit),
              BlocProvider<SettingsCubit>(create: (_) => SettingsCubit()),
              BlocProvider<SplitDraftsCubit>(
                create: (_) => SplitDraftsCubit(repository: repo),
              ),
            ],
            child: const MyApp(),
          ),
        ),
      ),
    );
    void openTab(int index) => tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(index);
    await pumpUntil(find.byType(FBottomNavigationBar));
    openTab(2);
    await pumpUntil(find.text('Choose squat'));
    await tester.tap(find.text('Choose squat'));
    await pumpUntil(find.text('Use Back Squat'));

    openTab(4);
    await tester.pump();
    await write(squat('Front Squat'));
    openTab(2);
    await pumpUntil(find.text('Front Squat'));
    // What was picked stays picked.
    expect(find.text('Use Back Squat'), findsOneWidget);

    // Once chosen, the running workout follows its name too.
    await tester.tap(find.text('Use Back Squat'));
    await pumpUntil(find.textContaining('exercise 1 of 1'));
    await write(back..title = 'High Bar Squat');
    await pumpUntil(find.text('High Bar Squat'));
    expect(cubit.state.plan.single.name, 'High Bar Squat');
  });
}
