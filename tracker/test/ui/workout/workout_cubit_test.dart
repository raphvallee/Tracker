import 'dart:convert';

// No Isar: the cases that persist through Isar live one per file in
// workout_*_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';

void main() {
  group('WorkoutState serialization', () {
    test('fromJson applies safe defaults to malformed values', () {
      final state = WorkoutState.fromJson({
        'isInProgress': true,
        'plan': [
          {'exerciseId': 'bad', 'name': null, 'order': null},
        ],
        'sets': [
          {
            'exerciseId': null,
            'weight': 'bad',
            'reps': null,
            'type': 'unknown',
          },
        ],
      });

      expect(state.isInProgress, isTrue);
      expect(state.plan.single.exerciseId, 0);
      expect(state.plan.single.name, '');
      expect(state.sets.single.weight, 0);
      expect(state.sets.single.reps, 0);
      expect(state.sets.single.isWarmup, isFalse);
      expect(() => state.sets.add(state.sets.single), throwsUnsupportedError);
    });

    test('malformed collection values are ignored safely', () {
      final state = WorkoutState.fromJson({
        'plan': [
          null,
          'bad',
          {'exerciseId': 2},
        ],
        'sets': [
          null,
          'bad',
          {'exerciseId': 2},
        ],
      });
      expect(state.plan, hasLength(1));
      expect(state.sets, hasLength(1));
    });

    test('plan exercises carry planned sets through hydration', () {
      final state = WorkoutState(
        isInProgress: true,
        planTitle: 'Push',
        plan: [
          PlanExercise(
            exerciseId: 1,
            name: 'Bench',
            order: 0,
            sets: [
              PlannedSet(order: 0, minReps: 10, isWarmup: true),
              PlannedSet(
                order: 1,
                minReps: 8,
                maxReps: 12,
                instructions: 'Elbows in',
              ),
            ],
          ),
        ],
      );
      final restored = WorkoutState.fromJson(state.toJson());
      expect(restored.plan.single.sets, hasLength(2));
      expect(restored.plan.single.sets[0].minReps, 10);
      expect(restored.plan.single.sets[0].maxReps, isNull);
      expect(restored.plan.single.sets[0].isWarmup, isTrue);
      expect(restored.plan.single.sets[1].minReps, 8);
      expect(restored.plan.single.sets[1].maxReps, 12);
      expect(restored.plan.single.sets[1].isWarmup, isFalse);
      expect(restored.plan.single.sets[1].instructions, 'Elbows in');
      expect(restored, state);
    });
  });

  group('a movement in the plan', () {
    setUp(() => HydratedBloc.storage = InMemoryStorage());

    WorkoutCubit started() => WorkoutCubit()
      ..startPlanWorkout(
        title: 'Legs',
        exercises: [
          PlanExercise.open(
            MovementPattern.squat,
            order: 0,
            sets: [PlannedSet(minReps: 8)],
            restSeconds: 180,
          ),
          const PlanExercise(exerciseId: 7, name: 'Leg Press', order: 1),
          PlanExercise.open(MovementPattern.squat, order: 2),
        ],
      );

    test('takes a chosen exercise, keeps its plan and survives a restart', () {
      final cubit = started();
      final open = cubit.state.plan.first;
      expect(open.isOpen, isTrue);
      expect(
        cubit.chooseExercise(open.exerciseId, exerciseId: 4, name: 'Squat'),
        isTrue,
      );
      final chosen = cubit.state.plan.first;
      expect((chosen.exerciseId, chosen.name), (4, 'Squat'));
      expect(chosen.pattern, MovementPattern.squat);
      expect(chosen.restSeconds, 180);
      expect(chosen.sets, hasLength(1));
      expect(
        cubit.state.plan.last.isOpen,
        isTrue,
        reason: 'the same movement planned twice is chosen twice',
      );
      expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);
    });

    test('refuses an exercise already there, and a change after a set', () {
      final cubit = started();
      final slot = cubit.state.plan.first.exerciseId;
      expect(
        cubit.chooseExercise(slot, exerciseId: 7, name: 'Leg Press'),
        isFalse,
      );
      cubit
        ..chooseExercise(slot, exerciseId: 4, name: 'Squat')
        ..logSet(exerciseId: 4, exerciseName: 'Squat', weight: 100, reps: 5);
      expect(
        cubit.chooseExercise(4, exerciseId: 5, name: 'Hack Squat'),
        isFalse,
      );
      expect(cubit.state.plan.first.exerciseId, 4);
    });
  });

  group('swapping an exercise for this workout', () {
    setUp(() => HydratedBloc.storage = InMemoryStorage());

    WorkoutCubit started() => WorkoutCubit()
      ..startPlanWorkout(
        title: 'Push',
        exercises: [
          PlanExercise(
            exerciseId: 1,
            name: 'Machine Chest Press',
            sets: [PlannedSet(minReps: 8)],
            restSeconds: 180,
          ),
          const PlanExercise(exerciseId: 2, name: 'Dips', order: 1),
        ],
      );

    test('keeps the plan, survives a restart and can be put back', () {
      final cubit = started();
      final planned = cubit.state.plan.first;
      expect(cubit.swapExercise(1, exerciseId: 3, name: 'Bench'), isTrue);
      // Swapped again, it still remembers what was planned.
      expect(cubit.swapExercise(3, exerciseId: 4, name: 'Incline'), isTrue);
      final swapped = cubit.state.plan.first;
      expect((swapped.exerciseId, swapped.name), (4, 'Incline'));
      expect(swapped.sets, hasLength(1));
      expect(swapped.restSeconds, 180);
      expect(swapped.swappedFrom, (id: 1, name: 'Machine Chest Press'));
      expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);

      cubit.swapExercise(4, exerciseId: 1, name: 'Machine Chest Press');
      expect(cubit.state.plan.first, planned);
    });

    test('refuses an exercise already there, and a swap after a set', () {
      final cubit = started();
      expect(cubit.swapExercise(1, exerciseId: 2, name: 'Dips'), isFalse);
      cubit.logSet(exerciseId: 1, exerciseName: 'Press', weight: 50, reps: 8);
      expect(cubit.swapExercise(1, exerciseId: 3, name: 'Bench'), isFalse);
      expect(cubit.state.plan.first.exerciseId, 1);
    });
  });

  test('a hold survives a restart, and stops into a time to log', () {
    var now = DateTime(2026, 12, 18, 10);
    final cubit = WorkoutCubit(now: () => now);
    addTearDown(cubit.close);
    cubit.startWorkout();

    // Stopped while still getting in position: there was no hold.
    cubit.startHold(1, target: 60);
    now = now.add(const Duration(seconds: 2));
    cubit.stopHold();
    expect(cubit.state.hold, isNull);

    cubit.startHold(1, target: 60, weight: 10);
    expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);
    now = now.add(const Duration(seconds: 71));
    cubit.stopHold();
    expect(cubit.state.hold?.held, 68);
    expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);

    // Another exercise's set leaves it; its own takes it up.
    cubit.logSet(exerciseId: 2, exerciseName: 'Row', weight: 50, reps: 8);
    expect(cubit.state.hold, isNotNull);
    cubit.logSet(exerciseId: 1, exerciseName: 'Plank', weight: 10, reps: 68);
    expect(cubit.state.hold, isNull);
  });

  test('a set keeps when it was logged and the rest before it', () {
    var now = DateTime(2026, 9, 3, 10);
    final cubit = WorkoutCubit(now: () => now);
    addTearDown(cubit.close);
    void logAfter(int seconds, int exerciseId) {
      now = now.add(Duration(seconds: seconds));
      cubit.logSet(
        exerciseId: exerciseId,
        exerciseName: 'E$exerciseId',
        weight: 50,
        reps: 8,
      );
    }

    cubit.startWorkout();
    logAfter(60, 1);
    logAfter(120, 1);
    // Logged by mistake and removed: the rest still runs from the set before.
    logAfter(5, 1);
    cubit.removeSet(2);
    logAfter(85, 2);
    // A hold ends its rest when it starts, after the 3 second lead-in.
    now = now.add(const Duration(seconds: 57));
    cubit.startHold(3);
    now = now.add(const Duration(seconds: 33));
    cubit.stopHold();
    logAfter(10, 3);
    cubit
      ..setRpe(1, 8)
      ..setNote(1, (text: 'Shoulder hurt', nextTime: true))
      ..updateSet(1, reps: 7);

    final sets = cubit.state.sets;
    expect([for (final s in sets) s.restBeforeSeconds], [null, 120, 90, 60]);
    expect(sets.last.loggedAt, now);
    expect(sets[1].note, (text: 'Shoulder hurt', nextTime: true));
    expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);
  });

  test('a superset rests once a round is done, warm-ups and retypes too', () {
    var now = DateTime(2026, 9, 3, 10);
    final cubit = WorkoutCubit(now: () => now);
    addTearDown(cubit.close);
    void log(int id, {SetType type = SetType.working}) {
      now = now.add(const Duration(seconds: 60));
      cubit.logSet(
        exerciseId: id,
        exerciseName: 'E$id',
        weight: 20,
        reps: 8,
        type: type,
      );
    }

    cubit.startPlanWorkout(
      title: 'Arms',
      exercises: [
        for (final id in [1, 2])
          PlanExercise(
            exerciseId: id,
            name: 'E$id',
            order: id - 1,
            restSeconds: 90,
            supersetWithNext: id == 1,
            sets: [
              PlannedSet(minReps: 10, isWarmup: true),
              PlannedSet(order: 1, minReps: 8),
            ],
          ),
      ],
    );
    log(1, type: SetType.warmup);
    expect(cubit.state.lastSetAt, isNull);
    log(2, type: SetType.warmup);
    expect((cubit.state.lastSetAt, cubit.state.restSeconds), (now, 90));
    log(1);
    expect(cubit.state.lastSetAt, isNull);
    log(2);

    // The round's last set turned warm-up reopens it, and back closes it.
    cubit.updateSet(3, type: SetType.warmup);
    expect(cubit.state.lastSetAt, isNull);
    cubit.updateSet(3, type: SetType.working);
    expect(cubit.state.lastSetAt, now);

    // Warm-ups skipped: each working round still rests.
    final plan = [
      for (final e in cubit.state.plan)
        e.withSets([...e.sets, PlannedSet(order: 2, minReps: 8)], const []),
    ];
    cubit
      ..startWorkout()
      ..startPlanWorkout(title: 'Arms', exercises: plan);
    log(1);
    log(2);
    expect(cubit.state.lastSetAt, now);
  });

  test('deleting a set measures the next one from the set before it', () {
    var now = DateTime(2026, 9, 3, 10);
    final cubit = WorkoutCubit(now: () => now);
    addTearDown(cubit.close);
    cubit.startWorkout();
    for (final gap in [0, 90, 60]) {
      now = now.add(Duration(seconds: gap));
      cubit.logSet(exerciseId: 1, exerciseName: 'E1', weight: 50, reps: 8);
    }
    List<int?> rests() => [
      for (final set in cubit.state.sets) set.restBeforeSeconds,
    ];

    final middle = cubit.removeSet(1)!;
    expect(rests(), [null, 150]);
    cubit.restoreSet(middle);
    expect(rests(), [null, 90, 60]);

    final first = cubit.removeSet(0)!;
    expect(rests(), [null, 60]);
    cubit.restoreSet(first);
    expect(rests(), [null, 90, 60]);

    // The only set deleted: the one logged since rests from it once back.
    cubit
      ..removeSet(2)
      ..removeSet(1);
    final only = cubit.removeSet(0)!;
    now = now.add(const Duration(seconds: 100));
    cubit.logSet(exerciseId: 2, exerciseName: 'E2', weight: 50, reps: 8);
    cubit.restoreSet(only);
    expect(rests(), [null, 250]);

    // A whole exercise removed.
    now = now.add(const Duration(seconds: 50));
    cubit.logSet(exerciseId: 1, exerciseName: 'E1', weight: 50, reps: 8);
    cubit.removeExercise(2);
    expect(rests(), [null, 300]);
    cubit.removeExercise(1);
    expect(rests(), isEmpty);

    // A held set's rest ended when its hold started: unknown, not guessed.
    cubit.logSet(exerciseId: 3, exerciseName: 'Plank', weight: 0, reps: 60);
    now = now.add(const Duration(seconds: 60));
    cubit.startHold(3);
    now = now.add(const Duration(seconds: 65));
    cubit.stopHold();
    final plank = cubit.removeSet(0)!;
    cubit.logSet(exerciseId: 3, exerciseName: 'Plank', weight: 0, reps: 62);
    cubit.restoreSet(plank, timed: {3});
    expect(rests(), [null, null]);
  });

  group('a deleted set comes back', () {
    var now = DateTime(2026, 9, 3, 10);
    late WorkoutCubit cubit;
    void log(int id, double weight, {SetType type = SetType.working}) {
      now = now.add(const Duration(seconds: 60));
      cubit.logSet(
        exerciseId: id,
        exerciseName: 'E$id',
        weight: weight,
        reps: 45,
        type: type,
        rpe: 8,
        note: (text: 'Slow', nextTime: true),
      );
    }

    setUp(() {
      cubit = WorkoutCubit(now: () => now);
      addTearDown(cubit.close);
      cubit.startPlanWorkout(
        title: 'Push',
        exercises: [
          PlanExercise(
            exerciseId: 1,
            name: 'E1',
            restSeconds: 90,
            supersetWithNext: true,
            sets: [
              PlannedSet(minReps: 10, isWarmup: true),
              PlannedSet(order: 1, minReps: 8),
              PlannedSet(order: 2, minReps: 6),
            ],
          ),
          PlanExercise(
            exerciseId: 2,
            name: 'E2',
            order: 1,
            sets: [PlannedSet(minReps: 8)],
          ),
        ],
      );
      log(1, 40, type: SetType.warmup);
      log(1, 80);
      log(2, 20);
    });

    test('exactly as it was, rest clock included, through a restart', () {
      for (var order = 0; order < 3; order++) {
        final before = cubit.state;
        final removed = cubit.removeSet(order)!;
        expect(cubit.state, isNot(before));
        cubit.restoreSet(removed);
        expect(cubit.state, before, reason: 'set $order');
      }
      expect(WorkoutState.fromJson(cubit.state.toJson()), cubit.state);
    });

    test('among sets logged, edited and deleted since', () {
      final row = cubit.state.plan.first;
      // The page hands the deleted warm-up's planned set to the next set.
      cubit.setPlannedSets(
        1,
        [row.sets[1], row.sets[0], row.sets[2]],
        [1, 0, 2],
      );
      final removed = cubit.removeSet(0, planBefore: row)!;
      cubit
        ..updateSet(0, weight: 85)
        ..setPlannedSets(
          1,
          [...cubit.state.plan.first.sets, PlannedSet(order: 3, minReps: 5)],
          [1, 0, 2],
        );
      log(1, 90);
      cubit.removeSet(1);
      final rest = (cubit.state.lastSetAt, cubit.state.restSeconds);

      expect(cubit.restoreSet(removed), 0);
      expect(cubit.state.sets.map((s) => s.weight), [40, 85, 90]);
      expect(cubit.state.sets.map((s) => s.order), [0, 1, 2]);
      expect(cubit.state.plan.first.sets.map((s) => s.minReps), [10, 8, 6, 5]);
      expect(cubit.state.plan.first.lastOrder, [0, 1, 2]);
      expect((cubit.state.lastSetAt, cubit.state.restSeconds), rest);
    });

    test('ahead of the set logged after it, which rested from it', () {
      final removed = cubit.removeSet(2)!;
      log(1, 90);
      expect(cubit.state.sets.last.restBeforeSeconds, 120);
      cubit.restoreSet(removed);
      expect(cubit.state.sets.map((s) => s.weight), [40, 80, 20, 90]);
      expect(cubit.state.sets.last.restBeforeSeconds, 60);
      expect(cubit.state.lastSetAt, now);
    });

    test('a removed set that can come back keeps the exercise logged', () {
      cubit.removeSet(2);
      expect(cubit.state.sets.any((s) => s.exerciseId == 2), isFalse);
      expect(cubit.hasLogged(2), isTrue);
    });

    test('a swapped row only ever brings back sets of its own unit', () {
      const timed = SetTarget(30);
      const counted = SetTarget(8, 12);
      cubit
        ..removeSet(2)
        ..removeSet(1)
        ..removeSet(0);
      List<int> planned() => [
        for (final set in cubit.state.plan.first.sets) set.minReps,
      ];
      final original = planned();
      void swap(int from, int to, [SetTarget? target]) => cubit.swapExercise(
        from,
        exerciseId: to,
        name: 'E$to',
        target: target,
      );

      // Counted 1, timed 3, a set added, counted 4, back to 1.
      swap(1, 3, timed);
      cubit.setPlannedSets(
        3,
        [...cubit.state.plan.first.sets, PlannedSet(order: 3, minReps: 30)],
        [0, 1, 2, 3],
      );
      swap(3, 4, counted);
      swap(4, 1);
      expect(planned(), everyElement(8));

      // The row's own exercise switches, then a swap to the other kind.
      swap(1, 3, timed);
      cubit.retarget(3, counted);
      final switched = planned();
      swap(3, 5, timed);
      expect(planned(), everyElement(30));
      swap(5, 3, counted);
      expect(planned(), switched);

      // The exercise swapped out switches.
      cubit.retarget(1, timed);
      swap(3, 1, timed);
      swap(1, 3, counted);
      cubit.retarget(1, timed);
      swap(3, 6, timed);
      expect(planned(), everyElement(30));
      expect(original, isNot(everyElement(30)));
    });

    test('never into another workout, or without its exercise', () {
      final removed = cubit.removeSet(1)!;
      cubit.removeExercise(1);
      final without = cubit.state;
      expect(cubit.restoreSet(removed), isNull);
      expect(cubit.state, without);

      final other = cubit.removeSet(0)!;
      cubit.startWorkout();
      expect(cubit.restoreSet(other), isNull);
      expect(cubit.state.sets, isEmpty);
    });
  });

  group('WorkoutState schema versioning', () {
    test('legacy payloads without a version read as v1', () {
      final state = WorkoutState.fromJson({'isInProgress': true, 'gymId': 3});
      expect(state.isInProgress, isTrue);
      expect(state.gymId, 3);
    });

    test('versioned payload round-trips with the v field', () {
      final state = WorkoutState(
        isInProgress: true,
        startTime: DateTime(2026, 9, 3, 10),
        gymId: 3,
        gymName: 'Gym',
        planTitle: 'Plan',
        sets: const [
          ActiveSet(exerciseId: 1, exerciseName: 'Bench', weight: 60, reps: 8),
        ],
      );
      final json = state.toJson();
      expect(json['v'], 12);
      final restored = WorkoutState.fromJson(json);
      expect(restored, state);
      expect(restored.startTime, state.startTime);
      expect(restored.sets.single.exerciseName, 'Bench');
    });

    test('v4 carries the split link, the next gym and the last set time', () {
      final state = WorkoutState(
        isInProgress: true,
        startTime: DateTime(2026, 9, 3, 10),
        planTitle: 'Push Day',
        splitTitle: 'PPL',
        splitId: 4,
        splitDayId: 2,
        nextGymId: 9,
        lastSetAt: DateTime(2026, 9, 3, 10, 12),
      );
      final restored = WorkoutState.fromJson(state.toJson());
      expect(restored, state);
      expect(restored.splitTitle, 'PPL');
      expect(restored.splitId, 4);
      expect(restored.splitDayId, 2);
      expect(restored.nextGymId, 9);
      expect(restored.lastSetAt, DateTime(2026, 9, 3, 10, 12));
    });

    test('v5 carries the rest the last set plans; v4 reads it as none', () {
      final state = WorkoutState(
        isInProgress: true,
        lastSetAt: DateTime(2026, 9, 3, 10, 12),
        restSeconds: 180,
        plan: const [
          PlanExercise(exerciseId: 1, name: 'Bench', restSeconds: 180),
        ],
      );
      final restored = WorkoutState.fromJson(state.toJson());
      expect(restored, state);
      expect(restored.restSeconds, 180);
      expect(restored.plan.single.restSeconds, 180);
      expect(
        WorkoutState.fromJson({'v': 4, 'isInProgress': true}).restSeconds,
        isNull,
      );
      expect(
        WorkoutState.fromJson({'v': 5, 'restSeconds': 'x'}).restSeconds,
        isNull,
      );
      expect(
        PlanExercise.fromJson({'exerciseId': 1, 'name': 'Bench'}).restSeconds,
        isNull,
        reason: 'plans written before rests follow the default',
      );
    });

    test('v3 payloads keep the split link and drop the last gym used', () {
      final state = WorkoutState.fromJson({
        'v': 3,
        'isInProgress': true,
        'splitTitle': 'PPL',
        'splitId': 4,
        'splitDayId': 1,
        'lastGymId': 9,
      });
      expect(state.splitTitle, 'PPL');
      expect(state.splitId, 4);
      expect(state.splitDayId, 1);
      expect(state.nextGymId, isNull, reason: 'workouts start at home');
    });

    test('v2 payloads restore with no split link', () {
      final state = WorkoutState.fromJson({
        'v': 2,
        'isInProgress': true,
        'planTitle': 'PPL · Push',
        'splitId': 4,
        'lastGymId': 9,
      });
      expect(state.planTitle, 'PPL · Push');
      expect(state.splitId, isNull);
    });

    test('unknown schema version falls back to a clean idle state', () {
      final state = WorkoutState.fromJson({
        'v': 99,
        'isInProgress': true,
        'sets': [const ActiveSet(exerciseId: 1, exerciseName: 'Bench')],
      });
      expect(state, WorkoutState.initial());
      expect(state.isInProgress, isFalse);
      expect(state.sets, isEmpty);
    });
  });

  group('WorkoutState restore snapshots', () {
    WorkoutState inProgress() => WorkoutState(
      isInProgress: true,
      startTime: DateTime(2026, 9, 3, 10),
      gymId: 3,
      gymName: 'Gym',
      planTitle: 'Push',
      plan: const [PlanExercise(exerciseId: 1, name: 'Bench', order: 0)],
      sets: const [
        ActiveSet(exerciseId: 1, exerciseName: 'Bench', weight: 60, reps: 8),
      ],
    );

    test('saved snapshot survives hydration and keeps its history id', () {
      final saved = WorkoutSnapshot.fromState(inProgress());
      final state = WorkoutState.initial().copyWith(
        savedSnapshot: saved,
        savedSessionId: 7,
      );

      final restored = WorkoutState.fromJson(state.toJson());
      expect(restored.savedSnapshot, saved);
      expect(restored.savedSessionId, 7);
    });

    test('canRestoreDiscarded respects the 15 minute window', () {
      WorkoutState withDiscardAt(DateTime at) =>
          WorkoutState.initial().copyWith(
            discardedSnapshot: WorkoutSnapshot.fromState(inProgress()),
            discardedAt: at,
          );

      expect(
        withDiscardAt(DateTime.now().subtract(const Duration(minutes: 5)))
            .canRestoreDiscarded(),
        isTrue,
      );
      expect(
        withDiscardAt(
          DateTime.now().subtract(WorkoutState.discardRestoreWindow),
        ).canRestoreDiscarded(),
        isFalse,
      );
      expect(
        withDiscardAt(DateTime.now().subtract(const Duration(minutes: 20)))
            .canRestoreDiscarded(),
        isFalse,
      );
    });

    test('a restore days later counts neither the hold nor the rest', () async {
      var now = DateTime(2026, 1, 1, 9);
      final cubit = WorkoutCubit(now: () => now);
      addTearDown(cubit.close);
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'Plank', weight: 0, reps: 30);
      cubit.startHold(1);
      now = now.add(const Duration(seconds: 43));
      await cubit.discardWorkout();
      final left = cubit.state.discardedSnapshot!;
      expect(left.hold!.held, 40);

      now = now.add(const Duration(days: 3));
      cubit.emit(cubit.state.copyWith(discardedAt: now));
      cubit.restoreDiscardedWorkout();
      expect(cubit.state.hold!.held, 40);
      expect(cubit.state.lastSetAt, isNull);
    });

    test('an in-progress workout blocks restoring', () {
      final state = inProgress().copyWith(
        savedSnapshot: WorkoutSnapshot.fromState(inProgress()),
        savedSessionId: 7,
        discardedSnapshot: WorkoutSnapshot.fromState(inProgress()),
        discardedAt: DateTime.now(),
      );
      expect(state.canRestoreDiscarded(), isFalse);
    });
  });

  test('a workout that cannot be kept says so until there is room', () async {
    final storage = FullStorage();
    HydratedBloc.storage = storage;
    final cubit = WorkoutCubit();
    addTearDown(cubit.close);
    void log() => cubit.logSet(
      exerciseId: 1,
      exerciseName: 'Squat',
      weight: 100,
      reps: 5,
    );
    cubit.startWorkout();
    log();
    await pumpEventQueue();
    expect(cubit.state.saveError, isNull);

    storage.full = true;
    log();
    await pumpEventQueue();
    expect(cubit.state.saveError, WorkoutCubit.notKept);
    log();
    // Back without having made room: said again.
    cubit.retryKeeping();
    await pumpEventQueue();
    expect(cubit.state.saveError, WorkoutCubit.notKept);

    storage.full = false;
    cubit.retryKeeping();
    await pumpEventQueue();
    expect(cubit.state.saveError, isNull);
    expect(WorkoutCubit().state.sets, hasLength(3));

    // Finished while full: the one on disk would run again after a restart.
    storage.full = true;
    await cubit.endWorkout();
    await pumpEventQueue();
    storage.full = false;
    cubit.retryKeeping();
    await pumpEventQueue();
    expect(WorkoutCubit().state.isInProgress, isFalse);
  });

  test('nothing is restorable once forgotten', () async {
    final cubit = WorkoutCubit();
    addTearDown(cubit.close);
    cubit.startWorkout();
    cubit.logSet(exerciseId: 1, exerciseName: 'Bench', weight: 60, reps: 8);
    await cubit.discardWorkout();
    cubit.forgetRestorable();
    cubit.restoreDiscardedWorkout();
    expect(cubit.state.isInProgress, isFalse);
  });

  group('WorkoutCubit without a repository', () {
    late WorkoutCubit cubit;

    setUp(() {
      HydratedBloc.storage = InMemoryStorage();
      cubit = WorkoutCubit();
    });

    tearDown(() => cubit.close());

    test('a set keeps its rating through updates, removal and hydration', () {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'A',
        weight: 20,
        reps: 5,
        rpe: 8,
      );
      expect(cubit.state.sets.map((s) => s.rpe), [null, 8]);

      cubit.updateSet(1, weight: 22.5, type: SetType.warmup);
      expect(cubit.state.sets.last.rpe, 8, reason: 'kept by other edits');
      cubit.setRpe(0, 9.5);
      cubit.removeSet(1);
      expect(cubit.state.sets.single.rpe, 9.5);

      final restored = WorkoutState.fromJson(cubit.state.toJson());
      expect(restored.sets.single.rpe, 9.5);
      expect(restored, cubit.state);
      cubit.setRpe(0, null);
      expect(cubit.state.sets.single.rpe, isNull);
      expect(
        ActiveSet.fromJson({'exerciseId': 1, 'rpe': 'hard'}).rpe,
        isNull,
        reason: 'malformed',
      );
    });

    test('removeSet drops a set and reindexes order', () async {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 20, reps: 5);
      cubit.logSet(exerciseId: 3, exerciseName: 'C', weight: 30, reps: 5);

      cubit.removeSet(1);
      expect(cubit.state.sets, hasLength(2));
      expect(cubit.state.sets.map((s) => s.order).toList(), [0, 1]);
      expect(cubit.state.sets.first.exerciseName, 'A');
      expect(cubit.state.sets.last.exerciseName, 'C');
    });

    test('deleting the latest set ends its rest; an earlier one does not', () {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 20, reps: 5);
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 30, reps: 5);

      cubit.removeSet(1);
      cubit.removeExercise(1);
      expect(cubit.state.lastSetAt, isNotNull);
      cubit.removeSet(0);
      expect(cubit.state.lastSetAt, isNull);

      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.removeExercise(1);
      expect(cubit.state.lastSetAt, isNull);
    });

    test('sets changed during the workout survive a restart', () {
      cubit.startPlanWorkout(
        title: 'Push',
        exercises: [
          PlanExercise(exerciseId: 1, name: 'A', sets: [PlannedSet()]),
        ],
      );
      cubit.setPlannedSets(1, [PlannedSet(), PlannedSet(minReps: 8)], [2, 0]);
      final restored = WorkoutState.fromJson(
        jsonDecode(jsonEncode(cubit.state.toJson())) as Map<String, dynamic>,
      );
      expect(restored.plan, cubit.state.plan);
      expect(restored.plan.single.lastOrder, [2, 0]);
    });

    test('updateSet edits weight/reps in place, keeping type and order', () {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.logSet(
        exerciseId: 2,
        exerciseName: 'B',
        weight: 20,
        reps: 5,
        type: SetType.warmup,
      );

      cubit.updateSet(1, weight: 22.5, reps: 6);

      final updated = cubit.state.sets.singleWhere((s) => s.order == 1);
      expect(updated.weight, 22.5);
      expect(updated.reps, 6);
      expect(updated.isWarmup, isTrue);
      expect(updated.exerciseId, 2);
      expect(cubit.state.sets, hasLength(2));
      cubit.updateSet(1, weight: 25);
      expect(cubit.state.sets.singleWhere((s) => s.order == 1).reps, 6);
    });

    test('removeExercise drops its card and sets and reindexes both', () {
      cubit.startWorkout();
      cubit.addExercise(exerciseId: 1, name: 'A');
      cubit.addExercise(exerciseId: 2, name: 'B');
      cubit.addExercise(exerciseId: 3, name: 'C');
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 20, reps: 5);
      cubit.logSet(exerciseId: 3, exerciseName: 'C', weight: 30, reps: 5);
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 25, reps: 5);

      cubit.removeExercise(2);

      expect(cubit.state.plan.map((e) => (e.exerciseId, e.order)).toList(), [
        (1, 0),
        (3, 1),
      ]);
      expect(cubit.state.sets.map((s) => (s.exerciseId, s.order)).toList(), [
        (1, 0),
        (3, 1),
      ]);
    });

    test('free workout cards survive hydration', () {
      cubit.startWorkout();
      cubit.addExercise(exerciseId: 1, name: 'Bench Press');

      final restored = WorkoutState.fromJson(cubit.state.toJson());
      expect(restored.planTitle, isNull);
      expect(restored.plan.single.name, 'Bench Press');
    });

    test('a plan workout keeps its split link through a restore', () async {
      cubit.startPlanWorkout(
        title: 'Push Day',
        splitTitle: 'PPL',
        splitId: 4,
        splitDayId: 0,
        exercises: const [PlanExercise(exerciseId: 1, name: 'Bench Press')],
      );
      cubit.logSet(exerciseId: 1, exerciseName: 'Bench', weight: 60, reps: 8);
      await cubit.discardWorkout();
      expect(cubit.state.splitId, isNull);
      expect(cubit.state.discardedSnapshot!.splitId, 4);

      cubit.restoreDiscardedWorkout();
      expect(cubit.state.planTitle, 'Push Day');
      expect(cubit.state.splitTitle, 'PPL');
      expect(cubit.state.splitId, 4);
      expect(cubit.state.splitDayId, 0);
    });

    test('a free workout clears the split link', () {
      cubit.startPlanWorkout(
        title: 'Push Day',
        splitId: 4,
        splitDayId: 1,
        exercises: const [],
      );
      cubit.startWorkout();
      expect(cubit.state.splitId, isNull);
      expect(cubit.state.splitDayId, isNull);
      expect(cubit.state.splitTitle, isNull);
    });

    test('a gym picked for the next workout lasts that one workout', () async {
      final away = Gym(name: 'Away', order: 1)..id = 5;
      cubit.pickNextGym(away);
      expect(cubit.state.isInProgress, isFalse);
      expect(cubit.state.nextGymId, 5);

      cubit.startWorkout(gym: away);
      expect(cubit.state.gymName, 'Away');
      expect(cubit.state.nextGymId, isNull, reason: 'used up by the start');
      await cubit.discardWorkout();
      expect(cubit.state.nextGymId, isNull);
    });

    test('reorderExercise moves a card and renumbers the plan', () {
      cubit.startWorkout();
      cubit.addExercise(exerciseId: 1, name: 'A');
      cubit.addExercise(exerciseId: 2, name: 'B');
      cubit.addExercise(exerciseId: 3, name: 'C');
      cubit.logSet(exerciseId: 2, exerciseName: 'B', weight: 10, reps: 5);

      cubit.reorderExercise(0, 2);
      expect(cubit.state.plan.map((e) => e.name), ['B', 'C', 'A']);
      expect(cubit.state.plan.map((e) => e.order), [0, 1, 2]);
      expect(cubit.state.sets.single.exerciseName, 'B');

      cubit.reorderExercise(2, 0);
      expect(cubit.state.plan.map((e) => e.name), ['A', 'B', 'C']);
      cubit.reorderExercise(7, 0);
      expect(cubit.state.plan.map((e) => e.name), ['A', 'B', 'C']);
    });

    group('a superset', () {
      List<PlannedSet> sets(int count) => [
        for (var i = 0; i < count; i++) PlannedSet(order: i, minReps: 10),
      ];
      String plan() => [
        for (final run in cubit.state.plan.runs)
          cubit.state.plan
              .sublist(run.start, run.end)
              .map((e) => e.name)
              .join('+'),
      ].join(' ');
      bool rests() => cubit.state.lastSetAt != null;
      void log(int id) => cubit.logSet(
        exerciseId: id,
        exerciseName: '$id',
        weight: 10,
        reps: 10,
      );

      setUp(() {
        cubit.startPlanWorkout(
          title: 'Arms',
          exercises: [
            PlanExercise(
              exerciseId: 1,
              name: 'A',
              sets: sets(2),
              restSeconds: 90,
              supersetWithNext: true,
            ),
            PlanExercise(exerciseId: 2, name: 'B', order: 1, sets: sets(1)),
            PlanExercise(exerciseId: 3, name: 'C', order: 2, sets: sets(1)),
          ],
        );
      });

      test('rests only once its round is done, as long as its first', () {
        log(1);
        expect(rests(), isFalse);
        log(2);
        expect(rests(), isTrue);
        expect(cubit.state.restSeconds, 90);
        log(1);
        expect(rests(), isTrue, reason: 'nothing left of the other one');
        log(3);
        expect(cubit.state.restSeconds, isNull);
        expect(
          cubit.state.sets.last.restBeforeSeconds,
          isNotNull,
          reason: 'measured from the set before, rested or not',
        );
      });

      test('moves as one, survives a restart and comes apart', () {
        cubit.reorderExercise(0, 1);
        expect(plan(), 'C A+B');
        final restored = WorkoutState.fromJson(cubit.state.toJson());
        expect(restored, cubit.state);
        expect(restored.plan[1].supersetWithNext, isTrue);

        cubit.doSeparately(2);
        expect(plan(), 'C A B');
      });

      test('ends when one of its two exercises is removed', () {
        cubit.removeExercise(2);
        expect(plan(), 'A C');
        log(1);
        expect(rests(), isTrue);
      });
    });

    test('ending an empty workout costs no discarded sets', () async {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      await cubit.discardWorkout();
      final discarded = cubit.state.discardedSnapshot;

      cubit.startWorkout();
      cubit.addExercise(exerciseId: 2, name: 'B');
      final start = cubit.state.startTime;
      await cubit.discardWorkout();
      expect(cubit.state.discardedSnapshot, discarded);

      cubit.undoEmptyEnd();
      expect(cubit.state.isInProgress, isTrue);
      expect(cubit.state.startTime, start);
      expect(cubit.state.plan.single.name, 'B');
      expect(cubit.state.discardedSnapshot, discarded);
      expect(cubit.state.endedEmpty, isNull);
    });

    test('workouts that can come back hold on to their exercises', () async {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      await cubit.discardWorkout();
      cubit.startWorkout();
      expect(cubit.state.restorableUses(1), isTrue);

      cubit.addExercise(exerciseId: 2, name: 'B');
      await cubit.discardWorkout();
      expect(cubit.state.restorableUses(2), isTrue);
    });

    test('restore slots survive starting a later workout', () async {
      cubit.startWorkout();
      cubit.logSet(exerciseId: 1, exerciseName: 'A', weight: 10, reps: 5);
      await cubit.discardWorkout();
      final discarded = cubit.state.discardedSnapshot;

      cubit.startWorkout();
      expect(cubit.state.discardedSnapshot, discarded);
      expect(cubit.state.canRestoreDiscarded(), isFalse);

      await cubit.endWorkout();
      expect(cubit.state.isInProgress, isFalse);
      expect(cubit.state.canRestoreDiscarded(), isTrue);
    });
  });
}
