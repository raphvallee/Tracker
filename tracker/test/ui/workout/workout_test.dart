// No Isar here: the cubit's persistence and the repository-backed flows live
// one per file in workout_*_test.dart (docs/internals/14_isar-tests.md).

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart' show Text, TextField;
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/workout_overview.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/test_helpers.dart';
import '../../../testing/workout_helpers.dart';

List<PlannedSet> _sets(int count, int min, [int? max]) => [
  for (var i = 0; i < count; i++)
    PlannedSet(order: i, minReps: min, maxReps: max),
];

Future<WorkoutCubit> pumpPush(WidgetTester tester) async {
  useTallWindow(tester);
  final cubit = await pumpApp(tester);
  cubit.startPlanWorkout(
    title: 'Push Day',
    splitTitle: 'PPL',
    exercises: [
      PlanExercise(
        exerciseId: 1,
        name: 'Bench Press',
        order: 0,
        sets: _sets(2, 8, 12),
      ),
      PlanExercise(
        exerciseId: 2,
        name: 'Overhead Press',
        order: 1,
        sets: _sets(3, 6, 8),
      ),
    ],
  );
  return cubit;
}

/// The keypad typing [what].
Finder keypadFor(String what) => find.byWidgetPredicate(
  (widget) => widget is NumberKeypad && widget.semanticsLabel == what,
);

void main() {
  setUp(() => HydratedBloc.storage = InMemoryStorage());

  group('Rest clock', () {
    testWidgets(
      'the timer counts the rest down beside Log and buzzes at 0:00',
      (tester) async {
        final buzzes = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method.startsWith('HapticFeedback')) {
              buzzes.add(call.method);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final cubit = await pumpPush(tester);
        settingsOf(tester)
          ..setRestClock(RestClock.timer)
          ..setDefaultRest(60);
        await openWorkoutTab(tester);
        cubit.logSet(
          exerciseId: 1,
          exerciseName: 'Bench Press',
          weight: 60,
          reps: 8,
        );
        await tester.tap(find.text('Continue Bench Press'));
        await tester.pumpAndSettle();

        expect(find.text('Rest left'), findsOneWidget);
        expect(find.text('Resting'), findsNothing, reason: 'not the stopwatch');
        // The rest runs on the real clock, the test on fake time: leave
        // about 10 s for a slow machine.
        expect(find.textContaining(RegExp(r'^(1:00|0:5\d)$')), findsOneWidget);

        await tester.pump(const Duration(seconds: 50));
        expect(buzzes.where((m) => m == 'HapticFeedback.vibrate'), isEmpty);
        await tester.pump(const Duration(seconds: 11));
        expect(buzzes, ['HapticFeedback.vibrate'], reason: 'once, at 0:00');
        await tester.pump(const Duration(seconds: 30));
        expect(buzzes, hasLength(1));

        // Back to the stopwatch: as before, nothing to count to.
        settingsOf(tester).setRestClock(RestClock.stopwatch);
        await tester.pumpAndSettle();
        expect(find.text('Resting'), findsOneWidget);
        expect(find.text('Rest left'), findsNothing);
      },
    );
  });

  group('Overview', () {
    testWidgets('the dock offers Finish once the plan is done', (tester) async {
      final cubit = await pumpPush(tester);
      for (final (id, name, count) in [
        (1, 'Bench Press', 2),
        (2, 'Overhead Press', 3),
      ]) {
        for (var i = 0; i < count; i++) {
          cubit.logSet(exerciseId: id, exerciseName: name, weight: 60, reps: 8);
        }
      }
      await openWorkoutTab(tester);

      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      expect(find.text('All 5 sets done'), findsOneWidget);
      expect(find.text('Not started'), findsNothing);
      await tester.tap(find.text('Finish workout').last);
      await tester.pumpAndSettle();
      expect(cubit.state.isInProgress, isFalse);
    });

    testWidgets('swiping an exercise away always asks first', (tester) async {
      final cubit = await pumpPush(tester);
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: 60,
        reps: 8,
      );
      await openWorkoutTab(tester);

      // Two swipes: the first opens the row, the second arms it. An open row
      // covers its own content with the tap-to-close layer, so the drag lands
      // on that: it is still the row's swipe.
      Future<void> swipeAway(String name) async {
        for (var i = 0; i < 2; i++) {
          await tester.drag(
            find.text(name),
            const Offset(-600, 0),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
        }
      }

      await swipeAway('Bench Press');
      expect(find.text('Remove Bench Press?'), findsOneWidget);
      await tester.tap(find.text('Remove exercise'));
      await tester.pumpAndSettle();
      expect(cubit.state.plan.map((e) => e.name), ['Overhead Press']);
      expect(cubit.state.sets, isEmpty);

      // With no sets logged it asks too, and Keep exercise keeps it.
      await swipeAway('Overhead Press');
      expect(find.text('Remove Overhead Press?'), findsOneWidget);
      expect(
        find.text('This will remove it from this workout.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Keep exercise'));
      await tester.pumpAndSettle();
      expect(cubit.state.plan.map((e) => e.name), ['Overhead Press']);

      // Cancelled, the row is shut, so it takes both swipes again.
      await swipeAway('Overhead Press');
      await tester.tap(find.text('Remove exercise'));
      await tester.pumpAndSettle();
      expect(cubit.state.plan, isEmpty);
      expect(
        find.text('Add an exercise to start logging sets.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Finish asks before saving; with nothing logged it ends with Undo',
      (tester) async {
        final cubit = await pumpPush(tester);
        await openWorkoutTab(tester);

        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        expect(cubit.state.isInProgress, isFalse);
        expect(find.text('Push Day ended'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(cubit.state.isInProgress, isTrue);
        expect(cubit.state.plan, hasLength(2));

        cubit.logSet(
          exerciseId: 1,
          exerciseName: 'Bench Press',
          weight: 60,
          reps: 8,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        // One working set of 60 kg x 8 out of five planned.
        expect(find.text('4 sets left'), findsOneWidget);
        expect(find.textContaining('1 set done, '), findsOneWidget);
        expect(find.textContaining('480 kg lifted'), findsOneWidget);
        expect(find.text('1 set left'), findsOneWidget);
        expect(find.text('Not started'), findsOneWidget);
        await tester.tap(find.text('Keep going'));
        await tester.pumpAndSettle();
        expect(cubit.state.isInProgress, isTrue);

        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finish workout').last);
        await tester.pumpAndSettle();
        expect(cubit.state.isInProgress, isFalse);
        expect(cubit.state.savedSnapshot!.planTitle, 'Push Day');
      },
    );

    testWidgets('Discard workout in the menu discards at once', (tester) async {
      final cubit = await pumpPush(tester);
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: 60,
        reps: 8,
      );
      await openWorkoutTab(tester);

      await tester.tap(fButtonByTooltip('Workout options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard workout'));
      await tester.pumpAndSettle();
      expect(cubit.state.isInProgress, isFalse);
      expect(cubit.state.discardedSnapshot, isNotNull);
    });
  });

  group('Exercise page', () {
    testWidgets('Log saves the placeholder values, one tap per set', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press');

      // No history: the plan gives 8 reps, the weight is still missing.
      expect(find.text('Log set 1'), findsOneWidget);
      await tester.tap(find.text('Log set 1'));
      await tester.pumpAndSettle();
      expect(find.text('Must be between -1000 and 10000 kg'), findsOneWidget);
      expect(cubit.state.sets, isEmpty);

      await typeSet(tester, 0, weight: '80');
      await tester.pump();
      // The focused field's keyboard bar repeats the dock's Log button.
      expect(find.text('Log 80 kg × 8'), findsNWidgets(2));
      await tester.tap(find.text('Log 80 kg × 8').first);
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.weight, 80);
      expect(cubit.state.sets.single.reps, 8);

      // Logged while typing: the keyboard bar stays up and moves on to set
      // 2, whose row copies the weight above it.
      expect(find.text('Log 80 kg × 8'), findsNWidgets(2));
      await tester.tap(find.text('Log 80 kg × 8').first);
      await tester.pumpAndSettle();
      expect(cubit.state.sets.map((s) => (s.weight, s.reps)), [
        (80, 8),
        (80, 8),
      ]);

      expect(find.text('Next: Overhead Press'), findsOneWidget);
      await tester.tap(find.text('Next: Overhead Press'));
      await tester.pumpAndSettle();
      expect(find.text('Push Day, exercise 2 of 2'), findsOneWidget);
      expect(find.text('Aim for 6-8 reps'), findsOneWidget);
    });

    testWidgets('partial reps log; outside 0.1 to 2000 is an error', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press');
      await typeSet(tester, 0, weight: '60', reps: '0.05');
      await tester.pump();
      await tester.tap(find.text('Log 60 kg × 0.05').first);
      await tester.pumpAndSettle();
      expect(find.text('Must be between 0.1 and 2000'), findsOneWidget);
      expect(cubit.state.sets, isEmpty);

      await typeSet(tester, 0, reps: '0.5');
      await tester.pump();
      await tester.tap(find.text('Log 60 kg × 0.5').first);
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.reps, 0.5);
    });

    testWidgets('the set badge toggles warm-up before and after logging', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press');

      await tester.tap(labelled('Set 1, tap for a warm-up'));
      await tester.pumpAndSettle();
      await typeSet(tester, 0, weight: '40', reps: '12');
      await leaveRow(tester);
      await tester.tap(find.text('Log 40 kg × 12'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.type, SetType.warmup);
      // Warm-ups do not count: the next row is working set 1.
      expect(find.text('Log 40 kg × 8'), findsOneWidget);
      expect(labelled('Set 1, tap for a warm-up'), findsOneWidget);

      await tester.tap(labelled('Warm-up set, tap for a working set'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.type, SetType.working);
    });

    testWidgets('planned warm-ups open as warm-up rows', (tester) async {
      useTallWindow(tester);
      final cubit = await pumpApp(tester);
      cubit.startPlanWorkout(
        title: 'Push Day',
        exercises: [
          PlanExercise(
            exerciseId: 1,
            name: 'Bench Press',
            sets: [
              PlannedSet(minReps: 12, isWarmup: true),
              PlannedSet(order: 1, minReps: 8, maxReps: 12),
            ],
          ),
        ],
      );
      expect(
        workoutEntries(cubit.state).single.planned,
        1,
        reason: 'warm-ups are not working sets',
      );
      await openExercise(tester, 'Bench Press', prefill: false);

      expect(find.text('Warm-up'), findsOneWidget, reason: 'the open row');
      expect(find.text('Aim for 12 reps'), findsOneWidget);
      expect(labelled('Warm-up set, tap for a working set'), findsOneWidget);
      expect(labelled('Set 1, tap for a warm-up'), findsOneWidget);
      await typeSet(tester, 0, weight: '40', reps: '12');
      await leaveRow(tester);
      await tester.tap(find.text('Log 40 kg × 12'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.type, SetType.warmup);
    });

    testWidgets('the count asked for follows the set rows', (tester) async {
      useTallWindow(tester);
      final cubit = await pumpApp(tester);
      cubit.startPlanWorkout(
        title: 'Push Day',
        exercises: [
          PlanExercise(
            exerciseId: 1,
            name: 'Bench Press',
            sets: [
              PlannedSet(minReps: 12, isWarmup: true),
              PlannedSet(order: 1, minReps: 8),
              PlannedSet(order: 2, minReps: 8),
            ],
          ),
        ],
      );
      for (final type in [SetType.warmup, SetType.working]) {
        cubit.logSet(
          exerciseId: 1,
          exerciseName: 'Bench Press',
          weight: 60,
          reps: 8,
          type: type,
        );
      }
      await openExercise(tester, 'Bench Press');
      expect(weightField(2), findsOneWidget);

      for (var i = 0; i < 2; i++) {
        await tester.timedDrag(
          weightField(2),
          const Offset(-700, 0),
          const Duration(milliseconds: 300),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(find.byType(TextField), findsNWidgets(4));
      expect(cubit.state.sets, hasLength(2));

      await tester.tap(find.textContaining('exercise 1 of 1'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 1'), findsOneWidget);
      expect(find.text('1 of 1 set'), findsOneWidget);

      await tester.tap(find.text('Bench Press').first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(4), reason: 'still gone');

      Future<void> expectCount(String count) async {
        await tester.tap(find.textContaining('exercise 1 of 1'));
        await tester.pumpAndSettle();
        expect(find.text(count), findsOneWidget);
        await tester.tap(find.text('Bench Press').first);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
      await expectCount('1 of 2');
      expect(find.byType(TextField), findsNWidgets(6), reason: 'kept');

      // The logged warm-up counts as a working set, and back.
      await tester.tap(labelled('Warm-up set, tap for a working set'));
      await tester.pumpAndSettle();
      await expectCount('2 of 3');
      await tester.tap(labelled('Set 1, tap for a warm-up'));
      await tester.pumpAndSettle();
      await expectCount('1 of 2');

      // A logged set deleted is open again, as the kind it was.
      for (var i = 0; i < 2; i++) {
        await tester.timedDrag(
          weightField(0),
          const Offset(-700, 0),
          const Duration(milliseconds: 300),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(cubit.state.sets.single.type, SetType.working);
      expect(cubit.state.plan.single.sets.map((set) => set.isWarmup), [
        false,
        true,
        false,
      ]);
      await expectCount('1 of 2');
    });

    testWidgets('a set typed but not logged is kept until it is logged', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press');
      await typeSet(tester, 1, weight: '62.5', reps: '9');
      Future<void> leaveAndReturn() async {
        await tester.tap(find.textContaining('exercise 1 of 2'));
        await tester.pumpAndSettle();
        expect(find.text('Not logged yet: 62.5 kg × 9'), findsOneWidget);
        await tester.tap(find.text('Bench Press').first);
        await tester.pumpAndSettle();
      }

      await leaveAndReturn();
      expect(cubit.state.sets, isEmpty);
      expect(textIn(tester, weightField(1)), '62.5');
      expect(textIn(tester, repsField(1)), '9');
      expect(
        WorkoutState.fromJson(cubit.state.toJson()).plan,
        cubit.state.plan,
      );

      // It follows its row when the one above goes, and ends with Log.
      for (var i = 0; i < 2; i++) {
        await tester.timedDrag(
          weightField(0),
          const Offset(-700, 0),
          const Duration(milliseconds: 300),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      await leaveAndReturn();
      expect(textIn(tester, weightField(0)), '62.5');
      await tester.tap(find.text('Log 62.5 kg × 9'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.reps, 9);
      expect(cubit.state.plan.first.typed, isEmpty);
    });

    testWidgets('a logged set goes in two swipes, never one', (tester) async {
      final cubit = await pumpPush(tester);
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: 60,
        reps: 8,
      );
      cubit.logSet(
        exerciseId: 1,
        exerciseName: 'Bench Press',
        weight: 65,
        reps: 8,
      );
      await openExercise(tester, 'Bench Press');

      // An open row covers its fields with a layer that closes it on a tap, so
      // a swipe from there never hits the field itself.
      Future<void> swipe({bool rowOpen = false}) async {
        await tester.timedDrag(
          weightField(0),
          const Offset(-700, 0),
          const Duration(milliseconds: 300),
          warnIfMissed: !rowOpen,
        );
        await tester.pumpAndSettle();
      }

      // However far it goes, one swipe only opens the row on Delete.
      await swipe();
      expect(cubit.state.sets, hasLength(2));
      expect(find.text('Delete'), findsOneWidget);
      // A tap on the row closes it again.
      await tester.tap(weightField(0), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsNothing);
      expect(cubit.state.sets, hasLength(2));

      // Two swipes delete it, no dialog.
      await swipe();
      await swipe(rowOpen: true);
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(cubit.state.sets.single.weight, 65);
      expect(textIn(tester, weightField(0)), '65');

      // Undo puts it back in its row, the others back in theirs.
      expect(find.text('Set 1 deleted'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.map((s) => s.weight), [60, 65]);
      expect(textIn(tester, weightField(0)), '60');
      expect(textIn(tester, weightField(1)), '65');
      cubit.removeSet(0);
      await tester.pumpAndSettle();

      // The revealed Delete is the other second step.
      await swipe();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets, isEmpty);
    });
  });

  group('Number entry', () {
    testWidgets('the keypad types, Next moves to reps and Log saves', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press', entry: NumberEntry.keypadRuler);

      await tester.tap(weightField(0));
      await tester.pumpAndSettle();
      expect(keypadFor('Set 1 weight, in kg'), findsOneWidget);
      for (final key in ['1', '0', '2', '.', '5']) {
        await tester.tap(labelled(key));
        await tester.pump();
      }
      await tester.tap(labelled('Delete'));
      await tester.tap(labelled('Delete'));
      await tester.pump();
      expect(textIn(tester, weightField(0)), '102');

      await tester.tap(labelled('Next'));
      await tester.pumpAndSettle();
      expect(keypadFor('Set 1 reps'), findsOneWidget);
      await tester.tap(labelled('6'));
      await tester.pump();
      expect(
        find.text('Log 102 kg × 6'),
        findsNWidgets(2),
        reason: 'dock and keypad',
      );
      await tester.tap(find.text('Log 102 kg × 6').last);
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.weight, 102);
      expect(cubit.state.sets.single.reps, 6);
      // The keypad stays up and moves on to the next set.
      expect(keypadFor('Set 1 reps'), findsNothing);
      expect(keypadFor('Set 2 weight, in kg'), findsOneWidget);

      // Dragged down by a key it closes, and the key types nothing.
      final key = find.descendant(
        of: find.byType(NumberKeypad),
        matching: labelled('5'),
      );
      final before = textIn(tester, weightField(1));
      await tester.timedDrag(
        key,
        const Offset(0, 250),
        const Duration(milliseconds: 500),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NumberKeypad), findsNothing);
      expect(textIn(tester, weightField(1)), before);
    });

    testWidgets('Log on a ruler that still moves logs what the button says', (
      tester,
    ) async {
      final cubit = await pumpPush(tester);
      await openExercise(tester, 'Bench Press', entry: NumberEntry.keypadRuler);
      await tester.tap(weightField(0));
      await tester.pumpAndSettle();
      await tester.tap(labelled('6'));
      await tester.tap(labelled('0'));
      await tester.pumpAndSettle();
      final next = textIn(tester, weightField(1));

      await tester.fling(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Ruler'),
        const Offset(-60, 0),
        500,
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final log = find.textContaining(RegExp('^Log ')).last;
      final label = tester.widget<Text>(log).data!;
      await tester.tap(log);
      await tester.pumpAndSettle();
      final weight = cubit.state.sets.single.weight;
      expect(weight, greaterThan(60));
      expect(
        label,
        'Log ${formatWeight(tester.element(weightField(0)), weight)} × 8',
      );
      expect(textIn(tester, weightField(1)), next);
    });

    testWidgets('the keypad sign key logs an assisted weight', (tester) async {
      final cubit = await pumpPush(tester);
      await openExercise(
        tester,
        'Bench Press',
        entry: NumberEntry.keypadSteppers,
      );
      await tester.tap(weightField(0));
      await tester.pumpAndSettle();
      await tester.tap(labelled('2'));
      await tester.tap(labelled('0'));
      await tester.tap(labelled('Negative weight'));
      await tester.pump();
      expect(textIn(tester, weightField(0)), '-20');
      await tester.tap(labelled('Close keypad'));
      await tester.pumpAndSettle();
      expect(find.byType(NumberKeypad), findsNothing);
      expect(find.byType(ConfirmSheet), findsNothing, reason: 'only closes');
      expect(cubit.state.sets, isEmpty);
      expect(textIn(tester, weightField(0)), '-20');
      await tester.tap(find.text('Log -20 kg × 8'));
      await tester.pumpAndSettle();
      expect(find.text('Log -20 kg × 8?'), findsOneWidget);
      await tester.tap(find.text('Log as assisted'));
      await tester.pumpAndSettle();
      expect(cubit.state.sets.single.weight, -20);
    });
  });
}
