// One Isar-backed case per file: each *_test.dart runs in its own
// flutter_tester process with a fresh libisar native worker pool (see
// docs/internals/14_isar-tests.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUpAll(initIsarCore);
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  testWidgets('split edits wait in a draft until reviewed, or are discarded', (
    tester,
  ) async {
    useTallWindow(tester);
    late TrackerRepository repo;
    late int splitId;
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSessionSchema,
        WorkoutSplitSchema,
      ], name: 'splits_page_draft');
      repo = TrackerRepository(isar);
      splitId = await repo.splits.put(
        WorkoutSplit(
          title: 'PPL',
          order: 0,
          splitDays: [
            WorkoutSplitDay(title: 'Push'),
            WorkoutSplitDay(title: 'Pull'),
          ],
        ),
      );
      await repo.splits.put(
        WorkoutSplit(
          title: 'Upper Lower',
          order: 1,
          splitDays: [WorkoutSplitDay(title: 'Upper')],
        ),
      );
    });

    final app = await pumpRealApp(tester, repo);
    await pumpUntil(tester, find.byType(FBottomNavigationBar));
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(3);
    await pumpUntil(tester, find.text('Pull'));

    // A rename lands in the draft, not in the database.
    await tester.tap(fButtonByTooltip('Split options').first);
    await pumpRounds(tester, 3);
    await tester.tap(find.text('Rename'));
    await pumpRounds(tester, 4);
    await tester.enterText(find.byType(TextField), 'Push Pull Legs');
    await tester.tap(fButtonByTooltip('Done renaming'));
    await pumpUntil(tester, find.text('1 unsaved change'));
    await pumpRounds(tester, 4);
    expect(find.text('Push Pull Legs'), findsOneWidget);
    expect(app.drafts.state.entries.containsKey(splitId), isTrue);
    final beforeDiscard = await runWithApp(
      tester,
      () => repo.splits.getById(splitId),
    );
    expect(beforeDiscard!.title, 'PPL');

    // Discarding brings the saved split back.
    await tester.tap(find.text('Review'));
    await pumpUntil(tester, find.text('Review changes'));
    await pumpRounds(tester, 3);
    await tester.tap(find.text('Discard change'));
    await pumpUntil(tester, find.text('Discard 1 change?'));
    await pumpRounds(tester, 3);
    await tester.tap(find.text('Discard change').last);
    await pumpWhile(tester, () => app.drafts.state.entries.isNotEmpty);
    await pumpRounds(tester, 6);
    expect(app.drafts.state.entries, isEmpty);
    final saved = await runWithApp(tester, () => repo.splits.getById(splitId));
    expect(saved!.title, 'PPL');
    expect(saved.splitDays.map((d) => d.title), ['Push', 'Pull']);

    // A day that was never saved is the only change: nothing could bring it
    // back, so its menu and its swipe both ask.
    app.drafts.edit(
      saved,
      (draft) => draft
          .addDay('Legs')
          .updateDay(2, (day) => day.copyWith(description: 'Quads')),
    );
    await pumpUntil(tester, find.text('Legs'));
    await pumpRounds(tester, 4);
    await tester.drag(find.text('Legs'), const Offset(-300, 0));
    await pumpRounds(tester, 4);
    await tester.tap(find.text('Delete').hitTestable());
    await pumpRounds(tester, 6);
    expect(find.text('Delete Legs?'), findsOneWidget);
    await tester.tap(find.text('Keep day'));
    await pumpRounds(tester, 6);
    expect(app.drafts.state.entries[splitId]!.draft.days, hasLength(3));

    await tester.tap(find.text('Legs'));
    await pumpUntil(tester, find.text('Day name'));
    await pumpRounds(tester, 6);
    await tester.tap(fButtonByTooltip('Day options'));
    await pumpRounds(tester, 4);
    await tester.tap(find.text('Delete day'));
    await pumpRounds(tester, 6);
    expect(find.text('Delete Legs?'), findsOneWidget);
    await tester.tap(find.text('Delete day').last);
    await pumpRounds(tester, 8);
    expect(app.drafts.state.entries, isEmpty);
    expect(find.text('Day name'), findsNothing);
  });
}
