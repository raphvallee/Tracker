// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';

/// Writes nothing while it is [held].
class _HeldStorage extends InMemoryStorage {
  Completer<void>? held;

  @override
  Future<void> write(String key, dynamic value) async {
    await held?.future;
    await super.write(key, value);
  }
}

/// Reports each state as it is persisted, before anything else runs.
class _Cubit extends WorkoutCubit {
  _Cubit(TrackerRepository repo) : super(repository: repo);

  void Function(WorkoutState state)? onState;

  @override
  void onChange(Change<WorkoutState> change) {
    super.onChange(change);
    onState?.call(change.nextState);
  }
}

void main() {
  setUpAll(initIsarCore);

  test(
    'what is logged or started while a save or restore runs stays',
    () async {
      final storage = _HeldStorage();
      HydratedBloc.storage = storage;
      final isar = await openTestIsar([
        WorkoutSessionSchema,
        GymSchema,
        ExerciseSchema,
      ], name: 'workout_save_race');
      final repo = TrackerRepository(isar);
      final cubit = _Cubit(repo);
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
      expect(await restore, RestoreResult.workoutRunning);
      expect(cubit.state.sets.single.weight, 80);
      expect((await repo.sessions.getAll()).single.sets, hasLength(2));

      // A new process, hydrated from what was persisted, saves the workout.
      Future<void> killedAndSaved(WorkoutState persisted, {double? log}) async {
        final next = WorkoutCubit(repository: repo);
        next.emit(WorkoutState.fromJson(persisted.toJson()));
        expect(next.state.sets, isNotEmpty);
        if (log != null) {
          next.logSet(
            exerciseId: 1,
            exerciseName: 'Bench Press',
            weight: log,
            reps: 5,
          );
        }
        await next.endWorkout();
        await next.close();
      }

      // Killed with the save written and the workout still saved as running:
      // saving it again writes the same session.
      final beforeSave = cubit.state;
      await cubit.endWorkout();
      await killedAndSaved(beforeSave);
      expect(await repo.sessions.getAll(), hasLength(2));

      // Killed with the restored workout running and its copy still listed.
      final copy = (await repo.sessions.getById(cubit.state.savedSessionId!))!;
      // Running before its copy goes: it is never in neither.
      final listed = <bool>[];
      cubit.onState = (state) =>
          listed.add(repo.sessions.getByIdsSync([copy.id]).single != null);
      expect(await cubit.restoreSavedWorkout(), RestoreResult.restored);
      cubit.onState = null;
      expect(listed, [true]);
      expect(await repo.sessions.getAll(), hasLength(1));
      final restored = cubit.state;
      await repo.sessions.put(copy);
      await killedAndSaved(restored);
      expect(await repo.sessions.getAll(), hasLength(2));
      await cubit.discardWorkout();

      // The same with an older copy still running, as a full device leaves it:
      // the sets it lacks are not written over.
      cubit.startWorkout();
      log(100);
      final older = cubit.state;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      log(110);
      await cubit.endWorkout();
      await killedAndSaved(older);
      expect(
        (await repo.sessions.getAll()).map((s) => s.sets.length),
        unorderedEquals([2, 1, 2, 1]),
      );
      // Also when it has as many by then.
      await killedAndSaved(older, log: 120);
      expect(
        (await repo.sessions.getAll()).map((s) => s.sets.last.weight),
        unorderedEquals([70, 80, 110, 120]),
      );

      // Nor is a restored workout.
      expect(await cubit.restoreSavedWorkout(), RestoreResult.restored);
      final olderRestored = cubit.state;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      log(130);
      await cubit.endWorkout();
      await killedAndSaved(olderRestored);
      expect(
        (await repo.sessions.getAll()).map((s) => s.sets.last.weight),
        unorderedEquals([70, 80, 110, 120, 130]),
      );

      // Finished before the restored workout was on disk: it stays in History.
      final held = storage.held = Completer<void>();
      final restoring = cubit.restoreSavedWorkout();
      await cubit.stream.firstWhere((state) => state.isInProgress);
      await cubit.endWorkout();
      storage.held = null;
      held.complete();
      expect(await restoring, RestoreResult.restored);
      expect(await repo.sessions.getAll(), hasLength(5));

      // Every set deleted while the save runs: no empty workout is left.
      cubit.startWorkout();
      log(90);
      final empty = cubit.endWorkout();
      cubit.removeSet(0);
      await empty;
      expect(await repo.sessions.getAll(), hasLength(5));
      expect(cubit.state.endedEmpty, isNotNull);
    },
  );
}
