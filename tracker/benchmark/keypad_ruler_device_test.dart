// Number entry ruler benchmark: the real app (MyApp + Isar + the sweep
// fixtures), an exercise of a running workout with the keypad and ruler up,
// then the ruler dragged both ways at two speeds and flung, and the same in
// History's Edit workout with 24 sets. Engine
// FrameTimings, profile mode, on an Android device or emulator. Run from
// tracker/:
//   fvm flutter drive --profile -d <device> --driver=benchmark/drive/history_calendar_driver.dart --target=benchmark/keypad_ruler_device_test.dart
// With --no-dds --dart-define=BENCH_TRACE=true it also records a timeline.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/feed/widgets/feed_page.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';

import '../testing/fakes/in_memory_storage.dart';
import '../testing/test_fixtures.dart';

const int _runs = 6;

/// Records one traced pass, with an event per widget build and layout, into
/// the driver's response data (`timeline`).
const bool _trace = bool.fromEnvironment('BENCH_TRACE');

/// The frame budget aimed for, build and raster each.
const int _budgetUs = 6000;

/// Every reported FrameTiming, by frame number.
class _Timings {
  _Timings() {
    SchedulerBinding.instance.addTimingsCallback(_on);
  }
  final Map<int, FrameTiming> byFrame = {};
  void _on(List<FrameTiming> t) {
    for (final f in t) {
      byFrame[f.frameNumber] = f;
    }
  }

  void dispose() => SchedulerBinding.instance.removeTimingsCallback(_on);
}

class _Phase {
  final ui = <int>[];
  final raster = <int>[];

  static String _ms(int us) => (us / 1000).toStringAsFixed(2);

  static String _stats(List<int> v) {
    final s = [...v]..sort();
    if (s.isEmpty) return 'none';
    final over = s.where((us) => us > _budgetUs).length;
    return 'median=${_ms(s[s.length ~/ 2])}ms '
        'p90=${_ms(s[((s.length - 1) * 90) ~/ 100])}ms '
        'p99=${_ms(s[((s.length - 1) * 99) ~/ 100])}ms '
        'max=${_ms(s.last)}ms over=$over';
  }

  String line(String name) =>
      'BENCH ruler | $name | frames=${ui.length} | '
      'ui ${_stats(ui)} | raster ${_stats(raster)}';
}

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

  testWidgets('dragging the number entry ruler', (tester) async {
    HydratedBloc.storage = InMemoryStorage();
    final dir = Directory.systemTemp.createTempSync('bench_ruler');
    final isar = await Isar.open(
      [
        ExerciseSchema,
        GymSchema,
        WorkoutSplitSchema,
        WorkoutSessionSchema,
        IdMarkSchema,
      ],
      directory: dir.path,
      name: 'bench_ruler',
    );
    final repo = TrackerRepository(isar);
    await seedExercisesIfNeeded(repo);
    await seedSweepFixtures(repo);
    final exercises = (await repo.exercises.getAll()).take(6).toList();
    final workout = WorkoutCubit(repository: repo);
    final settings = SettingsCubit()..setNumberEntry(NumberEntry.keypadRuler);
    final timings = _Timings();

    await tester.pumpWidget(
      RepositoryProvider<TrackerRepository>.value(
        value: repo,
        child: RepositoryScope(
          repository: repo,
          child: MultiBlocProvider(
            providers: [
              BlocProvider<WorkoutCubit>.value(value: workout),
              BlocProvider<SettingsCubit>.value(value: settings),
              BlocProvider<SplitDraftsCubit>(
                create: (_) => SplitDraftsCubit(repository: repo),
                lazy: false,
              ),
            ],
            child: const MyApp(),
          ),
        ),
      ),
    );
    // Past the History offstage prebuild (~1 s after launch).
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    workout.startPlanWorkout(
      title: 'Push',
      exercises: [
        for (final (i, exercise) in exercises.indexed)
          PlanExercise(
            exerciseId: exercise.id,
            name: exercise.title,
            order: i,
            sets: [
              for (var set = 0; set < 5; set++)
                PlannedSet(order: set, minReps: 8, maxReps: 12),
            ],
          ),
      ],
    );
    // A logged set brings the rest clock along.
    workout.logSet(
      exerciseId: exercises.first.id,
      exerciseName: exercises.first.title,
      weight: 100,
      reps: 8,
    );
    pushTo<void>(
      tester.element(find.byType(FeedPage, skipOffstage: false)),
      ExercisePage(exerciseId: exercises.first.id),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    // The second row's weight: each row has a weight and a reps field.
    var weight = find.byType(TextField).at(2);
    await tester.tap(weight);
    await Future<void>.delayed(const Duration(milliseconds: 1000));

    final ruler = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == 'Drag to change the weight',
    );
    expect(ruler, findsOneWidget);
    final centre = tester.getCenter(ruler);

    String typed() => tester.widget<TextField>(weight).controller!.text;

    /// Drags the ruler [dx] px over [ms], a move every ~4 ms like a 240 Hz
    /// touch screen, held still before letting go unless [fling].
    Future<void> drag(double dx, int ms, {bool fling = false}) async {
      final clock = Stopwatch()..start();
      Duration now() => clock.elapsed;
      final gesture = await tester.createGesture();
      await gesture.down(centre, timeStamp: now());
      var at = 0.0;
      while (clock.elapsedMilliseconds < ms) {
        await Future<void>.delayed(const Duration(milliseconds: 4));
        final to = dx * (clock.elapsedMilliseconds / ms).clamp(0.0, 1.0);
        await gesture.moveBy(Offset(to - at, 0), timeStamp: now());
        at = to;
      }
      if (!fling) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await gesture.moveBy(Offset.zero, timeStamp: now());
      }
      await gesture.up(timeStamp: now());
      await Future<void>.delayed(Duration(milliseconds: fling ? 1800 : 250));
    }

    Future<void> measure(_Phase into, Future<void> Function() act) async {
      final from = PlatformDispatcher.instance.frameData.frameNumber + 1;
      await act();
      final to = PlatformDispatcher.instance.frameData.frameNumber;
      // FrameTimings come in batches, up to a second late.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      for (var f = from; f <= to; f++) {
        final t = timings.byFrame[f];
        if (t == null) continue;
        into.ui.add(t.buildDuration.inMicroseconds);
        into.raster.add(t.rasterDuration.inMicroseconds);
      }
    }

    Future<void> pass(String page, Map<String, _Phase> into) async {
      for (final (name, dx, ms, fling) in [
        ('slow drag right to left', -150.0, 1500, false),
        ('slow drag left to right', 150.0, 1500, false),
        ('fast drag right to left', -150.0, 250, false),
        ('fast drag left to right', 150.0, 250, false),
        ('fling right to left', -150.0, 120, true),
        ('fling left to right', 150.0, 120, true),
      ]) {
        await measure(
          into.putIfAbsent('$page, $name', _Phase.new),
          () => drag(dx, ms, fling: fling),
        );
      }
    }

    final phases = <String, _Phase>{};
    Future<void> run(String page) async {
      final before = typed();
      await drag(-150, 400);
      expect(typed(), isNot(before), reason: 'the drag moves the value');
      await drag(150, 400);
      await pass(page, {});
      for (var i = 0; i < _runs; i++) {
        await pass(page, phases);
      }
    }

    await run('exercise');
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    pushTo<void>(
      tester.element(find.byType(ExercisePage)),
      SessionEditPage(
        session: WorkoutSession(
          title: 'Push',
          startTime: DateTime(2026, 1, 5, 18),
          endTime: DateTime(2026, 1, 5, 19),
          sets: [
            for (var i = 0; i < 24; i++)
              WorkoutSet(
                exerciseId: exercises[i ~/ 4].id,
                order: i,
                weight: 80,
                reps: 8,
              ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await tester.tap(find.text('80 kg × 8', findRichText: true).at(1));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    weight = find.byType(TextField).first;
    await tester.tap(weight);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    await run('edit workout');
    phases.forEach((name, phase) => print(phase.line(name)));
    if (_trace) {
      debugProfileBuildsEnabled = true;
      debugProfileLayoutsEnabled = true;
      debugProfilePaintsEnabled = true;
      await binding.traceAction(() async {
        // The recorder keeps a few seconds at most.
        await drag(-150, 600);
        await drag(150, 600);
      }, reportKey: 'timeline');
      debugProfileBuildsEnabled = false;
      debugProfileLayoutsEnabled = false;
      debugProfilePaintsEnabled = false;
    }

    timings.dispose();
    await tester.pumpWidget(const SizedBox());
    await workout.close();
    await settings.close();
    await isar.close(deleteFromDisk: true);
    // As for most people: no screen reader.
  }, semanticsEnabled: false);
}
