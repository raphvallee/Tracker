// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/session_edit_helpers.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('a stale draft is not written over a newer save', (tester) async {
    final seeded = await pumpPersistenceApp(tester, 'session_edit_stale');
    await tester.tap(find.text('Edit'));
    await settleSessionFlow(tester);
    await renameWorkout(tester, 'Pull');

    final id = seeded.session.id;
    await runWithApp(tester, () async {
      final other = (await seeded.repo.sessions.getById(id))!;
      other.sets = [other.sets.first..weight = 85, other.sets.last];
      await seeded.repo.sessions.put(other);
    });
    await tapSaveBar(tester);
    await waitForText(tester, 'Workout changed elsewhere');

    final saved = await waitForSession(tester, seeded.repo, id);
    expect(saved.title, 'Push');
    expect(saved.sets.first.weight, 85);
  });
}
