// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/session_edit_helpers.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('typed reps are not saved as seconds after a switch', (
    tester,
  ) async {
    final seeded = await pumpPersistenceApp(tester, 'session_edit_switched');
    final plank = Exercise(
      title: 'Plank',
      primaryMuscle: [Muscle.values.first],
      equipment: [Equipment.bodyweight],
    );
    await runWithApp(tester, () async {
      plank.id = await seeded.repo.exercises.put(plank);
    });
    await tester.tap(find.text('Edit'));
    await settleSessionFlow(tester);
    await tester.tap(find.text('Add exercise'));
    await settleSessionFlow(tester);
    await waitForText(tester, 'Plank');
    await tester.tap(find.text('Plank'));
    await settleSessionFlow(tester);

    // The added card waits on the database.
    for (var round = 0; round < 8; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settleSessionFlow(tester);
    }
    await runWithApp(
      tester,
      () => seeded.repo.exercises.put(plank..timed = true),
    );
    await tapSaveBar(tester);

    await waitForText(
      tester,
      'Plank changed between timed and counted. Remove its sets and add it '
      'again to save.',
    );
    final saved = await waitForSession(tester, seeded.repo, seeded.session.id);
    expect(saved.sets, hasLength(2));
  });
}
