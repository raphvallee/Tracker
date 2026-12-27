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
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/settings/widgets/gyms_page.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/isar_app_helpers.dart';
import '../../../testing/session_edit_helpers.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUpAll(initIsarCore);

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets('saving the first gym can give it to the workouts without one', (
    tester,
  ) async {
    late TrackerRepository repo;
    final day = DateTime(2026, 1, 1, 10);
    await tester.runAsync(() async {
      final isar = await openTestIsar([
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
        WorkoutSessionSchema,
      ], name: 'first_gym_past_workouts');
      repo = TrackerRepository(isar);
      await repo.sessions.putAll([
        WorkoutSession(title: 'A', startTime: day, endTime: day),
        WorkoutSession(title: 'B', startTime: day, endTime: day),
        // At a gym deleted since.
        WorkoutSession(title: 'C', startTime: day, endTime: day, gymId: 99),
      ]);
    });
    Future<List<int?>> gymIds() async {
      final sessions = await runWithApp(tester, repo.sessions.getAll);
      sessions.sort((a, b) => a.title.compareTo(b.title));
      return [for (final session in sessions) session.gymId];
    }

    await pumpRealApp(tester, repo);
    await pumpRounds(tester);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    pushTo<void>(navigator.context, const GymsPage());
    await pumpUntil(tester, find.text('Add a gym'));

    await tester.tap(find.text('Add a gym'));
    await pumpUntil(tester, find.text('Gym name'));
    await pumpRounds(tester);
    await tester.enterText(find.byType(EditableText).first, 'Home');
    await pumpRounds(tester);
    await tester.tap(find.widgetWithText(FButton, 'Save'));
    await pumpUntil(tester, find.text('Were your past workouts at this gym?'));
    expect(find.textContaining('2 past workouts'), findsOneWidget);

    await pumpRounds(tester);
    await tester.tap(find.text('Yes, add 2 workouts'));
    await pumpUntil(tester, find.text('Undo'));
    final gym = (await runWithApp(tester, repo.gyms.getAll)).single;
    expect(await gymIds(), [gym.id, gym.id, 99]);

    // The toast slides in before it takes taps.
    await pumpRounds(tester);
    await tester.tap(find.widgetWithText(FButton, 'Undo'));
    await waitForRealIo(
      tester,
      () async =>
          (await repo.sessions.getAll()).every((s) => s.gymId != gym.id),
    );
    await pumpRounds(tester, 10);
    expect(find.text('Undo'), findsNothing);
    expect(await gymIds(), [null, null, 99]);

    await tester.pump(const Duration(seconds: 10));
  });
}
