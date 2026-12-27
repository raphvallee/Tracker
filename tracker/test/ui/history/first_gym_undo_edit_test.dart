// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/workout/widgets/past_workouts_gym.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/session_edit_helpers.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('edits made after Yes can be saved after its Undo', (
    tester,
  ) async {
    final seeded = await pumpPersistenceApp(tester, 'first_gym_undo_edit');
    final repo = seeded.repo;
    final id = seeded.session.id;
    final gym = Gym(name: 'First', isPrimary: true);
    await runWithApp(tester, () async {
      await repo.sessions.put(seeded.session..gymId = null);
      for (final seededGym in await repo.gyms.getAll()) {
        await repo.gyms.delete(seededGym.id);
      }
    });
    await runWithApp(tester, () => repo.gyms.put(gym));
    await pumpRounds(tester);
    unawaited(
      askPastWorkoutsGym(tester.element(find.byType(SessionDetailPage)), gym),
    );
    await pumpUntil(tester, find.text('Yes'));
    await pumpRounds(tester);
    await tester.tap(find.text('Yes'));
    await pumpUntil(tester, find.text('Undo'));

    await tester.tap(find.text('Edit'));
    await settleSessionFlow(tester);
    final page = find.byType(SessionEditPage);
    final gymRow = find.descendant(of: page, matching: find.text('First'));
    expect(gymRow, findsOneWidget);
    await tester.tap(find.textContaining('80 kg × 5'));
    await settleSessionFlow(tester);
    await tester.tap(find.bySemanticsLabel('Increase weight'));
    await settleSessionFlow(tester);

    await tester.tap(find.widgetWithText(FButton, 'Undo').last);
    await waitForSession(tester, repo, id, (saved) => saved.gymId == null);
    await pumpRounds(tester);
    expect(gymRow, findsNothing);

    await tapSaveBar(tester);
    final saved = await waitForSession(
      tester,
      repo,
      id,
      (saved) => saved.sets.first.weight != 80,
    );
    expect(saved.gymId, isNull);
    await tester.pump(const Duration(seconds: 10));
  });
}
