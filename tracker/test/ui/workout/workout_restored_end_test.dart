import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';

void main() {
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  test(
    'a restored workout keeps its end until another set is logged',
    () async {
      var now = DateTime(2026, 3, 2, 18);
      WorkoutCubit open() => WorkoutCubit(now: () => now);
      void pass(Duration time) => now = now.add(time);
      void log(WorkoutCubit cubit) => cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: 100,
        reps: 5,
      );

      var cubit = open()..startWorkout();
      log(cubit);
      pass(const Duration(minutes: 5));
      log(cubit);
      pass(const Duration(hours: 1));
      final end = now;
      await cubit.endWorkout();

      pass(const Duration(days: 3));
      await cubit.restoreSavedWorkout();
      // The app restarts in between.
      await cubit.close();
      cubit = open();
      cubit.updateSet(0, weight: 105);
      cubit.restoreSet(cubit.removeSet(1)!);
      expect(cubit.state.sets, hasLength(2));
      expect(cubit.state.endTimeAt(now), end);
      await cubit.endWorkout();
      expect(cubit.state.savedSnapshot!.endTime, end);

      pass(const Duration(days: 1));
      await cubit.restoreSavedWorkout();
      await cubit.discardWorkout();
      cubit.restoreDiscardedWorkout();
      expect(cubit.state.endTimeAt(now), end);
      pass(const Duration(minutes: 1));
      log(cubit);
      pass(const Duration(minutes: 1));
      await cubit.endWorkout();
      expect(cubit.state.savedSnapshot!.endTime, now);
      await cubit.close();
    },
  );
}
