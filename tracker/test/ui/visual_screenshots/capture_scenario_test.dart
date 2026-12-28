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
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/repositories/workout_session_repository.dart';
import 'package:tracker/data/repositories/workout_split_repository.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_page.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/graph_chart.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/ui/exercises/widgets/new_exercise_page.dart';
import 'package:tracker/ui/settings/widgets/data_settings_page.dart';
import 'package:tracker/ui/settings/widgets/new_block_sheet.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/split_day_editor_page.dart';
import 'package:tracker/ui/splits/widgets/splits_page.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

import '../../../testing/capture_harness.dart';
import '../../../testing/test_fixtures.dart';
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

/// Opens a day with an exercise over a superset of three.
Future<void> _openReorderDay(CaptureSession s) async {
  final split = s.fixtures.split;
  final ids = [
    for (final exercise in s.fixtures.exercises.take(4)) exercise.id,
  ];
  var dayIndex = 0;
  s.drafts.edit(split, (draft) {
    final added = draft.addDay('Reorder');
    dayIndex = added.days.length - 1;
    return added.updateDay(dayIndex, (day) {
      for (final id in ids) {
        day = day.addExercise(id, const [
          SetTarget(6),
          SetTarget(8),
          SetTarget(12),
        ]);
      }
      return day.supersetWithNext(1).supersetWithNext(2);
    });
  }, note: const SplitEditNote('Day added', 'Reorder'));
  await s.openPage(
    SplitDayEditorPage(splitId: split.id, dayIndex: dayIndex),
    dataReady: () => hasText(s, 'Superset'),
  );
  await s.tester.drag(find.text('Day name'), const Offset(0, -2000));
  await s.hold(const Duration(milliseconds: 600));
}

/// Holds at [from], moves slowly by [by], waits, and lets go. A dot shows the
/// finger.
Future<void> _slowDrag(CaptureSession s, Offset from, Offset by) async {
  // Tests draw a shadow as a solid outline.
  debugDisableShadows = false;
  final finger = ValueNotifier(from);
  final dot = OverlayEntry(
    builder: (_) => ValueListenableBuilder(
      valueListenable: finger,
      builder: (_, at, _) => Positioned(
        left: at.dx - 14,
        top: at.dy - 14,
        child: const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0x662563EB),
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: 28),
          ),
        ),
      ),
    ),
  );
  final gesture = await s.tester.startGesture(from);
  await s.hold(const Duration(milliseconds: 600));
  // Over the row in the hand, which is on the same overlay.
  Overlay.of(
    s.tester.element(find.byType(SplitDayEditorPage)),
    rootOverlay: true,
  ).insert(dot);
  const steps = 75;
  for (var i = 1; i <= steps; i++) {
    finger.value = from + by * (i / steps);
    await gesture.moveTo(finger.value);
    await s.hold(const Duration(milliseconds: 33));
  }
  await s.hold(const Duration(milliseconds: 1000));
  await gesture.up();
  dot.remove();
  await s.hold(const Duration(milliseconds: 1500));
  debugDisableShadows = true;
}

Exercise _machinePress(CaptureSession s) => s.fixtures.exercises.firstWhere(
  (exercise) => exercise.title == 'Machine Chest Press',
);

/// Opens the machine chest press in a workout at the home gym.
Future<void> _startMachineWorkout(CaptureSession s) async {
  final press = _machinePress(s);
  await s.tester.runAsync(s.cubit.discardWorkout);
  s.cubit
    ..startWorkout(gym: s.fixtures.allGyms.first)
    ..addExercise(exerciseId: press.id, name: press.title);
  await s.openPage(
    ExercisePage(exerciseId: press.id),
    dataReady: () => hasText(s, 'Change'),
  );
}

/// What a [_BrokenRepository] cannot read now.
bool _splitsBroken = true;
bool _sessionsBroken = false;

/// The sweep's database with reads that fail, for the load-error scenarios.
class _BrokenRepository extends TrackerRepository {
  _BrokenRepository(super.isar)
    : _splits = _BrokenSplits(isar),
      _sessions = _BrokenSessions(isar);

  final WorkoutSplitRepository _splits;
  final WorkoutSessionRepository _sessions;

  @override
  WorkoutSplitRepository get splits => _splits;

  @override
  WorkoutSessionRepository get sessions => _sessions;
}

class _BrokenSplits extends WorkoutSplitRepository {
  _BrokenSplits(super.isar);

  @override
  Stream<List<WorkoutSplit>> watchAll() =>
      _splitsBroken ? Stream.error(StateError('unreadable')) : super.watchAll();
}

class _BrokenSessions extends WorkoutSessionRepository {
  _BrokenSessions(super.isar);

  @override
  WorkoutSessionRepository since(DateTime? start) => this;

  @override
  Future<List<WorkoutSession>> getAll() async =>
      _sessionsBroken ? throw StateError('unreadable') : await super.getAll();
}

/// Holds the row with [text], drags it down over the next ones and up again,
/// and lands it, with the shadows tests leave out.
Future<void> _dragRow(CaptureSession s, String text, {double by = 70}) async {
  final row = find.text(text).hitTestable().last;
  await s.hold(const Duration(milliseconds: 400));
  debugDisableShadows = false;
  try {
    final finger = await s.tester.startGesture(s.tester.getCenter(row));
    await s.tester.pump(const Duration(milliseconds: 400));
    for (final step in [by / 20, -by / 40]) {
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(Offset(0, step));
        s.isVideo
            ? await s.hold(const Duration(milliseconds: 33))
            : await s.tester.pump(const Duration(milliseconds: 33));
      }
      await s.hold(const Duration(milliseconds: 500));
      if (step > 0) await s.shot('Dragged $text');
    }
    await finger.up();
    await s.hold(const Duration(milliseconds: 700));
  } finally {
    debugDisableShadows = true;
  }
}

Future<void> _dragInDayEditor(
  CaptureSession s,
  String text, {
  bool superset = false,
}) async {
  if (superset) {
    s.drafts.edit(
      s.fixtures.split,
      (draft) => draft.updateDay(0, (day) => day.supersetWithNext(0)),
      note: const SplitEditNote('Superset made', 'Bench Press'),
    );
  }
  await s.openPage(
    SplitDayEditorPage(splitId: s.fixtures.split.id, dayIndex: 0),
    dataReady: () => hasText(s, 'Bench Press'),
  );
  await _dragRow(s, text);
  await s.closePage();
}

Exercise _assistedPullUp(CaptureSession s) => s.fixtures.exercises.firstWhere(
  (exercise) => exercise.title == 'Assisted Pull Up',
);

/// Logs weeks of assisted pull-ups, needing less help over time.
Future<void> _logAssisted(CaptureSession s) async {
  final id = _assistedPullUp(s).id;
  final repo = RepositoryScope.of(s.navigator.context);
  final gymId = s.fixtures.allGyms.first.id;
  const done = [(-35.0, 8.0), (-32.5, 8.0), (-30.0, 9.0), (-27.5, 8.0)];
  await s.tester.runAsync(
    () => repo.sessions.putAll([
      for (final (i, (weight, reps)) in done.indexed)
        WorkoutSession(
          title: 'Pull',
          startTime: DateTime.now().subtract(Duration(days: 29 - i * 7)),
          endTime: DateTime.now().subtract(Duration(days: 29 - i * 7)),
          gymId: gymId,
          sets: [
            for (var order = 0; order < 3; order++)
              WorkoutSet(
                exerciseId: id,
                weight: weight,
                reps: reps - order,
                order: order,
              ),
          ],
        ),
    ]),
  );
  await s.settle();
}

/// Opens the sheet that starts a block, at 80% of the last weights.
Future<void> _newBlockAt80(CaptureSession s) async {
  await s.tester.runAsync(s.cubit.discardWorkout);
  unawaited(showNewBlockSheet(s.navigator.context));
  await s.settle();
  await s.tap(find.text('Start fresh'));
  await s.settle();
  await s.tap(find.text('80%').last);
  await s.settle();
  await s.shot('New block sheet');
  s.navigator.pop();
  await s.settle();
}

/// Hands over a file instead of opening the system's picker.
class _OneFile extends FilePickerPlatform {
  _OneFile(this.bytes);

  final Uint8List bytes;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _PickedFile(bytes);
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.bytes);

  final Uint8List bytes;

  @override
  XFile get xFile => XFile.fromData(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Taps [text] and leaves time to read what comes.
Future<void> _choose(CaptureSession s, String text) async {
  await s.tap(find.text(text).last);
  await s.hold(const Duration(milliseconds: 1600));
}

/// Scenario name -> drive the app. visit()/shot() labels become still file
/// names; in video mode a shot just marks the interesting frame.
final Map<String, CaptureScenario> scenarios = {
  // A backup that went on on another phone, added to what is here.
  'import-backup': (s) async {
    final repo = RepositoryScope.of(s.navigator.context);
    await s.tester.runAsync(() async {
      await s.cubit.discardWorkout();
      FilePickerPlatform.instance = _OneFile(
        backupArchive(await importBackupFixture(repo)),
      );
    });
    await s.openPage(const DataSettingsPage());
    await _choose(s, 'Restore from backup');
    await _choose(s, 'Add to what is here');
    await s.settleForData(() => hasText(s, 'What do you want to import?'));
    await _choose(s, 'Next');
    await _choose(s, 'Yes, merge them');
    await _choose(s, 'Merge');
    await s.shot('Import backup page (merging a split)');
    await _choose(s, 'Next');
    await _choose(s, 'Keep mine');
    await _choose(s, "Use backup's");
    await _choose(s, 'Import');
    await s.settleForData(() => !hasText(s, 'Import backup'));
    await s.hold(const Duration(seconds: 2));
  },

  // A friend's version of a split that is here.
  'import-split': (s) async {
    await s.openPage(
      const ImportSplitPage(bundle: sharedChangesFixture),
      dataReady: () => hasText(s, 'Is this the same exercise?'),
    );
    await _choose(s, 'Yes, merge them');
    await s.shot('Import split page (already here)');
    await _choose(s, 'Merge');
    await _choose(s, 'Next');
    await _choose(s, 'Import split');
    await s.settleForData(() => !hasText(s, 'Ready to import'));
    await s.hold(const Duration(seconds: 2));
  },

  // The feed as it first opens (workout in progress on the sweep fixtures).
  'feed': (s) => s.shot('Feed tab'),

  // Nothing could be read. In video, two retries that fail and one that works.
  'load-error': (s) async {
    await s.hold(const Duration(milliseconds: 600));
    s.switchTab(3);
    await s.hold(const Duration(milliseconds: 1500));
    await s.shot('Splits tab (failed)');
    if (!s.isVideo) return;
    for (var i = 0; i < 2; i++) {
      await s.tap(find.text('Retry'));
      await s.hold(const Duration(seconds: 2));
    }
    _splitsBroken = false;
    await s.tap(find.text('Retry'));
    await s.hold(const Duration(milliseconds: 1500));
  },

  // What was read before stays under the error.
  'load-error-stale': (s) async {
    s.switchTab(4);
    await s.hold(const Duration(milliseconds: 1200));
    _sessionsBroken = true;
    await s.tester.runAsync(
      () =>
          RepositoryScope.of(s.navigator.context).exercises
              .put(s.fixtures.bench),
    );
    await s.settleForData(() => hasText(s, 'Retry'));
    await s.hold(const Duration(milliseconds: 1200));
    await s.shot('Exercises tab (refresh failed)');
    if (!s.isVideo) return;
    await s.tap(find.text('Retry'));
    await s.hold(const Duration(seconds: 2));
  },

  // An exercise only ever done with help from the machine.
  'assisted-exercise': (s) async {
    await _logAssisted(s);
    await s.openPage(
      ExerciseDetailPage(exercise: _assistedPullUp(s)),
      dataReady: () => hasText(s, '4'),
    );
    await s.tester.drag(find.text('Movement'), const Offset(0, -200));
    await s.settle();
    await s.shot('Exercise details (assisted)');
    await s.closePage();
  },

  'assisted-graph': (s) async {
    await _logAssisted(s);
    s.settings.addGraph(GraphConfig(exerciseId: _assistedPullUp(s).id));
    final repo = RepositoryScope.of(s.navigator.context);
    final data = (await s.tester.runAsync(() => AnalyticsData.load(repo)))!;
    await s.visit(
      'Graph page (assisted)',
      GraphPage(index: s.settings.state.graphs.length - 1, data: data),
    );
  },

  'assisted-graph-editor': (s) async {
    await _logAssisted(s);
    s.settings.addGraph(GraphConfig(exerciseId: _assistedPullUp(s).id));
    final repo = RepositoryScope.of(s.navigator.context);
    final data = (await s.tester.runAsync(() => AnalyticsData.load(repo)))!;
    await s.openPage(
      GraphPage(index: s.settings.state.graphs.length - 1, data: data),
    );
    await s.tap(find.byIcon(FLucideIcons.ellipsis).last);
    await s.settle();
    await s.tap(find.text('Edit graph'));
    await s.settle();
    await s.shot('Graph editor sheet (assisted)');
    s.navigator.pop();
    await s.settle();
    await s.closePage();
  },

  // Without and with assisted sets logged.
  'new-block': _newBlockAt80,
  'new-block-assisted': (s) async {
    await _logAssisted(s);
    await _newBlockAt80(s);
  },

  'settings': (s) => s.visit(
    'Settings page',
    const SettingsPage(),
    dataReady: () => hasText(s, 'Iron Temple'),
  ),

  // The end of the page, where the theme, the time and the date are set.
  'settings-date': (s) async {
    await s.openPage(
      const SettingsPage(),
      dataReady: () => hasText(s, 'Iron Temple'),
    );
    await s.tester.drag(find.text('During a workout'), const Offset(0, -2000));
    await s.hold(const Duration(milliseconds: 900));
    await s.shot('Settings page (date)');
  },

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

  // The sets still to do under the open one. In video, a tap opens the last
  // of them, another goes back to the first, and that one is logged.
  'exercise-waiting-sets': (s) async {
    await s.openPage(
      ExercisePage(exerciseId: s.fixtures.inclineId),
      dataReady: () => hasText(s, 'Add note'),
    );
    await s.hold(const Duration(milliseconds: 600));
    await s.shot('Exercise page (waiting sets)');
    if (s.isVideo) {
      // Its badge would make it a warm-up.
      await s.tap(find.text('×').last);
      await s.hold(const Duration(milliseconds: 1000));
      await s.tap(find.text('×').first);
      await s.hold(const Duration(milliseconds: 1000));
      await s.tap(find.textContaining('Log 60'));
      await s.hold(const Duration(milliseconds: 1500));
    }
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

  // A day renamed and given two sets, then undone as far as Undo goes.
  'split-day-undo': (s) async {
    await s.openPage(
      SplitDayEditorPage(splitId: s.fixtures.split.id, dayIndex: 0),
      dataReady: () => hasText(s, 'Bench Press'),
    );
    await s.hold(const Duration(milliseconds: 800));
    await s.tester.enterText(find.byType(EditableText).first, 'Chest Day');
    await s.hold(const Duration(milliseconds: 1000));
    for (var i = 0; i < 2; i++) {
      await s.tap(find.bySemanticsLabel('Add set').first);
      await s.hold(const Duration(milliseconds: 1000));
    }
    final undo = find.byIcon(FLucideIcons.undo2);
    await s.tap(undo.last);
    await s.hold(const Duration(milliseconds: 1200));
    await s.shot('Split day editor (undone once)');
    for (var i = 0; i < 2 && s.tester.any(undo); i++) {
      await s.tap(undo.last);
      await s.hold(const Duration(milliseconds: 1200));
    }
    await s.hold(const Duration(milliseconds: 800));
    await s.closePage();
  },

  // An exercise dragged most of the way over a superset more than twice its
  // height.
  'reorder-past-tall': (s) async {
    await _openReorderDay(s);
    // The superset is about 300 tall: this covers two thirds of it.
    await _slowDrag(
      s,
      s.tester.getCenter(find.byType(DragGrip).first),
      const Offset(0, 200),
    );
    await s.shot('Split day editor (moved past a superset)');
    await s.closePage();
  },

  // A set held by its right edge, most of it dragged over the one before it.
  'reorder-set-by-edge': (s) async {
    await _openReorderDay(s);
    final set = find.bySemanticsLabel(RegExp('^Set 2, ')).first;
    final tile = s.tester.getRect(set);
    await _slowDrag(
      s,
      tile.centerRight - const Offset(4, 0),
      Offset(-tile.width * 0.7, 0),
    );
    await s.shot('Split day editor (set moved by its edge)');
    await s.closePage();
  },

  // A new exercise: its name fills in the rows, and a row opens in place.
  'new-exercise': (s) => _nameExercise(s, 'Paused Dumbbell Row'),
  'new-exercise-movement': (s) =>
      _nameExercise(s, 'Paused Dumbbell Row', open: 'Movement'),
  'new-exercise-muscles': (s) =>
      _nameExercise(s, 'Paused Dumbbell Row', open: 'Primary muscles'),
  'edit-exercise': (s) =>
      s.visit('Edit exercise', NewExercisePage(exercise: s.fixtures.bench)),
  // Video: typed, checked, then a muscle added on the body.
  'new-exercise-flow': (s) async {
    await s.openPage(const NewExercisePage());
    await s.hold(const Duration(milliseconds: 900));
    const name = 'Incline Cable Row';
    for (var i = 1; i <= name.length; i++) {
      await s.tester.enterText(
        find.byType(EditableText).first,
        name.substring(0, i),
      );
      await s.hold(const Duration(milliseconds: 80));
    }
    await s.hold(const Duration(milliseconds: 1200));
    await s.tap(find.text('Movement'));
    await s.hold(const Duration(milliseconds: 1500));
    await s.tap(find.text('Primary muscles'));
    await s.hold(const Duration(milliseconds: 1200));
    await s.tap(find.bySemanticsLabel('Traps'));
    await s.hold(const Duration(milliseconds: 1500));
    await s.shot('New exercise page (muscles)');
    await s.closePage();
  },

  // Typing a name that is taken into a new exercise.
  'new-exercise-taken': (s) async {
    await s.openPage(const NewExercisePage());
    await s.tester.enterText(
      find.byType(EditableText).first,
      'Machine Chest Press',
    );
    await s.settle();
    await s.shot('New exercise page (name taken)');
    await s.closePage();
  },

  // Back from a saved exercise with another muscle ticked.
  'edit-exercise-muscles-back': (s) async {
    await s.openPage(NewExercisePage(exercise: s.fixtures.bench));
    await s.tap(find.text('Primary muscles'));
    // A page still scrolling takes no taps.
    await s.settle();
    await s.tap(find.bySemanticsLabel('Upper chest'));
    await s.tap(find.byIcon(FLucideIcons.chevronLeft));
    await s.shot('Edit exercise (muscles, back)');
  },

  'exercises': (s) async {
    s.switchTab(4);
    await s.settle();
    await s.settleForData(() => hasText(s, 'Upper chest'));
    await s.shot('Exercises tab');
  },
  'exercise-detail': (s) => s.visit(
    'Exercise detail page',
    ExerciseDetailPage(exercise: s.fixtures.bench),
    dataReady: () => s.tester.any(find.byType(GraphChart)),
  ),

  // Scrolled to the end, where the machines are.
  'exercise-machines': (s) async {
    await s.openPage(ExerciseDetailPage(exercise: _machinePress(s)));
    await s.settleForData(() => s.tester.any(find.byType(GraphChart)));
    final machines = find.text('Convert a weight');
    await s.tester.ensureVisible(
      s.tester.any(machines) ? machines : find.text('Across gyms'),
    );
    await s.settle();
    await s.shot('Exercise detail page (machines)');
    await s.closePage();
  },

  'machine-workout': (s) async {
    await _startMachineWorkout(s);
    await s.shot('Exercise page (machine)');
    await s.closePage();
  },

  // Video: another machine picked, and the weights follow.
  'machine-pick': (s) async {
    await _startMachineWorkout(s);
    await s.hold(const Duration(milliseconds: 1000));
    await s.tap(find.text('Change'));
    await s.hold(const Duration(milliseconds: 1600));
    await s.shot('Machine picker sheet');
    await s.tap(find.text('Hammer Strength').last);
    await s.hold(const Duration(milliseconds: 1800));
    await s.closePage();
  },

  'movement-weights': (s) async {
    await s.openPage(
      ExerciseDetailPage(exercise: _machinePress(s)),
      dataReady: () => s.tester.any(find.byType(GraphChart)),
    );
    await s.tester.ensureVisible(find.text('Convert a weight'));
    await s.settle();
    await s.tap(find.text('Convert a weight'));
    await s.settle();
    await s.settle();
    await s.shot('Movement weights page');
    await s.closePage();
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
    await s.shot('End-workout sheet');
    await s.tap(find.text('Keep going'));
    await s.hold(const Duration(milliseconds: 800));
    await s.closePage();
  },

  // Rows in the hand, over the ones they pass.
  'drag-day-exercise': (s) => _dragInDayEditor(s, 'Bench Press'),
  'drag-day-superset': (s) =>
      _dragInDayEditor(s, 'Bench Press', superset: true),
  'drag-workout-current': (s) async {
    s.switchTab(2);
    await s.settle();
    await _dragRow(s, 'Bench Press');
  },
  'drag-workout-row': (s) async {
    s.switchTab(2);
    await s.settle();
    await _dragRow(s, 'Incline Bench Press', by: -70);
  },
  'splits': (s) async {
    s.switchTab(3);
    await s.settle();
    await s.settleForData(() => hasText(s, 'Add day'));
    await s.shot('Splits tab');
  },
  'drag-split-day': (s) async {
    s.switchTab(3);
    final day = find.descendant(
      of: find.byType(SplitsPage),
      matching: find.text('Push Day'),
    );
    await s.settleForData(() => s.tester.any(day));
    await s.tester.ensureVisible(day.last);
    await s.settle();
    await _dragRow(s, 'Push Day', by: 40);
  },

  'picker-search': (s) => _searchPicker(s, 'lats'),
  'picker-no-match': (s) => _searchPicker(s, 'zercher'),

  // The picker with exercises the workout already has.
  'picker-taken-workout': (s) async {
    await s.openPage(const WorkoutPage());
    await s.tester.ensureVisible(find.text('Add exercise'));
    await s.settle();
    await s.tap(find.text('Add exercise'));
    await _typeSearch(s, 'bench press');
    await s.shot('Exercise picker (in the workout)');
  },

  // Back from a form with unsaved edits.
  'new-exercise-back': (s) async {
    await s.openPage(const NewExercisePage());
    await s.tester.enterText(find.byType(EditableText).first, 'Zercher Squat');
    await s.settle();
    await s.tap(find.byIcon(FLucideIcons.chevronLeft));
    await s.shot('New exercise (back)');
  },
  'edit-exercise-back': (s) async {
    await s.openPage(NewExercisePage(exercise: s.fixtures.bench));
    await s.tester.enterText(find.byType(EditableText).first, 'Barbell Bench');
    await s.settle();
    await s.tap(find.text('Equipment'));
    await s.tap(find.text('Cable'));
    await s.tap(find.byIcon(FLucideIcons.chevronLeft));
    await s.shot('Edit exercise (back)');
  },

  // The default target changed in its sheet, which is then tapped away.
  'default-target-dismissed': (s) async {
    await s.openPage(
      const SettingsPage(),
      dataReady: () => hasText(s, 'Iron Temple'),
    );
    await s.tester.ensureVisible(find.text('New exercises start at'));
    await s.settle();
    await s.tap(find.text('New exercises start at'));
    await s.tap(find.text('Fixed reps'));
    await s.tester.tapAt(const Offset(20, 20));
    await s.settle();
    await s.shot('Settings page (target sheet dismissed)');
  },
};

Future<void> _nameExercise(
  CaptureSession s,
  String name, {
  String? open,
}) async {
  await s.openPage(const NewExercisePage());
  await s.tester.enterText(find.byType(EditableText).first, name);
  await s.settle();
  if (open != null) await s.tap(find.text(open));
  await s.shot('New exercise page (${open ?? 'named'})');
  await s.closePage();
}

Future<void> _typeSearch(CaptureSession s, String text) async {
  await s.tester.enterText(find.byType(EditableText).first, text);
  await s.settle();
}

Future<void> _searchPicker(CaptureSession s, String text) async {
  await s.openPage(const ExercisePickerPage());
  await _typeSearch(s, text);
  await s.shot('Exercise picker ($text)');
}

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
    await runCaptureScenario(
      tester,
      captureConfigFromDefines(),
      scenario,
      openRepository: scenarioName.startsWith('load-error')
          ? _BrokenRepository.new
          : TrackerRepository.new,
    );
  }, timeout: screenshotTimeout);
}
