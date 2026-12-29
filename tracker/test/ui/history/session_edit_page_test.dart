// Tests that touch real Isar IO live in their own files
// (session_edit_persist_test.dart, session_delete_persist_test.dart,
// session_edit_gym_*_test.dart): libisar's
// native worker pool is sized to the CPU count, so one process per Isar-heavy
// case keeps CI's 4-vCPU runners from wedging. See docs/internals/14_isar-tests.md.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/session_edit_helpers.dart';
import '../../../testing/test_helpers.dart';

void main() {
  setUp(() {
    // The app shell pumps HydratedCubits, which read storage at construction;
    // the real storage deadlocks the widget-test fake-async zone.
    HydratedBloc.storage = InMemoryStorage();
  });

  /// Pushes the editor onto a pumped app shell. The returned future completes
  /// with whatever the editor pops, so callers must not await it before
  /// saving or leaving.
  Future<SessionEditResult?> pushEditor(
    WidgetTester tester,
    WorkoutSession session,
  ) {
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    return navigator.push<SessionEditResult>(
      MaterialPageRoute<SessionEditResult>(
        builder: (_) => SessionEditPage(session: session),
      ),
    );
  }

  Future<void> openWorkingSet(WidgetTester tester) async {
    await tester.tap(find.textContaining('80 kg × 5'));
    await tester.pumpAndSettle();
  }

  /// The phone keyboard keeps the -/+ beside the open set's values.
  void useRowSteppers(WidgetTester tester) =>
      SettingsCubit.maybeOf(tester.element(find.byType(SessionEditPage)))!
          .setNumberEntry(NumberEntry.phoneKeyboard);

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.focusNode?.debugLabel == label,
  );

  Future<void> tapInDialog(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmSheet),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('SessionEditPage', () {
    testWidgets('Discard drops every change', (tester) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      useRowSteppers(tester);
      await openWorkingSet(tester);
      await tester.tap(find.bySemanticsLabel('Increase weight'));
      await tester.tap(find.bySemanticsLabel('Set 1, tap for a warm-up'));
      await tester.pumpAndSettle();
      // Weight and type of one set: one change.
      expect(find.text('1 unsaved change'), findsOneWidget);

      // Never on one tap: the sheet says what the set goes back to.
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('82.5 kg × 5, warm-up'), findsOneWidget);
      expect(find.text('80 kg × 5, working set'), findsOneWidget);
      await tapInDialog(tester, 'Keep editing');
      expect(find.text('1 unsaved change'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      // Answered under another page, and twice, as a screen reader can: only
      // the sheet closes.
      final discard = tester.widget<FButton>(
        find.widgetWithText(FButton, 'Discard change'),
      );
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      final over = MaterialPageRoute<void>(builder: (_) => const Text('Over'));
      unawaited(navigator.push(over));
      await tester.pumpAndSettle();
      discard.onPress!();
      discard.onPress!();
      await tester.pumpAndSettle();
      expect(over.isCurrent, isTrue);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(find.textContaining('unsaved change'), findsNothing);
      expect(find.textContaining('80 kg × 5'), findsOneWidget);
      expect(find.text('Edited'), findsNothing);
    });

    testWidgets('Undo takes a set back whole, its open fields included', (
      tester,
    ) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      useRowSteppers(tester);
      await openWorkingSet(tester);
      await tester.tap(find.bySemanticsLabel('Increase weight'));
      await tester.tap(find.bySemanticsLabel('Increase weight'));
      await tester.tap(find.bySemanticsLabel('Increase reps'));
      await tester.pumpAndSettle();
      expect(find.text('1 unsaved change'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('unsaved change'), findsNothing);

      // Leaving the row writes its fields: they must hold the old values.
      await tester.tap(find.text('Add set').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('80 kg × 5'), findsOneWidget);
      expect(find.text('1 unsaved change'), findsOneWidget);
    });

    testWidgets('Save hands back the workout with what it does not edit', (
      tester,
    ) async {
      await pumpApp(tester);
      final saved = pushEditor(
        tester,
        pastSession(gymId: 4, splitId: 7, splitDayId: 2, rpe: 8),
      );
      await tester.pumpAndSettle();

      await renameWorkout(tester, '  Pull  ');
      expect(find.text('Pull'), findsOneWidget);
      expect(find.text('1 unsaved change'), findsOneWidget);
      await tapSaveBar(tester);

      final result = await saved;
      expect(result, isA<SessionSaved>());
      final session = (result! as SessionSaved).session;
      expect(session.title, 'Pull');
      expect(session.gymId, 4);
      expect(session.splitId, 7);
      expect(session.splitDayId, 2);
      expect(session.sets.first.rpe, 8);
      expect(session.sets.first.weight, 80);
      expect(session.sets.last.isWarmup, isTrue);
    });

    testWidgets('a set rated in place is saved with its rating', (
      tester,
    ) async {
      await pumpApp(tester);
      final saved = pushEditor(tester, pastSession());
      await tester.pumpAndSettle();
      await openWorkingSet(tester);
      await tester.tap(find.bySemanticsLabel('Rate set 1 RPE 9'));
      await tester.pumpAndSettle();
      expect(find.text('1 unsaved change'), findsOneWidget);
      await tapSaveBar(tester);

      final session = ((await saved)! as SessionSaved).session;
      expect(session.sets.first.rpe, 9);
    });

    testWidgets('swipes delete a set; Add set adds one after its exercise', (
      tester,
    ) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));

      Future<void> swipe(Finder target) async {
        // An open row lets the swipe through its content: the text itself
        // does not take the pointer.
        await tester.timedDrag(
          target,
          const Offset(-260, 0),
          const Duration(milliseconds: 250),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }

      await swipe(find.textContaining('60 kg × 8'));
      expect(
        find.textContaining('60 kg × 8'),
        findsOneWidget,
        reason: 'one swipe never deletes',
      );
      await swipe(find.textContaining('60 kg × 8'));
      expect(find.textContaining('60 kg × 8'), findsNothing);
      expect(find.text('1 unsaved change'), findsOneWidget);
      expect(find.text('1 set'), findsOneWidget);

      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
      // The new set copies the exercise's last one and opens for editing.
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Set 2'), findsOneWidget);
      expect(find.text('2 sets'), findsOneWidget);
      expect(find.text('2 unsaved changes'), findsOneWidget);
    });

    testWidgets('a set swiped out is gone from what Save keeps at once', (
      tester,
    ) async {
      await pumpApp(tester);
      final saved = pushEditor(tester, pastSession());
      await tester.pumpAndSettle();
      // Another change, so that Save is there before the set is gone.
      await renameWorkout(tester, 'Pull');
      final warmup = find.textContaining('60 kg × 8');
      Future<void> swipe() => tester.timedDrag(
        warmup,
        const Offset(-260, 0),
        const Duration(milliseconds: 250),
        warnIfMissed: false,
      );
      await swipe();
      await tester.pumpAndSettle();
      await swipe();
      await tester.pump();
      expect(warmup, findsOneWidget, reason: 'still sliding out');
      await tapSaveBar(tester);

      final session = ((await saved)! as SessionSaved).session;
      expect(session.sets.map((s) => s.weight), [80]);
    });

    testWidgets('leaving with unsaved changes asks first', (tester) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      useRowSteppers(tester);
      await openWorkingSet(tester);
      await tester.tap(find.bySemanticsLabel('Increase reps'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(FLucideIcons.chevronLeft));
      await tester.pumpAndSettle();
      expect(find.text('Discard 1 change?'), findsOneWidget);
      await tapInDialog(tester, 'Discard change');
      expect(find.text('Edit workout'), findsNothing);
    });
  });

  group('SessionEditPage typed values', () {
    Future<void> typeWeight(WidgetTester tester, String text) async {
      await openWorkingSet(tester);
      await tester.tap(field('edit set weight'));
      await tester.pumpAndSettle();
      // The keypad is the default number entry.
      expect(find.byType(NumberKeypad), findsOneWidget);
      await tester.enterText(field('edit set weight'), text);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }

    String weightText(WidgetTester tester) =>
        tester.widget<TextField>(field('edit set weight')).controller!.text;

    testWidgets('a heavy weight asks; turned down, the value goes back', (
      tester,
    ) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      await typeWeight(tester, '600');

      expect(find.text('Use 600 kg × 5?'), findsOneWidget);
      await tapInDialog(tester, 'Change weight');
      expect(weightText(tester), '80');
      expect(find.textContaining('unsaved change'), findsNothing);
    });

    testWidgets('a weight step asks with the reps still being typed', (
      tester,
    ) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      useRowSteppers(tester);
      await openWorkingSet(tester);
      await tester.enterText(field('edit set weight'), '500');
      await tester.enterText(field('edit set reps'), '3');
      await tester.tap(find.bySemanticsLabel('Increase weight'));
      await tester.pumpAndSettle();

      expect(find.text('Use 502.5 kg × 3?'), findsOneWidget);
      await tapInDialog(tester, 'Change weight');

      // A typed weight asks on its own, alone, and turned down takes the
      // step with it.
      await tester.enterText(field('edit set reps'), '200');
      await tester.enterText(field('edit set weight'), '600');
      await tester.tap(find.bySemanticsLabel('Increase reps'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsOneWidget);
      expect(find.text('Use 600 kg × 200?'), findsOneWidget);
      await tapInDialog(tester, 'Change weight');
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(weightText(tester), '500');
      expect(
        tester.widget<TextField>(field('edit set reps')).controller!.text,
        '200',
      );
    });

    testWidgets('an out-of-range weight shows its error and is not kept', (
      tester,
    ) async {
      await pumpAppPage(tester, SessionEditPage(session: pastSession()));
      await typeWeight(tester, '10001');

      expect(find.text('Must be between -1000 and 10000 kg'), findsOneWidget);
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(find.textContaining('unsaved change'), findsNothing);
    });
  });
}
