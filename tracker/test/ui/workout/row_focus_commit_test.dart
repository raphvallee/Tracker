import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

final _plan = [
  PlannedSet(order: 0, minReps: 10),
  PlannedSet(order: 1, minReps: 8, maxReps: 12),
  PlannedSet(order: 2, minReps: 6),
];

Future<WorkoutCubit> pumpPlan(WidgetTester tester) async {
  useTallWindow(tester);
  final cubit = await pumpApp(tester);
  cubit.startPlanWorkout(
    title: 'Push',
    exercises: [
      PlanExercise(exerciseId: 1, name: 'Bench Press', order: 0, sets: _plan),
    ],
  );
  await openExercise(tester, 'Bench Press');
  return cubit;
}

/// Presses the dock's Log, which logs the open row.
Future<void> log(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp(r'^Log \S+ kg')).first);
  await tester.pumpAndSettle();
}

/// Taps the page title: a tap outside the fields is what leaves a row.
Future<void> tapOutside(WidgetTester tester) async {
  await tester.tap(find.text('Bench Press').last);
  await tester.pumpAndSettle();
}

List<String> texts(WidgetTester tester, int rows) => [
  for (var i = 0; i < rows; i++) ...[
    textIn(tester, weightField(i)),
    textIn(tester, repsField(i)),
  ],
];

void main() {
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  testWidgets('only Log logs a set: leaving a row keeps what was typed', (
    tester,
  ) async {
    final cubit = await pumpPlan(tester);
    await typeSet(tester, 0, weight: '60');
    await tapOutside(tester);
    expect(cubit.state.sets, isEmpty, reason: 'reps were never typed');

    await typeSet(tester, 0, reps: '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(cubit.state.sets, isEmpty, reason: 'keyboard closed');

    await typeSet(tester, 1, weight: '70');
    await tester.pumpAndSettle();
    expect(cubit.state.sets, isEmpty, reason: 'on to another row');
    expect(texts(tester, 2), ['60', '9', '70', '']);

    await typeSet(tester, 0, weight: '60');
    await tester.pumpAndSettle();
    await log(tester);
    expect(cubit.state.sets.map((s) => (s.weight, s.reps)), [(60, 9)]);
    expect(texts(tester, 2), ['60', '9', '70', '']);
  });

  testWidgets('a row filled out of order logs into the first open row', (
    tester,
  ) async {
    final cubit = await pumpPlan(tester);

    await typeSet(tester, 2, weight: '80', reps: '6');
    await tester.pumpAndSettle();
    await log(tester);

    expect(cubit.state.sets, hasLength(1));
    expect(find.byType(TextField), findsNWidgets(6));
    expect(texts(tester, 3), ['80', '6', '', '', '', '']);
  });

  testWidgets('clearing a logged row leaves no stale copy behind', (
    tester,
  ) async {
    final cubit = await pumpPlan(tester);
    for (final weight in [60.0, 70.0, 80.0]) {
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: weight,
        reps: 5,
      );
    }
    await tester.pumpAndSettle();

    await typeSet(tester, 1, weight: '', reps: '');
    await tapOutside(tester);

    expect(cubit.state.sets.map((s) => s.weight).toList(), [60, 80]);
    expect(texts(tester, 3), ['60', '5', '80', '5', '', '']);
  });

  testWidgets('a time typed over a held one survives reopening the page', (
    tester,
  ) async {
    final cubit = await pumpPlan(tester);
    cubit.startHold(1);
    cubit.emit(cubit.state.copyWith(hold: cubit.state.hold!.stoppedAt(45)));
    final start = cubit.state.hold!.start;
    await tester.pumpAndSettle();

    await typeSet(tester, 0, reps: '50');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    // The hold stays, so the rest before the set still ends where it began.
    expect(cubit.state.hold!.held, 50);
    expect(cubit.state.hold!.start, start);

    Navigator.of(tester.element(weightField(0))).pop();
    await tester.pumpAndSettle();
    await openExercise(tester, 'Bench Press');
    expect(textIn(tester, repsField(0)), '50');
  });

  testWidgets('a logged set stays editable: a corrected rep count saves', (
    tester,
  ) async {
    final cubit = await pumpPlan(tester);
    await typeSet(tester, 0, weight: '60', reps: '8');
    await tester.pumpAndSettle();
    await log(tester);
    expect(cubit.state.sets.single.reps, 8);

    await typeSet(tester, 0, reps: '7');
    await tapOutside(tester);
    expect(cubit.state.sets, hasLength(1));
    expect(cubit.state.sets.single.reps, 7);
    expect(cubit.state.sets.single.weight, 60);
  });
}
