// ignore_for_file: avoid_print

// The sweep body is split from the *_test.dart entries because of a libisar
// limitation: its native worker pool is sized to the CPU count (4 on the CI
// runner), and one process running 6 size cases in a row wedges native IO
// around the 5th case (watchers hold pool workers). One *_test.dart file per
// size gives each case its own flutter_tester process, and with it a fresh
// native pool, so every case sees the always-passes "one open instance"
// condition that CI previously met only for the first 4 sizes.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/workout_dates.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/analytics/widgets/graph_editor.dart';
import 'package:tracker/ui/analytics/widgets/graph_page.dart';
import 'package:tracker/ui/analytics/widgets/progression_page.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/ui/exercises/widgets/exercises_page.dart';
import 'package:tracker/ui/exercises/widgets/new_exercise_page.dart';
import 'package:tracker/ui/feed/widgets/feed_page.dart';
import 'package:tracker/ui/history/widgets/calendar/history_calendar.dart';
import 'package:tracker/ui/history/widgets/history_page.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/gyms_page.dart';
import 'package:tracker/ui/settings/widgets/new_block_sheet.dart';
import 'package:tracker/ui/settings/widgets/settings_page.dart';
import 'package:tracker/ui/settings/widgets/training_block_page.dart';
import 'package:tracker/ui/settings/widgets/splits_settings_page.dart';
import 'package:tracker/ui/settings/widgets/workout_settings_page.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/splits/widgets/split_day_editor_page.dart';
import 'package:tracker/ui/splits/widgets/splits_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/exercise_picker_page.dart';
import 'package:tracker/ui/workout/widgets/gym_factor_sheet.dart';
import 'package:tracker/ui/workout/widgets/gym_picker.dart';
import 'package:tracker/ui/workout/widgets/machine_setup.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

import '../../../testing/fakes/in_memory_storage.dart';

import 'package:tracker/ui/settings/widgets/data_settings_page.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/share_split_sheet.dart';

import '../../../testing/test_fixtures.dart';
import '../../../testing/test_fonts.dart';
import '../../../testing/test_helpers.dart';

/// Run the full overflow sweep at one window size. Called by one dedicated
/// `*_test.dart` file per size - never register multiple sizes in one file.
Future<void> sweepSize(WidgetTester tester, String label, Size size) async {
  await tester.runAsync(loadTestFonts);
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // Isar calls are real async IO: they must run inside `runAsync` or they
  // never complete in the testWidgets fake-async zone. Every step is bounded
  // so a stalled native IO fails fast with the offending stage named, instead
  // of a silent 10-minute test timeout. (tester.runAsync reports a callback
  // error and completes null - it never rethrows - so the timeout exception
  // fails the test while the body continues; the SWEEP markers still show
  // exactly which stage stalled.)
  Isar? isar;
  SweepFixtures? fixtures;
  _mark('Isar setup');
  await tester.runAsync(() async {
    isar =
        await openTestIsar([
          ExerciseSchema,
          GymSchema,
          WorkoutSplitSchema,
          WorkoutSessionSchema,
        ], name: 'isar_sweep_$label').timeout(
          const Duration(minutes: 1),
          onTimeout: () => throw TimeoutException('Isar.open stalled'),
        );
    final repo = TrackerRepository(isar!);
    await seedExercisesIfNeeded(repo).timeout(
      const Duration(minutes: 1),
      onTimeout: () => throw TimeoutException('seedExercises stalled'),
    );
    fixtures = await seedSweepFixtures(repo).timeout(
      const Duration(minutes: 1),
      onTimeout: () => throw TimeoutException('seedSweepFixtures stalled'),
    );
  });
  final repo = TrackerRepository(isar!);
  final sweepFixtures = fixtures!;

  HydratedBloc.storage = InMemoryStorage();
  final cubit = WorkoutCubit(repository: repo);
  addTearDown(cubit.close);
  startSweepWorkout(cubit, sweepFixtures);
  final drafts = SplitDraftsCubit(repository: repo);
  addTearDown(drafts.close);

  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<WorkoutCubit>.value(value: cubit),
        BlocProvider<SplitDraftsCubit>.value(value: drafts),
        BlocProvider<SettingsCubit>(
          create: (_) => SettingsCubit()
            ..addGraph(GraphConfig(exerciseId: sweepFixtures.benchId))
            ..addGraph(
              GraphConfig(
                exerciseId: sweepFixtures.benchId,
                metric: GraphMetric.record1rm,
              ),
            )
            ..addGraph(
              GraphConfig(
                exerciseId: sweepFixtures.inclineId,
                metric: GraphMetric.volume,
              ),
            ),
          lazy: false,
        ),
      ],
      child: RepositoryScope(repository: repo, child: const MyApp()),
    ),
  );

  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);

  // Real delays outside the fake-async zone let Isar's real watcher events
  // reach the StreamBuilders; a plain pump then renders. (No pumpAndSettle:
  // loading spinners animate forever under fake time.) The real delay is most
  // of the sweep's run time; 50 ms is enough for the seeded database, as in
  // the visual sweep.
  Future<void> settle() async {
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  await settle();

  Future<void> visit(String page, Widget pageWidget) async {
    _mark('$page @ $label');
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => pageWidget)),
    );
    await settle();
    navigator.pop();
    await settle();
  }

  await visit('FeedPage', const FeedPage());
  await visit('HistoryPage', const HistoryPage());
  await visit('WorkoutPage (in progress)', const WorkoutPage());
  await visit('SplitsPage', const SplitsPage());
  await visit('ExercisePage', ExercisePage(exerciseId: sweepFixtures.benchId));
  await visit('ExercisesPage', const ExercisesPage());

  await visit('SettingsPage', const SettingsPage());
  await visit('DataSettingsPage', const DataSettingsPage());
  await visit(
    'ImportSplitPage',
    const ImportSplitPage(bundle: sharedSplitFixture),
  );
  await visit('SplitQrPage', const SplitQrPage(bundle: sharedSplitFixture));
  await visit('WorkoutSettingsPage', const WorkoutSettingsPage());
  await visit('SplitsSettingsPage', const SplitsSettingsPage());
  await visit('GymsPage', const GymsPage());
  final blockNow = DateTime.now();
  SettingsCubit.maybeOf(navigator.context)
    ?..startTrainingBlock(
      start: blockNow.subtract(const Duration(days: 200)),
      name: 'Base building',
    )
    ..startTrainingBlock(start: blockNow.subtract(const Duration(days: 35)));
  await visit('TrainingBlockPage', const TrainingBlockPage());
  SettingsCubit.maybeOf(navigator.context)
    ?..undoTrainingBlock()
    ..undoTrainingBlock();
  await visit('ProgressionPage', const ProgressionPage());
  await visit(
    'GraphPage',
    GraphPage(
      index: 0,
      data: AnalyticsData(
        sessions: sweepFixtures.allSessions,
        exercises: sweepFixtures.exercises,
        gyms: sweepFixtures.allGyms,
      ),
    ),
  );
  await visit('NewExercisePage', const NewExercisePage());
  await visit(
    'ExerciseDetailPage',
    ExerciseDetailPage(exercise: sweepFixtures.bench),
  );
  await visit(
    'SessionDetailPage',
    SessionDetailPage(session: sweepFixtures.session, gymName: 'Iron Temple'),
  );
  await visit(
    'SessionEditPage',
    SessionEditPage(session: sweepFixtures.session),
  );
  await visit(
    'HistoryCalendar',
    Material(
      type: MaterialType.transparency,
      child: SingleChildScrollView(
        child: HistoryCalendar(
          index: WorkoutDateIndex.fromSessions(sweepFixtures.allSessions),
          onPickDay: (_) {},
        ),
      ),
    ),
  );

  // These steps open menus, dialogs and folds: the fake clock has to move
  // for them to finish.
  Future<void> settleMotion() async {
    await settle();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // A past workout with its first exercise folded to its best set.
  _mark('SessionDetailPage (folded) @ $label');
  unawaited(
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SessionDetailPage(
          session: sweepFixtures.session,
          gymName: 'Iron Temple',
        ),
      ),
    ),
  );
  await settleMotion();
  await tester.tap(find.text('Bench Press').last);
  await settleMotion();
  navigator.pop();
  await settleMotion();

  // The edit page with a set opened up and changed: the steppers, the
  // rating strip, the Edited tag, the Was line and the save bar; then its
  // menu and the delete confirmation.
  _mark('SessionEditPage (edited set) @ $label');
  unawaited(
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SessionEditPage(session: sweepFixtures.session),
      ),
    ),
  );
  await settleMotion();
  await tester.tap(find.textContaining('82.5 kg × 8').last);
  await settleMotion();
  // The keypad's steppers edit the set; closing it leaves the edited row.
  await tester.tap(
    find.byWidgetPredicate(
      (w) => w is TextField && w.focusNode?.debugLabel == 'edit set weight',
    ),
  );
  await settleMotion();
  await tester.tap(find.bySemanticsLabel('Increase weight').last);
  await settleMotion();
  FocusManager.instance.primaryFocus?.unfocus();
  await settleMotion();
  _mark('SessionEditPage menu @ $label');
  await tester.tap(fButtonByTooltip('Workout options').last);
  await settleMotion();
  await tester.tap(find.text('Delete workout').last);
  await settleMotion();
  await tester.tap(find.text('Cancel').last);
  await settleMotion();
  navigator.pop();
  await settleMotion();

  await visit(
    'SplitDayEditorPage',
    SplitDayEditorPage(splitId: sweepFixtures.split.id, dayIndex: 0),
  );
  await visit('ExercisePickerPage', const ExercisePickerPage());

  final pageContext = tester.element(find.byType(FeedPage));

  Future<void> openAndClose(
    String what,
    Future<void> Function() open, {
    bool root = false,
  }) async {
    _mark('$what @ $label');
    unawaited(open());
    await settle();
    Navigator.of(pageContext, rootNavigator: root).pop();
    await settle();
  }

  await openAndClose(
    'GraphEditor sheet',
    () => GraphEditor.show(
      pageContext,
      exercises: sweepFixtures.exercises,
      initial: GraphConfig(exerciseId: sweepFixtures.benchId),
    ),
    root: true,
  );
  await openAndClose(
    'Edit gym sheet',
    () => editGymSheet(
      pageContext,
      title: 'Edit Gym',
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
      sweepFixtures.allGyms,
      currentId: sweepFixtures.allGyms.first.id,
      oneWorkoutOnly: true,
    ),
    root: true,
  );
  await openAndClose(
    'Gym factor sheet',
    () => showGymFactorSheet(
      pageContext,
      exerciseId: sweepFixtures.benchId,
      exerciseName: 'Leg Press',
      conversion: GymConversion(
        from: sweepFixtures.allGyms.first,
        to: sweepFixtures.allGyms.last,
        fromFactor: GymFactor.home,
        toFactor: gymFactorOf(
          sweepFixtures.allGyms.last,
          sweepFixtures.benchId,
        ),
      ),
      fromKilograms: 180,
      homeName: sweepFixtures.allGyms.first.name,
    ),
    root: true,
  );
  await openAndClose(
    'Machine setup sheet',
    () => showMachineSetupSheet(
      pageContext,
      gymId: sweepFixtures.allGyms.last.id,
      gymName: sweepFixtures.allGyms.last.name,
      exerciseId: sweepFixtures.benchId,
      exerciseName: 'Leg Press',
      note: 'Seat 4, back pad 2',
    ),
    root: true,
  );

  await openAndClose(
    'History calendar sheet',
    () => showHistoryCalendar(
      pageContext,
      index: WorkoutDateIndex.fromSessions(sweepFixtures.allSessions),
    ),
    root: true,
  );

  _mark('End-workout dialog @ $label');
  unawaited(
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const WorkoutPage()),
    ),
  );
  await settle();
  await tester.tap(find.text('Finish'));
  await settle();
  await tester.tap(find.text('Keep going'));
  await settle();

  _mark('endWorkout @ $label');
  // The Isar write fans out to every live watcher, which can take a while
  // under a throttled CI runner - hence the generous bound.
  await tester.runAsync(
    () => cubit.endWorkout().timeout(
      const Duration(minutes: 5),
      onTimeout: () => throw TimeoutException('endWorkout stalled'),
    ),
  );
  _mark('done @ $label');

  // The workout just ended, so the sheet no longer refuses to open.
  await openAndClose(
    'New block sheet',
    () => showNewBlockSheet(pageContext),
    root: true,
  );

  // A free workout builds its exercise cards as they are added.
  cubit.startWorkout();
  cubit.addExercise(exerciseId: sweepFixtures.benchId, name: 'Bench Press');
  cubit.addExercise(
    exerciseId: sweepFixtures.inclineId,
    name: 'Incline Bench Press',
  );
  cubit.logSet(
    exerciseId: sweepFixtures.benchId,
    exerciseName: 'Bench Press',
    weight: 60,
    reps: 10,
    type: SetType.warmup,
  );
  cubit.logSet(
    exerciseId: sweepFixtures.benchId,
    exerciseName: 'Bench Press',
    weight: 80,
    reps: 8,
  );
  await visit('WorkoutPage (free workout)', const WorkoutPage());
  await visit(
    'ExercisePage (free workout)',
    ExercisePage(exerciseId: sweepFixtures.benchId),
  );

  // Fire any pending hydration-debounce timers before the binding checks for
  // leaked timers, and restore the platform override before the foundation
  // invariant check (addTearDown runs too late for both).
  await tester.pump(const Duration(seconds: 5));
  debugDefaultTargetPlatformOverride = null;
}

void _mark(String what) => print('SWEEP: $what');
