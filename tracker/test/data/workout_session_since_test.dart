// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../testing/test_helpers.dart';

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
    ], name: 'workout_session_since');
    repo = TrackerRepository(isar);
  });

  tearDown(() => isar.close());

  test(
    'since scopes getAll and getTimelineSync, before reads reach back',
    () async {
      final blockStart = DateTime(2026, 2, 1, 9);

      final oldId = await repo.sessions.put(
        WorkoutSession(
          title: 'Old',
          startTime: DateTime(2026, 1, 1, 9),
          endTime: DateTime(2026, 1, 1, 10),
          sets: [WorkoutSet(exerciseId: 1, weight: 60, reps: 10, order: 0)],
        ),
      );
      final blockId = await repo.sessions.put(
        WorkoutSession(
          title: 'Block start',
          startTime: blockStart,
          endTime: DateTime(2026, 2, 1, 10),
          sets: [WorkoutSet(exerciseId: 1, weight: 70, reps: 8, order: 0)],
        ),
      );
      final laterId = await repo.sessions.put(
        WorkoutSession(
          title: 'Later',
          startTime: DateTime(2026, 3, 1, 9),
          endTime: DateTime(2026, 3, 1, 10),
          sets: [WorkoutSet(exerciseId: 1, weight: 80, reps: 6, order: 0)],
        ),
      );

      final scoped = repo.sessions.since(blockStart);

      // Scoped getAll excludes the old session and includes the one
      // exactly at the block start.
      expect((await scoped.getAll()).map((s) => s.title), [
        'Block start',
        'Later',
      ]);
      expect((await repo.sessions.since(null).getAll()).map((s) => s.id), [
        oldId,
        blockId,
        laterId,
      ], reason: 'since(null) sees everything');

      // The sync property query is scoped too, ids aligned with starts.
      final timeline = scoped.getTimelineSync();
      expect(timeline.ids, [laterId, blockId]);
      expect(timeline.starts, [DateTime(2026, 3, 1, 9), blockStart]);

      // On the unscoped repo, the last performance strictly before the
      // block start reaches back over it (the boundary session itself
      // is not returned).
      final beforeBlock = await repo.sessions.getPreviousPerformanceBefore(
        1,
        blockStart,
      );
      expect(beforeBlock!.date, DateTime(2026, 1, 1, 9));
      expect(beforeBlock.sets.single.weight, 60);
    },
  );
}
