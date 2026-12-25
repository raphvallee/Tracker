// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/workout/widgets/block_previous.dart';

import '../../../testing/test_helpers.dart';

void main() {
  late Isar isar;
  late TrackerRepository repo;

  setUpAll(initIsarCore);

  setUp(() async {
    isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ], name: 'block_previous');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test('block data wins, carry-over scales, blank gives null', () async {
    final blockStart = DateTime(2026, 2, 1, 9);
    final block = TrainingBlock(start: blockStart, carryOverPercent: 80);
    final blank = TrainingBlock(start: blockStart);

    WorkoutSession session(
      String title,
      DateTime start,
      int exerciseId,
      double weight, {
      int? gymId,
    }) => WorkoutSession(
      title: title,
      startTime: start,
      endTime: start.add(const Duration(hours: 1)),
      gymId: gymId,
      sets: [WorkoutSet(exerciseId: exerciseId, weight: weight, reps: 10)],
    );

    // Exercise 1 was lifted before and inside the block; exercise 2 only
    // before it.
    await repo.sessions.put(
      session('Old one', DateTime(2026, 1, 1, 9), 1, 100, gymId: 9),
    );
    await repo.sessions.put(
      session('In block', DateTime(2026, 2, 10, 9), 1, 60, gymId: 9),
    );
    await repo.sessions.put(
      session('Old two', DateTime(2026, 1, 5, 9), 2, 50, gymId: 3),
    );

    // In-block data wins, unscaled and unlabelled.
    final inside = await blockPreviousPerformance(repo, 1, block: block);
    expect(inside!.sets.single.weight, 60);
    expect(inside.carryOverPercent, isNull);
    expect(carryOverLabel(inside), isNull);

    // Nothing in the block yet: the last performance before it, at 80%,
    // keeping its gym so a machine there still converts.
    final carried = await blockPreviousPerformance(
      repo,
      2,
      block: block,
      unit: WeightUnit.kilograms,
    );
    expect(carried!.sets.single.weight, 40);
    expect(carried.sets.single.reps, 10);
    expect(carried.gymId, 3);
    expect(carried.carryOverPercent, 80);
    expect(carryOverLabel(carried), 'From your last block at 80%');

    // A blank block gives nothing, as for a brand-new exercise.
    expect(await blockPreviousPerformance(repo, 2, block: blank), isNull);

    // No block reads everything, unscaled.
    final everything = await blockPreviousPerformance(repo, 2);
    expect(everything!.sets.single.weight, 50);
    expect(everything.carryOverPercent, isNull);
  });
}
