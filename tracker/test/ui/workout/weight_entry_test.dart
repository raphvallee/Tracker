import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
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
    await tester.pump();
    await tester.tap(find.textContaining(RegExp(r'^Log \S+ (kg|lb)')).first);
    await tester.pumpAndSettle();
  }

  Future<void> tapInDialog(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmSheet),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('negative weight (assisted machine)', () {
    testWidgets('asks first and logs only when confirmed', (tester) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '-20', reps: '8');
      await addSet(tester);

      expect(find.text('Log -20 kg × 8?'), findsOneWidget);
      expect(cubit.state.sets, isEmpty);

      await tapInDialog(tester, 'Log as assisted');
      expect(cubit.state.sets.single.weight, -20);
      expect(textOf(tester, 0), '-20');
      expect(textOf(tester, 1), '8');
    });
  });

  group('switching kg and lb with the exercise open', () {
    testWidgets('values are converted, and a logged set keeps its weight', (
      tester,
    ) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '80');
      await addSet(tester);
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
      await tester.enterText(inputOf(2), '100');

      tester
          .element(find.byType(TextField).first)
          .read<SettingsCubit>()
          .setUnit(WeightUnit.pounds);
      await tester.pumpAndSettle();
      expect(textOf(tester, 0), '176.37');
      expect(textOf(tester, 2), '220.46');

      // Leaving a logged row saves what its fields say.
      await tester.tap(find.byType(TextField).at(1));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.weight, 80);
    });
  });

  group('zero and range', () {
    testWidgets('above 10000 is rejected without a prompt', (tester) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '10001');
      await addSet(tester);

      expect(find.text('Must be between -1000 and 10000 kg'), findsOneWidget);
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(cubit.state.sets, isEmpty);
    });
  });

  group('heavy weight (kilograms)', () {
    testWidgets('above 500 kg asks, and Change weight goes back to the field', (
      tester,
    ) async {
      final cubit = await pumpLogger(tester);
      await enterSet(tester, weight: '500.5');
      await addSet(tester);

      expect(find.text('Log 500.5 kg × 5?'), findsOneWidget);
      await tapInDialog(tester, 'Change weight');
      expect(cubit.state.sets, isEmpty);

      // The weight is open again and selected: typing replaces it.
      final weight = tester.widget<EditableText>(inputOf(0));
      expect(weight.focusNode.hasFocus, isTrue);
      expect(weight.controller.selection.textInside('500.5'), '500.5');
    });
  });

  group('heavy weight (pounds)', () {
    testWidgets('1000 lb is not heavy, even though it is over 500', (
      tester,
    ) async {
      final cubit = await pumpLogger(tester, unit: WeightUnit.pounds);
      await enterSet(tester, weight: '1000');
      await addSet(tester);

      expect(find.byType(ConfirmSheet), findsNothing);
      expect(cubit.state.sets.single.weight, closeTo(453.59, 0.01));
      expect(textOf(tester, 0), '1000');
    });
  });
}
