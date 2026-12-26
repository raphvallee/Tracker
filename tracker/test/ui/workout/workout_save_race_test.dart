// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  test(
    'what is logged or started while a save or restore runs stays',
    () async {
      HydratedBloc.storage = InMemoryStorage();
      final isar = await openTestIsar([
        WorkoutSessionSchema,
        GymSchema,
        ExerciseSchema,
      ], name: 'workout_save_race');
      final repo = TrackerRepository(isar);
      final cubit = WorkoutCubit(repository: repo);
      addTearDown(() async {
        await cubit.close();
        await isar.close();
      });
      void log(double weight) => cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: weight,
        reps: 5,
      );

      cubit.startWorkout();
      log(60);
      final save = cubit.endWorkout();
      log(70);
      final second = cubit.endWorkout();
      await Future.wait([save, second]);
      final saved = (await repo.sessions.getAll()).single;
      expect(saved.sets.map((s) => s.weight), [60, 70]);
      expect(cubit.state.isInProgress, isFalse);

      final restore = cubit.restoreSavedWorkout();
      cubit.startWorkout();
      log(80);
      await restore;
      expect(cubit.state.sets.single.weight, 80);
      expect((await repo.sessions.getAll()).single.sets, hasLength(2));
    },
  );
}
