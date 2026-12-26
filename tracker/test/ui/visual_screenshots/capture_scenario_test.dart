// One headless capture: a named scenario pumped on the sweep fixtures,
// written out as a still or as video frames. capture.ps1 drives this file:
//
//   pwsh capture.ps1 -Scenario settings             (still, 375x667 @2x)
//   pwsh capture.ps1 -Scenario feed-tour -Mode video
//
// Adding a capture is one entry in [scenarios] - no new file, no window, no
// sentinel handshake. A state that belongs in the permanent sweep also gets
// a visit() line in visual_screenshot_sweep.dart; this file is for one-off
// PR/release captures and agent-driven flows. One Isar-backed case per file
// (see visual_screenshot_sweep.dart), so this holds exactly one testWidgets.
//
// Fake-async like the sweep: drive with session.settle()/settleForData() and
// session.hold(), never pumpAndSettle (spinners animate forever here).
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/splits/widgets/split_day_editor_page.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

import '../../../testing/capture_harness.dart';
import '../../../testing/test_helpers.dart';

bool hasText(CaptureSession s, String text) => s.tester.any(find.text(text));

/// Unsaved edits in both days of the split, the last one undoable.
void editSplit(CaptureSession s, {bool oneChange = false}) {
  if (!oneChange) {
    s.drafts.edit(
      s.fixtures.split,
      (draft) => draft
          .updateDay(1, (day) => day.copyWith(title: 'Pull Day'))
          .addDay('Leg Day'),
    );
  }
  s.drafts.edit(
    s.fixtures.split,
    (draft) => draft.updateDay(
      0,
      (day) => day.updateExercise(
        0,
        (exercise) => exercise.withSet(0, const SetTarget(6, 8)),
      ),
    ),
    note: const SplitEditNote('Set changed', 'Bench Press', day: 0),
  );
}

Future<void> openSplitDay(CaptureSession s) => s.openPage(
  SplitDayEditorPage(splitId: s.fixtures.split.id, dayIndex: 0),
  dataReady: () => hasText(s, 'Bench Press'),
);

/// Scenario name -> drive the app. visit()/shot() labels become still file
/// names; in video mode a shot just marks the interesting frame.
final Map<String, CaptureScenario> scenarios = {
  // The feed as it first opens (workout in progress on the sweep fixtures).
  'feed': (s) => s.shot('Feed tab'),

  'settings': (s) => s.visit(
    'Settings page',
    const SettingsPage(),
    dataReady: () => hasText(s, 'Iron Temple'),
  ),

  // Interaction still: open an exercise, tap its weight field so the keypad
  // lifts the row above it. This is the state the old Tier 2 window capture
  // existed for; it needs no window.
  'exercise-keypad': (s) async {
    await s.openPage(
      ExercisePage(exerciseId: s.fixtures.benchId),
      dataReady: () => hasText(s, '82.5'),
    );
    await s.tap(
      find
          .byWidgetPredicate(
            (w) => w is TextField && (w.controller?.text.isEmpty ?? false),
          )
          .first,
    );
    // One settle opens the keypad and starts lifting the row, the second
    // lets that scroll finish. (In video mode tap() did not settle, so the
    // hold plays the lift instead.)
    if (s.isVideo) {
      await s.hold(const Duration(milliseconds: 900));
    } else {
      await s.settle();
    }
    await s.shot('Exercise page (keypad and steppers)');
    await s.closePage();
  },

  // Tapping Discard workout on a workout with a warm-up and a set logged:
  // before, the discard sheet; now, straight back to the start screen.
  'workout-discard': (s) async {
    await s.openPage(const WorkoutPage());
    await s.tap(find.byIcon(FLucideIcons.ellipsis).last);
    await s.tap(find.text('Discard workout'));
    await s.settle();
    await s.hold(const Duration(milliseconds: 800));
    await s.shot('Discard workout');
    await s.closePage();
  },

  // A logged set swiped away on the exercise page, then taken back.
  'exercise-set-deleted': (s) async {
    await s.openPage(
      ExercisePage(exerciseId: s.fixtures.benchId),
      dataReady: () => hasText(s, 'Add note'),
    );
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == '80',
    );
    await s.tester.drag(field.first, const Offset(-300, 0));
    await s.hold(const Duration(milliseconds: 600));
    await s.tap(find.text('Delete'));
    await s.hold(const Duration(milliseconds: 1200));
    await s.shot('Exercise page (set deleted)');
    if (s.isVideo && hasText(s, 'Undo')) await s.tap(find.text('Undo'));
    await s.hold(const Duration(milliseconds: 1200));
    await s.closePage();
  },

  'split-unsaved-bar': (s) async {
    editSplit(s);
    await openSplitDay(s);
    await s.shot('Split day editor (unsaved bar)');
    await s.closePage();
  },

  'split-unsaved-bar-large-text': (s) async {
    s.tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(s.tester.platformDispatcher.clearTextScaleFactorTestValue);
    editSplit(s);
    await openSplitDay(s);
    await s.shot('Split day editor (unsaved bar, large text)');
    await s.closePage();
  },

  'session-unsaved-bar-large-text': (s) async {
    s.tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(s.tester.platformDispatcher.clearTextScaleFactorTestValue);
    await s.openPage(
      SessionEditPage(session: s.fixtures.session),
      dataReady: () => hasText(s, 'Bench Press'),
    );
    await s.tap(find.textContaining('82.5 kg × 8').last);
    await s.tap(find.text('9').last);
    await s.shot('Session edit page (unsaved bar, large text)');
    await s.tap(find.text('Discard'));
    await s.tap(find.text('Discard change'));
    await s.closePage();
  },

  // Discard in the editor names the other days it covers.
  'split-editor-discard': (s) async {
    editSplit(s);
    await openSplitDay(s);
    await s.tap(find.text('Discard'));
    await s.shot('Split day editor (discard)');
    await s.tap(find.text('Keep editing'));
    await s.closePage();
  },

  'split-review': (s) async {
    editSplit(s, oneChange: true);
    s.switchTab(3);
    await s.settleForData(() => hasText(s, 'Review'));
    await s.tap(find.text('Review'));
    await s.shot('Review changes sheet');
  },

  'split-review-discard': (s) async {
    editSplit(s, oneChange: true);
    s.switchTab(3);
    await s.settleForData(() => hasText(s, 'Review'));
    await s.tap(find.text('Review'));
    await s.tap(find.textContaining('Discard change'));
    await s.shot('Discard a split change');
  },

  // What Delete day in the day's menu leads to.
  'split-delete-day': (s) async {
    s.switchTab(3);
    await s.settle();
    await openSplitDay(s);
    await s.tap(fButtonByTooltip('Day options'));
    await s.tap(find.text('Delete day'));
    await s.shot('After Delete day');
  },

  // The same for a day that was never saved, the only unsaved change.
  'split-delete-new-day': (s) async {
    s.drafts.edit(
      s.fixtures.split,
      (draft) => draft
          .addDay('Leg Day')
          .updateDay(
            2,
            (day) =>
                day.addExercise(s.fixtures.benchId, const [SetTarget(8, 12)]),
          ),
    );
    await s.openPage(
      SplitDayEditorPage(splitId: s.fixtures.split.id, dayIndex: 2),
      dataReady: () => hasText(s, 'Bench Press'),
    );
    await s.tap(fButtonByTooltip('Day options'));
    await s.tap(find.text('Delete day'));
    await s.shot('After Delete day on a new day');
    await s.tap(find.text('Keep day'));
    await s.closePage();
  },

  // A short tour for video: Feed -> History -> Workout -> Feed.
  'feed-tour': (s) async {
    await s.hold(const Duration(seconds: 1));
    s.switchTab(1);
    await s.settleForData(() => hasText(s, 'Upper Body'));
    await s.hold(const Duration(milliseconds: 1200));
    await s.shot('History tab');
    s.switchTab(2);
    await s.hold(const Duration(milliseconds: 600));
    await s.hold(const Duration(milliseconds: 1200));
    await s.shot('Workout tab (in progress)');
    s.switchTab(0);
    await s.hold(const Duration(milliseconds: 800));
  },

  // Video: finish the workout in progress and open its end dialog.
  'workout-finish': (s) async {
    await s.openPage(const WorkoutPage());
    await s.tap(find.text('Finish'));
    await s.settleForData(() => hasText(s, 'Keep going'));
    await s.hold(const Duration(milliseconds: 1500));
    await s.shot('End-workout dialog');
    await s.tap(find.text('Keep going'));
    await s.hold(const Duration(milliseconds: 800));
    await s.closePage();
  },
};

Future<void> main() async {
  setUpAll(initIsarCore);

  const scenarioName = String.fromEnvironment(
    'CAPTURE_SCENARIO',
    defaultValue: 'feed',
  );

  testWidgets('capture scenario: $scenarioName', (tester) async {
    final scenario = scenarios[scenarioName];
    if (scenario == null) {
      fail(
        'Unknown CAPTURE_SCENARIO "$scenarioName". '
        'Known: ${scenarios.keys.join(', ')}',
      );
    }
    await runCaptureScenario(tester, captureConfigFromDefines(), scenario);
  }, timeout: screenshotTimeout);
}
