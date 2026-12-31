// Shared body: one visual_screenshots_<size>_test.dart per window size runs
// it, so each Isar-backed case gets its own process (docs/internals/14_isar-tests.md).
// ignore_for_file: avoid_print

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset_layout.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/workout_dates.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_editor.dart';
import 'package:tracker/ui/analytics/widgets/graph_page.dart';
import 'package:tracker/ui/analytics/widgets/progression_page.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/full_device_page.dart';
import 'package:tracker/ui/core/ui/day_sheet.dart';
import 'package:tracker/ui/core/ui/effort_sheet.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/graph_chart.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/rest_sheet.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/exercises/widgets/movement_weights_page.dart';
import 'package:tracker/ui/exercises/widgets/new_exercise_page.dart';
import 'package:tracker/ui/exercises/widgets/variant_sheet.dart';
import 'package:tracker/ui/welcome/widgets/welcome_page.dart';
import 'package:tracker/ui/workout/widgets/machine_picker.dart';
import 'package:tracker/ui/feed/widgets/feed_page.dart';
import 'package:tracker/ui/history/widgets/calendar/history_calendar.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/import/widgets/import_backup_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/gyms_page.dart';
import 'package:tracker/ui/settings/widgets/new_block_sheet.dart';
import 'package:tracker/ui/settings/widgets/training_block_page.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/settings/widgets/rest_settings_page.dart';
import 'package:tracker/ui/settings/widgets/logging_settings_page.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/splits/widgets/new_split_sheet.dart';
import 'package:tracker/ui/splits/widgets/review_changes_sheet.dart';
import 'package:tracker/ui/splits/widgets/set_target_sheet.dart';
import 'package:tracker/ui/splits/widgets/split_day_editor_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/choose_exercise_page.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/gym_picker.dart';
import 'package:tracker/ui/workout/widgets/machine_setup.dart';
import 'package:tracker/ui/workout/widgets/start_view.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

import 'package:tracker/ui/settings/widgets/data_settings_page.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/share_split_sheet.dart';

import '../../../testing/fakes/in_memory_storage.dart';
import '../../../testing/screenshot_helpers.dart';
import '../../../testing/test_fixtures.dart';
import '../../../testing/test_fonts.dart';
import '../../../testing/test_helpers.dart';

/// Runs the whole capture sweep at one window size. Called by one
/// `visual_screenshots_<size>_test.dart` per size - never register several
/// sizes in one file.
///
/// Takes a picture of every page, or shows it to [checks] instead.
///
/// With [textScale] the sweep is the large-text guard: the phone's text size
/// and Bold Text are set whatever the environment says, and the captures go
/// to a folder of their own, as their names are those of the everyday sweep
/// at the same size and both run in CI.
Future<void> captureScreensAt(
  WidgetTester tester,
  String label,
  double width,
  double height, {
  TargetPlatform? platform,
  ScreenshotRecorder? checks,
  double? textScale,
}) async {
  await tester.runAsync(loadTestFonts);
  setCaptureView(
    tester,
    Size(width, height),
    platform: platform,
    textScale: textScale,
    bold: textScale != null,
  );

  final recorder = checks ?? ScreenshotRecorder(tester);
  recorder.beginRun(
    sizeLabel: label,
    width: width.toInt(),
    height: height.toInt(),
    outputDir: textScale == null ? null : largeTextScreenshotDir(),
  );

  // Isar calls are real async IO: they must run inside `runAsync` or
  // they never complete in the testWidgets fake-async zone.
  late TrackerRepository repo;
  late Isar isar;
  late SweepFixtures fixtures;
  await tester.runAsync(() async {
    isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSplitSchema,
      WorkoutSessionSchema,
    ], name: 'isar_visual_$label');
    repo = TrackerRepository(isar);
    await seedExercisesIfNeeded(repo);
    fixtures = await seedSweepFixtures(repo);
  });
  // No isar.close() teardown: Isar's native close never completes inside
  // the fake-async zone, stalling the suite. The temp DB dies with the
  // test process.

  HydratedBloc.storage = InMemoryStorage();
  final cubit = WorkoutCubit(repository: repo);
  addTearDown(cubit.close);
  startSweepWorkout(cubit, fixtures);
  final drafts = SplitDraftsCubit(repository: repo);
  addTearDown(drafts.close);
  final names = {
    fixtures.benchId: 'Bench Press',
    fixtures.inclineId: 'Incline Bench Press',
  };

  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<WorkoutCubit>.value(value: cubit),
        BlocProvider<SplitDraftsCubit>.value(value: drafts),
        BlocProvider<SettingsCubit>(
          create: (_) => SettingsCubit()
            ..addGraph(GraphConfig(exerciseId: fixtures.benchId))
            ..addGraph(
              GraphConfig(
                exerciseId: fixtures.benchId,
                metric: GraphMetric.record1rm,
              ),
            )
            ..addGraph(
              GraphConfig(
                exerciseId: fixtures.inclineId,
                metric: GraphMetric.volume,
              ),
            ),
          lazy: false,
        ),
      ],
      child: RepositoryScope(
        repository: repo,
        // Above MaterialApp so captures include dialogs, sheets, toasts
        // and the bottom bar.
        child: RepaintBoundary(
          key: screenshotBoundaryKey,
          child: const MyApp(),
        ),
      ),
    ),
  );

  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);

  var current = 'app-start';
  final failures = <String>[];

  // Real delays outside the fake-async zone let Isar's real watcher
  // events reach the StreamBuilders; the pumps advance the fake clock so
  // UI animations (form-error expand, transitions) finish before capture
  // instead of being caught mid-flight. (No pumpAndSettle: loading
  // spinners animate forever under fake time.)
  //
  // Frame exceptions (RenderFlex overflows etc.) do NOT throw in-body -
  // they land in the binding's pending slot. takeException() retrieves
  // and clears it, tagging the failure with the current screen and
  // capturing it before the sweep moves on.
  //
  // The sweep settles about 120 times, so the real delay is most of its run
  // time: 50 ms lands every read of the seeded database (0 ms does not:
  // "Last 80 kg x 8" goes missing) and keeps the sweep near 15 s.
  Future<void> settle() async {
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    // Parts that take a frame each to come in, or to go once a motion is over.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final dynamic pending = tester.takeException();
    if (pending != null) {
      failures.add('[$current] $pending');
      await recorder.captureFailure(current);
    }
  }

  Future<void> settleForData(bool Function() found) async {
    for (var i = 0; i < 20 && !found(); i++) {
      await settle();
    }
  }

  bool dataLoaded() => !tester.any(find.byType(FCircularProgress));

  void switchTab(int index) {
    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(index);
  }

  Future<void> guarded(String what, Future<void> Function() body) async {
    current = what;
    print('SCREENSHOT-SWEEP: $what @ $label');
    try {
      await body();
    } catch (e) {
      failures.add('[$what] $e');
      await recorder.captureFailure(what);
      rethrow;
    }
  }

  // Push a page onto the root navigator (how the app really presents
  // these screens - pushTo paints the route's theme background), capture
  // after settle, then pop. Capture must happen before the pop:
  // afterwards the boundary shows the base page again.
  // [dataReady] gates the capture on stream-backed content arriving.
  //
  // Route/dialog transitions are driven by the fake clock - runAsync
  // delays don't advance them, so pump(350 ms) is what actually completes
  // the 250 ms pushTo transition (without it the pushed page
  // builds but stays invisible and the capture shows the page beneath).
  Future<void> visit(
    String page,
    Widget pageWidget, {
    bool Function()? dataReady,
  }) => guarded(page, () async {
    unawaited(pushTo<void>(navigator.context, pageWidget));
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    if (dataReady != null) {
      await settleForData(dataReady);
    }
    try {
      await recorder.capture(page);
    } finally {
      navigator.pop();
      // Two pumps: one frame starts the transition, the second advances
      // the fake clock past it (a bare pump doesn't move the clock).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
    }
  });

  await settle();

  // Tab roots - real shell including the bottom bar. Tab switching via
  // onChange (hit-testing is brittle under the Offstage navigators).
  await guarded('Feed tab', () async {
    // It has no spinner: the body fills in once the workouts are read.
    await settleForData(() => tester.any(find.text('6 sets or more')));
    await recorder.capture('Feed tab');
  });
  await guarded('Feed analytics', () async {
    // The graphs sit under the recent workouts: scroll down to them.
    final feed = find
        .descendant(
          of: find.byType(FeedPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Add graph'),
      200,
      scrollable: feed,
    );
    await settle();
    await recorder.capture('Feed analytics');
    await tester.drag(feed, const Offset(0, 4000));
    await settle();
  });
  await guarded('History tab', () async {
    switchTab(1);
    await settleForData(() => tester.any(find.text('Upper Body')));
    await recorder.capture('History tab');
  });
  await guarded('Workout tab (in progress)', () async {
    switchTab(2);
    await settle();
    await recorder.capture('Workout tab (in progress)');
  });
  await guarded('Splits tab', () async {
    switchTab(3);
    await settle();
    await settleForData(() => tester.any(find.textContaining('Push Day')));
    await recorder.capture('Splits tab');
  });
  await guarded('Exercises tab', () async {
    switchTab(4);
    await settleForData(() => tester.any(find.text('Chest')));
    await recorder.capture('Exercises tab');
    await tester.tap(find.text('Movement'));
    await settle();
    await recorder.capture('Exercises tab (movement)');
    await tester.tap(find.text('Chest press'));
    await settle();
    await recorder.capture('Movement page');
    await tester.tap(find.byIcon(FLucideIcons.chevronLeft).last);
    await settle();
  });
  await guarded('Back to Feed tab', () async {
    switchTab(0);
    await settle();
  });

  await visit(
    'Settings page',
    const SettingsPage(),
    dataReady: () => tester.any(find.textContaining('Iron Temple')),
  );
  await visit('Data settings page', const DataSettingsPage());
  await visit(
    'Full device page',
    FullDevicePage(onCheck: () async => true, onOpen: () {}),
  );
  await visit('Welcome page', WelcomePage(onLeave: () {}));
  await visit(
    'Import split page',
    const ImportSplitPage(bundle: sharedSplitFixture),
    dataReady: () => tester.any(find.textContaining('your library')),
  );
  await visit(
    'Import split page (already here)',
    const ImportSplitPage(bundle: sharedChangesFixture),
    dataReady: () => tester.any(find.text('Is this the same exercise?')),
  );
  final backup = (await tester.runAsync(() => importBackupFixture(repo)))!;
  await guarded('Import backup page', () async {
    unawaited(
      pushTo<void>(navigator.context, ImportBackupPage(backup: backup)),
    );
    await settleForData(
      () => tester.any(find.text('What do you want to import?')),
    );
    await recorder.capture('Import backup page');
    await tester.ensureVisible(find.textContaining('new workouts'));
    await settle();
    await tester.tap(find.textContaining('new workouts'));
    await settle();
    await recorder.capture('Import items page');
    navigator.pop();
    await settle();
    for (final (answer, next) in const [
      ('Next', 'exercise'),
      ('Yes, merge them', 'split'),
      ('Merge', 'merging a split'),
      ('Next', 'workout'),
      ('Skip all', 'ready'),
    ]) {
      // In large text the answers end the page, under what they are about.
      if (!tester.any(find.text(answer))) {
        await tester.scrollUntilVisible(
          find.text(answer),
          200,
          scrollable: find.byType(Scrollable).last,
        );
      }
      await tester.ensureVisible(find.text(answer).last);
      await settle();
      await tester.tap(find.text(answer).last);
      await settle();
      await recorder.capture('Import backup page ($next)');
    }
    final otherPlan = find.text('Same name, other plan');
    if (otherPlan.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(otherPlan);
      await settle();
    }
    await tester.tap(otherPlan);
    await settle();
    await recorder.capture('Import answer sheet');
    await tester.tap(find.text('Done'));
    await settle();
    navigator.pop();
    await settle();
  });
  await visit('Split QR page', const SplitQrPage(bundle: sharedSplitFixture));
  await visit('Logging settings page', const LoggingSettingsPage());
  for (final (entry, label) in const [
    (NumberEntry.keypadRuler, 'Logging settings page (ruler)'),
    (NumberEntry.phoneKeyboard, 'Logging settings page (phone keyboard)'),
  ]) {
    SettingsCubit.maybeOf(navigator.context)?.setNumberEntry(entry);
    await visit(label, const LoggingSettingsPage());
  }
  SettingsCubit.maybeOf(navigator.context)
      ?.setNumberEntry(NumberEntry.keypadSteppers);
  await visit('Rest settings page', const RestSettingsPage());
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.timer);
  await visit('Rest settings page (timer)', const RestSettingsPage());
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.stopwatch);
  await visit(
    'Gyms page',
    const GymsPage(),
    dataReady: () => tester.any(find.text('Iron Temple')),
  );
  final blockNow = DateTime.now();
  SettingsCubit.maybeOf(navigator.context)
    ?..startTrainingBlock(
      start: blockNow.subtract(const Duration(days: 200)),
      name: 'Base building',
    )
    ..startTrainingBlock(start: blockNow.subtract(const Duration(days: 35)));
  await visit('Training block page', const TrainingBlockPage());
  SettingsCubit.maybeOf(navigator.context)
    ?..undoTrainingBlock()
    ..undoTrainingBlock();
  await visit(
    'Graph page',
    GraphPage(
      index: 0,
      data: AnalyticsData(
        sessions: fixtures.allSessions,
        exercises: fixtures.exercises,
        gyms: fixtures.allGyms,
      ),
    ),
  );
  await visit(
    'Progression page',
    const ProgressionPage(),
    dataReady: dataLoaded,
  );
  Future<void> pushSettled(Widget page) async {
    unawaited(pushTo<void>(navigator.context, page));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
  }

  Future<void> popSettled() async {
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
  }

  await visit('New exercise page', const NewExercisePage());
  await guarded('New exercise page (muscles)', () async {
    await pushSettled(const NewExercisePage());
    await tester.enterText(
      find.byType(EditableText).first,
      'Paused Dumbbell Row',
    );
    await settle();
    await tester.ensureVisible(find.text('Primary muscles'));
    await settle();
    await tester.tap(find.text('Primary muscles'));
    await settle();
    try {
      await recorder.capture('New exercise page (muscles)');
    } finally {
      await popSettled();
    }
  });
  await visit(
    'Exercise detail page',
    ExerciseDetailPage(exercise: fixtures.bench),
    dataReady: () => tester.any(find.byType(GraphChart)),
  );
  final press = fixtures.exercises.firstWhere((e) => e.machines.isNotEmpty);
  await guarded('New exercise page (name taken)', () async {
    await pushSettled(const NewExercisePage());
    await tester.enterText(find.byType(EditableText).first, press.title);
    await settle();
    await settle();
    try {
      await recorder.capture('New exercise page (name taken)');
    } finally {
      await popSettled();
    }
  });
  await guarded('Exercise detail page (machines)', () async {
    await pushSettled(ExerciseDetailPage(exercise: press));
    await settleForData(() => tester.any(find.byType(GraphChart)));
    await tester.ensureVisible(find.text('Convert a weight'));
    await settle();
    try {
      await recorder.capture('Exercise detail page (machines)');
    } finally {
      await popSettled();
    }
  });
  await visit(
    'Movement weights page',
    MovementWeightsPage(movement: .chestPress, exerciseId: press.id),
    dataReady: () => tester.any(find.text('Is about')),
  );
  final onMachine = fixtures.allSessions.firstWhere(
    (session) => session.sets.any((set) => set.machineId != null),
  );
  await visit(
    'Session detail page (machine)',
    SessionDetailPage(session: onMachine, gymName: 'Iron Temple'),
    dataReady: () => tester.any(find.text(press.title)),
  );
  await visit(
    'Session edit page (machine)',
    SessionEditPage(session: onMachine),
    dataReady: () => tester.any(find.text(press.title)),
  );
  await visit(
    'Session detail page',
    SessionDetailPage(session: fixtures.session, gymName: 'Iron Temple'),
    dataReady: () => tester.any(find.text('Bench Press')),
  );
  await visit(
    'Session edit page',
    SessionEditPage(session: fixtures.session),
    dataReady: () => tester.any(find.text('Bench Press')),
  );
  await guarded('Session detail page (folded)', () async {
    await pushSettled(
      SessionDetailPage(session: fixtures.session, gymName: 'Iron Temple'),
    );
    // Fold the first exercise to its best set.
    await tester.tap(find.text('Bench Press').last);
    await settle();
    try {
      await recorder.capture('Session detail page (folded)');
    } finally {
      await popSettled();
    }
  });
  await guarded('Session edit page (edited set)', () async {
    await pushSettled(SessionEditPage(session: fixtures.session));
    // Open the working set and step its weight up with the keypad, then
    // close it: the row shows its rating, the Edited tag and the Was line,
    // and the save bar slides up.
    // Large text puts the set under the fold.
    await tester.ensureVisible(find.textContaining('82.5 kg × 8').last);
    await settle();
    await tester.tap(find.textContaining('82.5 kg × 8').last);
    await settle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is TextField && w.focusNode?.debugLabel == 'edit set weight',
      ),
    );
    await settle();
    await tester.tap(find.bySemanticsLabel('Increase weight').last);
    await settle();
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    try {
      await recorder.capture('Session edit page (edited set)');
      current = 'Session edit page (menu)';
      await tester.tap(fButtonByTooltip('Workout options').last);
      await settle();
      await recorder.capture('Session edit page (menu)');
      current = 'Delete workout sheet';
      await tester.tap(find.text('Delete workout').last);
      await settle();
      await recorder.capture('Delete workout sheet');
      await tester.tap(find.text('Keep workout').last);
      await settle();
      current = 'Discard changes sheet';
      await tester.tap(find.text('Discard').last);
      await settle();
      await recorder.capture('Discard changes sheet');
      await tester.tap(find.text('Discard change').last);
      await settle();
    } finally {
      await popSettled();
    }
  });
  await guarded('Session edit page (keypad)', () async {
    await pushSettled(SessionEditPage(session: fixtures.session));
    // Large text puts the set under the fold.
    await tester.ensureVisible(find.textContaining('82.5 kg × 8').last);
    await settle();
    await tester.tap(find.textContaining('82.5 kg × 8').last);
    await settle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is TextField && w.focusNode?.debugLabel == 'edit set weight',
      ),
    );
    // One settle opens the keypad and starts lifting the row above it, the
    // second lets that scroll finish.
    await settle();
    await settle();
    try {
      await recorder.capture('Session edit page (keypad)');
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      await settle();
      await popSettled();
    }
  });
  await guarded('Start time sheet', () async {
    await pushSettled(SessionEditPage(session: fixtures.session));
    await tester.tap(find.text('Started').last);
    await settle();
    try {
      await recorder.capture('Start time sheet');
    } finally {
      navigator.pop();
      await settle();
      await popSettled();
    }
  });
  await visit(
    'Exercise page',
    ExercisePage(exerciseId: fixtures.benchId),
    // Last session loaded: its values sit small under the logged ones.
    dataReady: () => tester.any(find.text('82.5')),
  );
  for (final (entry, label) in [
    (NumberEntry.keypadSteppers, 'Exercise page (keypad and steppers)'),
    (NumberEntry.keypadRuler, 'Exercise page (keypad and ruler)'),
  ]) {
    await guarded(label, () async {
      final settings = SettingsCubit.maybeOf(navigator.context)!
        ..setNumberEntry(entry);
      unawaited(
        pushTo<void>(
          navigator.context,
          ExercisePage(exerciseId: fixtures.benchId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settleForData(() => tester.any(find.text('82.5')));
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is TextField && (w.controller?.text.isEmpty ?? false),
            )
            .first,
      );
      // One settle opens the keypad and starts lifting the row above it, the
      // second lets that scroll finish.
      await settle();
      await settle();
      try {
        await recorder.capture(label);
      } finally {
        FocusManager.instance.primaryFocus?.unfocus();
        await settle();
        navigator.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await settle();
        settings.setNumberEntry(NumberEntry.keypadSteppers);
      }
    });
  }
  await guarded('Exercise page (errors)', () async {
    unawaited(
      pushTo<void>(
        navigator.context,
        ExercisePage(exerciseId: fixtures.benchId),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settleForData(() => tester.any(find.text('82.5')));
    // The open row (set 2, after the logged warm-up and set 1): a weight
    // and a rep count out of range.
    Finder field(String label) => find
        .byWidgetPredicate(
          (w) => w is TextField && w.focusNode?.debugLabel == label,
        )
        .at(2);
    await tester.enterText(field('set weight'), '20000');
    await tester.enterText(field('set reps'), '0.05');
    await tester.pump();
    await tester.tap(find.text('Log 20000 kg × 0.05').first);
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    try {
      await recorder.capture('Exercise page (errors)');
    } finally {
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
    }
  });
  await guarded('Exercise page (compared with last time)', () async {
    unawaited(
      pushTo<void>(
        navigator.context,
        ExercisePage(exerciseId: fixtures.benchId),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settleForData(() => tester.any(find.text('82.5')));
    // Open the logged set 1: it was lighter than last time's. In large text
    // the page opens on the set to do, with set 1 scrolled past the bar.
    final first = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Set 1 logged',
    );
    if (first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(first);
      await settle();
    }
    await tester.tap(first);
    await settle();
    try {
      await recorder.capture('Exercise page (compared with last time)');
    } finally {
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
    }
  });
  await guarded('Exercise page (rest timer)', () async {
    final settings = SettingsCubit.maybeOf(navigator.context)!
      ..setRestClock(RestClock.timer);
    unawaited(
      pushTo<void>(
        navigator.context,
        ExercisePage(exerciseId: fixtures.benchId),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settleForData(() => tester.any(find.text('82.5')));
    try {
      await recorder.capture('Exercise page (rest timer)');
    } finally {
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
      settings.setRestClock(RestClock.stopwatch);
    }
  });
  await visit(
    'Split day editor',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 0),
    dataReady: () => tester.any(find.text('Bench Press')),
  );
  // With the timer, each exercise shows its rest beside its menu.
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.timer);
  await visit(
    'Split day editor (rest timer)',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 0),
    dataReady: () => tester.any(find.text('Bench Press')),
  );
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.stopwatch);
  await visit(
    'Exercise picker page',
    const ExercisePickerPage(),
    dataReady: () => tester.any(find.text('Bench Press')),
  );

  final pageContext = tester.element(find.byType(FeedPage));

  Future<void> openAndClose(
    String what,
    Future<void> Function() open, {
    bool root = false,
  }) => guarded(what, () async {
    unawaited(open());
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    try {
      await recorder.capture(what);
    } finally {
      Navigator.of(pageContext, rootNavigator: root).pop();
      // Two pumps: one frame starts the transition, the second advances
      // the fake clock past it (a bare pump doesn't move the clock).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
    }
  });

  await openAndClose(
    'Graph editor sheet',
    () => GraphEditor.show(
      pageContext,
      exercises: fixtures.exercises,
      initial: GraphConfig(exerciseId: fixtures.benchId),
    ),
    root: true,
  );
  await openAndClose(
    'Edit gym sheet',
    () => editGymSheet(
      pageContext,
      title: 'Edit gym',
      actions: GymAction.values.toSet(),
      initial: Gym(
        name: 'Very Long Gym Name - Westfield Century City',
        description: 'Busy hours',
        order: 1,
      ),
    ),
    root: true,
  );
  await openAndClose(
    'Gym picker sheet',
    () => showGymPicker(
      pageContext,
      fixtures.allGyms,
      currentId: fixtures.allGyms.first.id,
      oneWorkoutOnly: true,
    ),
    root: true,
  );
  await openAndClose(
    'Machine setup sheet',
    () => showMachineSetupSheet(
      pageContext,
      gymId: fixtures.allGyms.last.id,
      gymName: fixtures.allGyms.last.name,
      exerciseId: fixtures.benchId,
      exerciseName: 'Leg Press',
      note: 'Seat 4, back pad 2',
    ),
    root: true,
  );
  await openAndClose(
    'Machine picker sheet',
    () => showMachinePicker(
      pageContext,
      exercise: press,
      gymId: fixtures.allGyms.first.id,
      selectedId: 1,
      last: PreviousPerformance(
        date: onMachine.startTime,
        gymId: fixtures.allGyms.first.id,
        sets: onMachine.sets,
      ),
    ),
    root: true,
  );
  await openAndClose(
    'Add machine sheet',
    () => showAddMachineSheet(
      pageContext,
      exercise: press,
      gymId: fixtures.allGyms.first.id,
      picksGym: true,
    ),
    root: true,
  );
  await openAndClose(
    'Rep target sheet',
    () => showSetTargetSheet(
      pageContext,
      title: 'Rep target',
      subtitle: 'For exercises you add to a split day',
      sets: const [SetTarget(8, 12)],
      index: 0,
      allowWarmup: false,
      allowInstructions: false,
    ),
    root: true,
  );
  await openAndClose(
    'New split sheet',
    () => showNewSplitSheet(pageContext),
    root: true,
  );
  await openAndClose(
    'Share split sheet',
    () => showShareSplitSheet(pageContext, splits: [fixtures.split]),
    root: true,
  );
  await openAndClose(
    'Rest sheet',
    () => showRestSheet(
      pageContext,
      title: 'Bench Press, rest',
      description: 'Push Day. Saved as 3:00.',
      initial: 180,
      defaultRest: 120,
      actionLabel: 'Done',
    ),
    root: true,
  );
  await openAndClose(
    'Set target sheet',
    () => showSetTargetSheet(
      pageContext,
      title: 'Bench Press, set 2',
      subtitle: 'Push Day. Saved as 8-12 reps.',
      sets: [
        const SetTarget.warmup(12),
        const SetTarget(8, 12).withInstructions(
          'Lower for 3 seconds, pause on your chest, then press.',
        ),
        const SetTarget(8, 12),
        const SetTarget(8, 12),
      ],
      index: 1,
    ),
    root: true,
  );
  await openAndClose(
    'History calendar sheet',
    () => showHistoryCalendar(
      pageContext,
      index: WorkoutDateIndex.fromSessions(fixtures.allSessions),
    ),
    root: true,
  );
  await openAndClose(
    'Day range sheet',
    () => showDayRangeSheet(
      pageContext,
      title: 'Choose dates',
      initial: (from: DateTime(2026, 3, 9), to: DateTime(2026, 3, 13)),
      first: DateTime(2025, 11, 9),
      today: DateTime(2026, 3, 18),
    ),
    root: true,
  );
  await openAndClose(
    'Effort sheet',
    () => showEffortSheet(
      pageContext,
      title: 'Set 2 rating',
      scale: EffortScale.rpe,
      rpe: 8,
    ),
    root: true,
  );

  // Unsaved edits: a changed target, a renamed day and a new day.
  drafts.edit(
    fixtures.split,
    (draft) => draft
        .updateDay(
          0,
          (day) => day.updateExercise(
            0,
            (exercise) => exercise.withSet(2, const SetTarget(6, 8)),
          ),
        )
        .updateDay(1, (day) => day.copyWith(title: 'Pull Day'))
        .addDay('Leg Day'),
    note: const SplitEditNote('Day added', 'Leg Day'),
  );
  await guarded('Splits tab (unsaved changes)', () async {
    switchTab(3);
    await settle();
    await recorder.capture('Splits tab (unsaved changes)');
    switchTab(0);
    await settle();
  });
  await visit(
    'Split day editor (unsaved changes)',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 0),
    dataReady: () => tester.any(find.text('Bench Press')),
  );
  await openAndClose(
    'Review changes sheet',
    () => showReviewChangesSheet(
      pageContext,
      split: fixtures.split,
      names: names,
      timed: const {},
      variants: const {},
    ),
    root: true,
  );
  drafts.discard(fixtures.split.id);

  drafts.edit(
    fixtures.split,
    (draft) => draft.updateDay(0, (day) => day.supersetWithNext(0)),
    note: const SplitEditNote('Superset made', 'Bench Press', day: 0),
  );
  await visit(
    'Split day editor (superset)',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 0),
    dataReady: () => tester.any(find.text('Superset')),
  );
  drafts.discard(fixtures.split.id);

  await guarded('End-workout sheet', () async {
    unawaited(pushTo<void>(navigator.context, const WorkoutPage()));
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    await tester.tap(find.text('Finish'));
    // The sheet opens once the PRs to show in it are read.
    await settleForData(() => tester.any(find.text('Keep going')));
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    await recorder.capture('End-workout sheet');
    await tester.tap(find.text('Keep going'));
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    await runWithApp(tester, cubit.endWorkout);
    await settle();
    navigator.pop();
    // Two pumps: one frame starts the transition, the second advances
    // the fake clock past it (a bare pump doesn't move the clock).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
  });

  // The workout just ended, so the sheet no longer refuses to open.
  await openAndClose(
    'New block sheet',
    () => showNewBlockSheet(pageContext),
    root: true,
  );

  await guarded('Workout tab (idle)', () async {
    switchTab(2);
    await settle();
    // The next day follows the workout just saved.
    await settleForData(() => tester.any(find.textContaining('Start Pull')));
    await recorder.capture('Workout tab (idle)');
  });

  await guarded('Workout tab (idle, long plan)', () async {
    // A day too long for any of the sizes: its plan runs past the fold.
    final library = await runWithApp(tester, repo.exercises.getAll);
    final long = WorkoutSplit(
      title: 'Upper Lower',
      order: 1,
      splitDays: [
        WorkoutSplitDay(
          title: 'Upper',
          exercises: [
            for (final (i, exercise) in library.take(8).indexed)
              ExerciseItem(
                exerciseId: exercise.id,
                order: i,
                sets: [
                  for (var k = 0; k < 3; k++)
                    PlannedSet(order: k, minReps: 8, maxReps: 12),
                ],
              ),
          ],
        ),
      ],
    );
    await runWithApp(tester, () => repo.splits.put(long));
    tester
        .element(find.byType(MyApp))
        .read<SettingsCubit>()
        .setCurrentSplit(long.id);
    await settleForData(() => tester.any(find.text('Start Upper')));
    await settle();
    await recorder.capture('Workout tab (idle, long plan)');
  });

  await guarded('History tab (restore strip)', () async {
    // A workout discarded a moment ago can still come back.
    cubit.startWorkout();
    cubit.addExercise(exerciseId: fixtures.benchId, name: 'Bench Press');
    cubit.logSet(
      exerciseId: fixtures.benchId,
      exerciseName: 'Bench Press',
      weight: 80,
      reps: 8,
    );
    await cubit.discardWorkout();
    switchTab(1);
    await settle();
    try {
      await recorder.capture('History tab (restore strip)');
    } finally {
      switchTab(2);
      await settle();
    }
  });

  await guarded('Train from sheet', () async {
    // The split's name opens the sheet, whose last row starts a free
    // workout.
    await tester.tap(
      find.descendant(
        of: find.byType(StartView),
        matching: find.text('Upper Lower'),
      ),
    );
    await settleForData(() => tester.any(find.text('Train from')));
    await settle();
    await recorder.capture('Train from sheet');
    // A tap outside the sheet closes it.
    await tester.tapAt(const Offset(4, 4));
    await settle();
  });

  await guarded('Workout tab (movements)', () async {
    cubit.startPlanWorkout(
      title: 'Legs',
      exercises: [
        for (final (i, pattern) in const [
          MovementPattern.squat,
          MovementPattern.straightLegCalfRaise,
        ].indexed)
          PlanExercise.open(
            pattern,
            order: i,
            sets: [PlannedSet(minReps: 8, maxReps: 12)],
          ),
      ],
    );
    await settle();
    await recorder.capture('Workout tab (movements)');
  });
  await visit(
    'Choose exercise page',
    ChooseExercisePage(slotId: cubit.state.plan.first.exerciseId),
    dataReady: () => tester.any(find.text('Use Squat')),
  );
  await tester.runAsync(cubit.discardWorkout);
  cubit.startPlanWorkout(
    title: 'Push',
    exercises: [
      PlanExercise(exerciseId: fixtures.benchId, name: 'Bench Press'),
    ],
  );
  await visit(
    'Choose exercise page (swap)',
    ChooseExercisePage(slotId: fixtures.benchId),
    dataReady: () => tester.any(find.textContaining('Instead of')),
  );
  await tester.runAsync(cubit.discardWorkout);
  await visit(
    'Movement picker page',
    MovementPickerPage(
      title: 'Add movements',
      actionLabel: (count) => 'Add $count movements',
      initial: const [MovementPattern.squat, MovementPattern.hipHinge],
    ),
  );

  // A round of a superset in: the second one is up.
  cubit.startPlanWorkout(
    title: 'Push',
    exercises: [
      for (final (i, id) in [fixtures.benchId, fixtures.inclineId].indexed)
        PlanExercise(
          exerciseId: id,
          name: names[id]!,
          order: i,
          supersetWithNext: i == 0,
          sets: [
            for (var k = 0; k < 3; k++)
              PlannedSet(order: k, minReps: 8, maxReps: 12),
          ],
        ),
    ],
  );
  for (final id in [fixtures.benchId, fixtures.inclineId]) {
    cubit.logSet(exerciseId: id, exerciseName: names[id]!, weight: 80, reps: 8);
  }
  await guarded('Workout tab (superset)', () async {
    await settle();
    await recorder.capture('Workout tab (superset)');
  });
  for (final layout in SupersetLayout.values) {
    SettingsCubit.maybeOf(navigator.context)?.setSupersetLayout(layout);
    await visit(
      'Exercise page (superset, ${layout.name})',
      ExercisePage(exerciseId: fixtures.benchId),
      dataReady: () => tester.any(find.textContaining('Log 80 kg')),
    );
  }
  SettingsCubit.maybeOf(navigator.context)
      ?.setSupersetLayout(SupersetLayout.list);
  await tester.runAsync(cubit.discardWorkout);

  cubit
    ..startWorkout(gym: fixtures.allGyms.first)
    ..addExercise(exerciseId: press.id, name: press.title);
  await visit(
    'Exercise page (machine)',
    ExercisePage(exerciseId: press.id),
    dataReady: () => tester.any(find.textContaining('Life Fitness')),
  );
  await openAndClose(
    'New variant sheet',
    () => showNewVariantSheet(
      pageContext,
      exercise: press,
      gymName: fixtures.allGyms.first.name,
    ),
    root: true,
  );
  // What the machines so far stand for becomes Variant 1.
  final variant = (await tester.runAsync(
    () => repo.exercises.addVariant(press.id, name: 'Seated, wide handles'),
  ))!;
  final varied = (await tester.runAsync(
    () => repo.exercises.getById(press.id),
  ))!;
  await visit(
    'Exercise page (variant)',
    ExercisePage(exerciseId: press.id),
    dataReady: () => tester.any(find.textContaining('Variant 1')),
  );
  cubit.setGym(fixtures.allGyms.last);
  await visit(
    'Exercise page (variant not said)',
    ExercisePage(exerciseId: press.id),
    dataReady: () => tester.any(find.text('Choose')),
  );
  final options = (await tester.runAsync(
    () => variantsWithLastTime(pageContext, varied),
  ))!;
  await openAndClose(
    'Variant sheet',
    () => showVariantSheet(
      pageContext,
      exercise: varied,
      options: options,
      selected: options.first,
      gymName: fixtures.allGyms.first.name,
    ),
    root: true,
  );
  await tester.runAsync(cubit.discardWorkout);
  await visit(
    'Exercise detail page (variants)',
    ExerciseDetailPage(exercise: varied),
    dataReady: () => tester.any(find.byType(GraphChart)),
  );
  await guarded('Exercise detail page (where you do it)', () async {
    await pushSettled(ExerciseDetailPage(exercise: varied));
    await settleForData(() => tester.any(find.byType(GraphChart)));
    await tester.ensureVisible(find.text('Convert a weight'));
    await settle();
    try {
      await recorder.capture('Exercise detail page (where you do it)');
    } finally {
      await popSettled();
    }
  });
  drafts.edit(
    fixtures.split,
    (draft) => draft.updateDay(
      1,
      (day) => day
          .addExercise(press.id, const [SetTarget(8, 10)])
          .updateExercise(
            day.exercises.length,
            (exercise) => exercise.onVariant(variant),
          ),
    ),
    note: const SplitEditNote('Exercise added', 'Chest Press', day: 1),
  );
  await visit(
    'Split day editor (variant)',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 1),
    dataReady: () => tester.any(find.text('Seated, wide handles')),
  );
  drafts.edit(
    fixtures.split,
    (draft) => draft.updateDay(
      1,
      (day) => day.updateExercise(
        day.exercises.length - 1,
        (exercise) => exercise.onVariant(null),
      ),
    ),
    note: const SplitEditNote('Variant changed', 'Chest Press', day: 1),
  );
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.timer);
  await visit(
    'Split day editor (any variant, rest timer)',
    SplitDayEditorPage(splitId: fixtures.split.id, dayIndex: 1),
    dataReady: () => tester.any(find.text('Any')),
  );
  SettingsCubit.maybeOf(navigator.context)?.setRestClock(RestClock.stopwatch);
  drafts.discard(fixtures.split.id);

  await guarded('Workout tab (free workout)', () async {
    cubit.startWorkout();
    cubit.addExercise(exerciseId: fixtures.benchId, name: 'Bench Press');
    cubit.addExercise(
      exerciseId: fixtures.inclineId,
      name: 'Incline Bench Press',
    );
    cubit.logSet(
      exerciseId: fixtures.benchId,
      exerciseName: 'Bench Press',
      weight: 60,
      reps: 10,
      type: SetType.warmup,
    );
    cubit.logSet(
      exerciseId: fixtures.benchId,
      exerciseName: 'Bench Press',
      weight: 80,
      reps: 8,
    );
    await settle();
    await recorder.capture('Workout tab (free workout)');
  });

  // Fire any pending hydration-debounce timers before the binding checks
  // for leaked timers, and restore the platform override before the
  // foundation invariant check (addTearDown runs too late for both).
  await tester.pump(const Duration(seconds: 5));
  debugDefaultTargetPlatformOverride = null;

  if (failures.isNotEmpty) {
    fail('Render failures during sweep:\n${failures.join('\n---\n')}');
  }
}
