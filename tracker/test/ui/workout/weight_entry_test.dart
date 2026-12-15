import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

void main() {
  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  Future<WorkoutCubit> pumpLogger(
    WidgetTester tester, {
    WeightUnit unit = WeightUnit.kilograms,
  }) async {
    useTallWindow(tester);
    final cubit = await pumpApp(tester, unit: unit);
    cubit.startPlanWorkout(
      title: 'Push',
      exercises: const [
        PlanExercise(exerciseId: 1, name: 'Bench Press', order: 0),
      ],
    );
    await openExercise(tester, 'Bench Press');
    return cubit;
  }

  Finder inputOf(int index) => find
      .descendant(
        of: find.byType(TextField).at(index),
        matching: find.byType(EditableText),
      )
      .first;

  String textOf(WidgetTester tester, int index) =>
      tester.widget<EditableText>(inputOf(index)).controller.text;

  Future<void> enterSet(
    WidgetTester tester, {
    required String weight,
    String reps = '5',
  }) async {
    await tester.enterText(inputOf(0), weight);
    await tester.enterText(inputOf(1), reps);
  }

  Future<void> addSet(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> tapInDialog(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(FDialog), matching: find.text(label)),
    );
    await tester.pumpAndSettle();
  }

  group('negative weight (assisted machine)', () {
    testWidgets('asks first and logs only when confirmed', (tester) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '-20', reps: '8');
      await addSet(tester);

      expect(find.text('Assisted machine?'), findsOneWidget);
      expect(cubit.state.sets, isEmpty);

      await tapInDialog(tester, 'Yes, log it');
      expect(cubit.state.sets.single.weight, -20);
      expect(textOf(tester, 0), '-20');
      expect(textOf(tester, 1), '8');
    });
  });

  group('zero and range', () {
    testWidgets('above 10000 is rejected without a prompt', (tester) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '10001');
      await addSet(tester);

      expect(find.text('Must be between -1000 and 10000'), findsOneWidget);
      expect(find.text("That's a lot of weight"), findsNothing);
      expect(cubit.state.sets, isEmpty);
    });
  });

  group('heavy weight (kilograms)', () {
    testWidgets('above 500 kg asks, and going back logs nothing', (
      tester,
    ) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '500.5');
      await addSet(tester);

      expect(find.text("That's a lot of weight"), findsOneWidget);
      expect(find.textContaining('500.5 kg is above 500 kg'), findsOneWidget);
      await tapInDialog(tester, 'Go back');
      expect(cubit.state.sets, isEmpty);
    });
  });

  group('heavy weight (pounds)', () {
    testWidgets('1000 lb is not heavy, even though it is over 500', (
      tester,
    ) async {
      final cubit = await pumpLogger(tester, unit: WeightUnit.pounds);
      await enterSet(tester, weight: '1000');
      await addSet(tester);

      expect(find.text("That's a lot of weight"), findsNothing);
      expect(cubit.state.sets.single.weight, closeTo(453.59, 0.01));
      expect(textOf(tester, 0), '1000');
    });
  });
}
