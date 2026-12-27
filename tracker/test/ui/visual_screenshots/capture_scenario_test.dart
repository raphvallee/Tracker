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
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

import '../../../testing/capture_harness.dart';
import '../../../testing/test_helpers.dart';

bool hasText(CaptureSession s, String text) => s.tester.any(find.text(text));

/// Saves the sweep workout, moves it three days back with a length of 48
/// minutes, and restores it.
Future<void> restoreOldWorkout(CaptureSession s) async {
  final repo = RepositoryScope.of(s.navigator.context);
  await s.tester.runAsync(() async {
    await s.cubit.endWorkout();
    final session = (await repo.sessions.getById(
      s.cubit.state.savedSessionId!,
    ))!;
    final start = DateTime.now().subtract(const Duration(days: 3));
    await repo.sessions.put(
      session
        ..startTime = start
        ..endTime = start.add(const Duration(minutes: 48)),
    );
    await s.cubit.restoreSavedWorkout();
  });
  s.switchTab(2);
  await s.settle();
}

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

  // An old workout restored: the clocks show the length it will keep.
  'workout-restored': (s) async {
    await restoreOldWorkout(s);
    await s.shot('Restored workout');
  },

  'workout-restored-finish': (s) async {
    await restoreOldWorkout(s);
    await s.tap(find.text('Finish'));
    await s.settleForData(() => hasText(s, 'Keep going'));
    await s.shot('Restored workout finish sheet');
  },

  'workout-restored-exercise': (s) async {
    await restoreOldWorkout(s);
    await s.openPage(
      ExercisePage(exerciseId: s.fixtures.benchId),
      dataReady: () => hasText(s, 'Add note'),
    );
    await s.shot('Restored workout exercise page');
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
