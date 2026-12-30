// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/welcome.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../testing/fakes/in_memory_storage.dart';
import '../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  test('the guide is due until it is over, and never over old data', () async {
    final isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSessionSchema,
      WorkoutSplitSchema,
    ], name: 'welcome');
    addTearDown(isar.close);
    final repo = TrackerRepository(isar);
    final storage = InMemoryStorage();

    expect((await Welcome.of(repo, storage)).due, isTrue);
    final welcome = await Welcome.of(repo, storage);
    expect(welcome.due, isTrue, reason: 'opened again before it was over');
    await welcome.finish();
    await welcome.over;
    expect((await Welcome.of(repo, storage)).due, isFalse);

    final updated = InMemoryStorage();
    await repo.splits.put(WorkoutSplit(title: 'Mine'));
    expect((await Welcome.of(repo, updated)).due, isFalse);
  });
}
