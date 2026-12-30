// Frame audit: every page and every animation of the real app, on test mode's
// sample data. Collects how long each frame took, never asserts. Profile mode,
// on an Android device or emulator, run by compare-frame-times.ps1 at the
// repository root (docs/operations/02_frame-times.md). frame_audit_support.dart says what the
// script can ask for: a few areas only, fewer times, or a trace of what builds,
// lays out and paints in an action's heaviest frames.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/superset_layout.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/analytics/widgets/graph_tile.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/graph_chart.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/history/widgets/session_edit_page.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/split_day_editor_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/exercise_page.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

import '../testing/test_fixtures.dart';
import 'calendar_benchmark_support.dart' show dayCells;
import 'frame_audit_support.dart';

final int _runs = auditRuns;

Future<void> main() async {
  final binding = AuditBinding();

  testWidgets(
    'frame audit',
    (tester) async {
      // The real keyboard, not the test one.
      tester.testTextInput.unregister();
      final a = Audit(tester, binding);
      await a.start();
      print('AUDITINFO semantics=${binding.semanticsEnabled}');
      final areas = <String, Future<void> Function(Audit)>{
        'baseline': _baseline,
        'shell': _shell,
        'feed': _feed,
        'history': _history,
        'past workout': _pastWorkout,
        'edit workout': _editWorkout,
        'start': _start,
        'overview': _overview,
        'exercise page': _exercisePage,
        'number entry': _numberEntry,
        'hold': _hold,
        'swap': _swap,
        'superset': _superset,
        'records': _records,
        'splits': _splits,
        'day editor': _dayEditor,
        'superset editor': _supersetEditor,
        'exercises': _exercises,
        'settings': _settings,
        // The control again: whether the device slowed down meanwhile.
        'baseline after': _baseline,
      };
      var visited = false;
      for (final MapEntry(:key, :value) in areas.entries) {
        if (auditAreas.isNotEmpty && !auditAreas.contains(key)) continue;
        // The shell measures the tabs' first open itself.
        if (!visited && !const {'baseline', 'shell'}.contains(key)) {
          visited = true;
          await a.visitTabs();
        }
        a.area = key;
        print('AUDITAREA $key');
        try {
          await value(a);
        } catch (error) {
          a.failures.add('$key: $error');
          print('AUDITFAIL $key: ${'$error'.split('\n').first}');
        }
        await a.reset();
        await a.report();
      }
      print('AUDITEND failures=${a.failures.length}');
    },
    semanticsEnabled: false,
    timeout: const Timeout(Duration(minutes: 100)),
  );
}

/// What the device itself costs: a box sliding over an empty page.
Future<void> _baseline(Audit a) async {
  await a.group('control', _runs, (_) async {
    final entry = OverlayEntry(
      builder: (_) => const ColoredBox(
        color: Colors.white,
        child: Align(alignment: Alignment.topLeft, child: _Slider()),
      ),
    );
    final navigator = a.tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    await a.measure('control: a box sliding on an empty page', () async {
      navigator.overlay!.insert(entry);
    }, settle: 1500);
    entry.remove();
  });
}

class _Slider extends StatefulWidget {
  const _Slider();

  @override
  State<_Slider> createState() => _SliderState();
}

class _SliderState extends State<_Slider> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: Tween(
      begin: Offset.zero,
      end: const Offset(3, 3),
    ).animate(_controller),
    child: const SizedBox.square(
      dimension: 80,
      child: ColoredBox(color: Colors.black),
    ),
  );
}

const _tabs = ['Feed', 'History', 'Workout', 'Splits', 'Exercises'];

Finder _tab(int i) => find.byKey(ValueKey('${_tabs[i].toLowerCase()}-tab'));

Future<void> _shell(Audit a) async {
  await a.group('tabs', _runs, (run) async {
    for (final i in [1, 2, 3, 4, 0]) {
      await a.tap(
        '${run == 0 ? 'first open of' : 'switch to'} the ${_tabs[i]} tab',
        _tab(i),
        settle: 900,
      );
    }
  });
  await a.group('glow', _runs, (_) async {
    final from = a.tester.getCenter(_tab(0));
    final to = a.tester.getCenter(_tab(4));
    await a.measure(
      'tab glow dragged across the bar and let go',
      () => a.finger(from, to - from, 900),
      settle: 900,
    );
    await a.openTab(0);
  });
  for (var i = 0; i < 5; i++) {
    await a.openTab(i);
    await a.measure('${_tabs[i]} tab at rest, 2 s', () async {}, settle: 2000);
  }
  await a.openTab(0);
}

Future<void> _openMenuAndClose(
  Audit a,
  String what,
  Finder button,
  Finder item,
) async {
  await a.tap('$what: open', button, shows: item);
  await a.measure(
    '$what: close',
    () => a.tester.tapAt(Offset(12, a.screen.height * 0.6)),
  );
}

Future<void> _feed(Audit a) async {
  await a.openTab(0);
  await a.group('scroll', _runs, (_) => a.scroll('Feed'));
  await a.group('muscles', _runs, (_) async {
    // By name: this file is also built with a base that has it elsewhere.
    final sides = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => '${widget.runtimeType}' == 'MuscleMap',
      ),
      matching: find.byType(CustomPaint),
    );
    final chest = await a.at(sides) - const Offset(23, 80);
    final lats = await a.at(sides, index: 1) + const Offset(23, -65);
    for (final (name, at) in [
      ('Feed: first muscle picked', lats),
      ('Feed: another muscle picked', chest),
      ('Feed: muscle let go', chest),
    ]) {
      await a.measure(name, () => a.tester.tapAt(at));
    }
  });

  // What is far below the screen is not built, so there is nothing to find.
  Future<void> toEnd() async {
    final page = a.tester.state<ScrollableState>(
      find
          .ancestor(
            of: a.text('Settings').hitTestable(),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    for (var i = 0; i < 3; i++) {
      page.position.jumpTo(page.position.maxScrollExtent);
      await Audit.wait(300);
    }
  }

  Future<void> toGraphs() async {
    await toEnd();
    await a.at(a.text('Add graph'));
  }

  await a.group('graphs', _runs, (_) async {
    await toGraphs();
    // Its range control, right over the tiles.
    for (final range in ['1Y', 'All', '1M', '3M']) {
      await a.tap('Feed graphs: range to $range', a.text(range), settle: 800);
    }
  });
  await a.group('graph page', _runs, (run) async {
    final tiles = find.byType(GraphTile);
    await toGraphs();
    await a.tap('Graph page: open', tiles, shows: a.tip('Graph options'));
    for (final range in ['1Y', 'All', '1M', '3M']) {
      await a.tap('Graph page: range to $range', a.text(range), settle: 800);
    }
    final chart = await a.at(find.byType(GraphChart));
    await a.measure(
      'Graph page: read the chart with a finger',
      () => a.finger(chart - const Offset(130, 0), const Offset(260, 0), 1200),
    );
    await a.quiet(a.text('All'));
    await a.scroll('Graph page');
    await _openMenuAndClose(
      a,
      'Graph page menu',
      a.tip('Graph options'),
      a.text('Edit graph'),
    );
    await a.quiet(a.tip('Graph options'));
    await a.tap(
      'Edit graph sheet: open',
      a.text('Edit graph'),
      shows: a.text('Exercise'),
    );
    await a.tap('Graph exercise picker: open', a.text('Exercise'), settle: 800);
    await a.scroll('Graph exercise picker');
    await a.back('Graph exercise picker: close');
    await a.back('Edit graph sheet: close');
    await a.quiet(a.tip('Graph options'));
    await a.tap(
      'Delete graph sheet: open',
      a.text('Delete graph'),
      shows: a.text('Keep graph'),
    );
    await a.tap('Delete graph sheet: close', a.text('Keep graph'));
    await a.quiet(a.text('3M'));
    await a.back('Graph page: close');
  });
  for (final (index, what) in [(1, '1RM PR'), (4, 'volume')]) {
    await a.group('graph page $what', _runs, (_) async {
      await toGraphs();
      await a.quiet(find.byType(GraphTile), index: index);
      await a.expectShown(a.tip('Graph options'), 'graph page');
      for (final range in ['1Y', 'All', '3M']) {
        await a.tap(
          'Graph page ($what): range to $range',
          a.text(range),
          settle: 800,
        );
      }
      final chart = await a.at(find.byType(GraphChart));
      await a.measure(
        'Graph page ($what): read the chart with a finger',
        () =>
            a.finger(chart - const Offset(130, 0), const Offset(260, 0), 1200),
      );
    });
  }
  await a.group('add graph', _runs, (_) async {
    await toGraphs();
    await a.tap('Add graph sheet: open', a.text('Add graph'));
    await a.back('Add graph sheet: close');
  });
  await a.group('progression', _runs, (_) async {
    await toEnd();
    await a.tap(
      'Progression page: open',
      a.text('Progression'),
      shows: a.text('Workouts'),
      settle: 1000,
    );
    await a.scroll('Progression page');
    await a.back('Progression page: close');
  });
  // The same with a training block: scopes and comparisons.
  a.settings.startTrainingBlock(
    start: DateTime.now().subtract(const Duration(days: 40)),
    name: 'Strength',
  );
  await Audit.wait(1000);
  await a.group('block', _runs, (_) async {
    await toGraphs();
    await a.tap(
      'Feed graphs scope menu: open',
      a.sem('Workouts shown'),
      shows: a.has('Overall'),
    );
    await a.tap('Feed graphs: scope to Overall', a.has('Overall'), last: true);
    await a.quiet(a.sem('Workouts shown'));
    await a.tap(
      'Feed graphs: scope to This block',
      a.has('This block'),
      last: true,
    );
  });
  a.settings.undoTrainingBlock();
}

Future<void> _history(Audit a) async {
  await a.openTab(1);
  final rows = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.text('Push'),
  );
  await a.group('scroll', _runs, (_) => a.scroll('History'));
  await a.group('calendar', _runs, (_) async {
    await a.tap(
      'Calendar sheet: open',
      a.tip('Calendar'),
      shows: find.byType(PageView),
    );
    final pages = await a.at(find.byType(PageView));
    await a.measure(
      'Calendar: swipe to the month before',
      () => a.finger(
        pages - const Offset(100, 0),
        const Offset(220, 0),
        130,
        fling: true,
      ),
    );
    await a.measure(
      'Calendar: drag slowly to the month before',
      () => a.finger(pages - const Offset(120, 0), const Offset(260, 0), 700),
    );
    await a.tap(
      'Calendar: glide back to this month',
      find.byIcon(FLucideIcons.calendarCheck),
      settle: 800,
    );
    await a.measure(
      'Calendar: swipe to the month before',
      () => a.finger(
        pages - const Offset(100, 0),
        const Offset(220, 0),
        130,
        fling: true,
      ),
    );
    await a.tap(
      'Calendar: a day picked, the sheet leaves and the list glides',
      dayCells(),
      settle: 1400,
    );
    await a.quiet(a.tip('Calendar'));
    await a.back('Calendar sheet: close');
  });
  await a.group('search', _runs, (_) async {
    await a.tap(
      'History search: open, keyboard up',
      a.tip('Search'),
      shows: find.text('Cancel'),
      settle: 1100,
    );
    for (final typed in ['b', 'be', 'ben', 'bench']) {
      await a.type('History search: a letter typed', typed);
    }
    await a.scroll('History search results', y: a.screen.height * 0.5);
    final filters = find.byIcon(FLucideIcons.slidersHorizontal);
    if (filters.evaluate().isNotEmpty) {
      await a.tap(
        'History filters sheet: open',
        filters,
        shows: a.text('Filters'),
        settle: 900,
      );
      await a.tap('History filters: a split picked', a.text('Upper Lower'));
      await a.tap('History filters: a split let go', a.text('Upper Lower'));
      final slider = find.byType(RangeSlider);
      await a.at(slider);
      final track = a.tester.getRect(slider.first);
      await a.measure(
        'History filters: a handle dragged on the length histogram',
        () => a.finger(
          track.centerLeft + const Offset(12, 0),
          const Offset(160, 0),
          800,
        ),
      );
      await a.scroll('History filters', reach: 260);
      await a.back('History filters sheet: close');
    } else {
      throw StateError('no filter button');
    }
    await a.tap('History search: close', find.text('Cancel'), settle: 900);
  });
  a.settings.startTrainingBlock(
    start: DateTime.now().subtract(const Duration(days: 12)),
  );
  await Audit.wait(900);
  await a.group('earlier', 1, (_) async {
    await a.tap('History: show earlier workouts', a.sem('Show '), settle: 900);
  });
  a.settings.undoTrainingBlock();
  await Audit.wait(700);
  await a.group('restore strip', _runs, (_) async {
    a.workout.startWorkout();
    a.workout.addExercise(exerciseId: a.id('Bench Press'), name: 'Bench Press');
    a.workout.logSet(
      exerciseId: a.id('Bench Press'),
      exerciseName: 'Bench Press',
      weight: 80,
      reps: 8,
    );
    await a.openTab(2);
    await a.quiet(a.tip('Workout options'));
    await a.tap(
      'Discard workout: back to Start',
      a.text('Discard workout'),
      settle: 1000,
    );
    await a.tap(
      'switch to the History tab with a workout to restore',
      _tab(1),
      shows: a.sem('Restore '),
      settle: 900,
    );
    await a.tap(
      'History: restore a workout, to the Workout tab',
      a.sem('Restore '),
      settle: 1100,
    );
    await a.endWorkout();
    await a.openTab(1);
  });
  expect(rows, findsWidgets);
}

extension on Audit {
  int id(String exercise) => sample.exerciseIds[exercise]!;

  /// Drops the running workout with nothing left to restore.
  Future<void> endWorkout() async {
    if (!workout.state.isInProgress) return;
    for (final set in [...workout.state.sets].reversed) {
      workout.removeSet(set.order);
    }
    await workout.discardWorkout();
    workout.forgetEmptyEnd();
    await Audit.wait(500);
  }

  /// Takes the workouts a scenario saved out of History again, so every run
  /// starts from the same sample.
  Future<void> dropSaved() async {
    await endWorkout();
    final today = DateTime.now().subtract(const Duration(hours: 1));
    for (final session in await repo.sessions.getAll()) {
      if (session.startTime.isAfter(today)) {
        await repo.sessions.delete(session.id);
      }
    }
    await Audit.wait(700);
  }

  BuildContext tabContext(int tab) =>
      HomePageSingleton().navigatorOf!(tab)!.overlay!.context;

  Future<Gym> gym(String name) async =>
      (await repo.gyms.getAll()).firstWhere((gym) => gym.name == name);

  /// The day at [index] of the current split, or of the one whose title
  /// contains [split], started at the gym [at] with the plan Start gives it.
  Future<void> startDay(
    int index, {
    String? split,
    String at = 'Iron Temple',
  }) async {
    await endWorkout();
    final plan = (await repo.splits.getAll()).firstWhere(
      (s) => split == null
          ? s.id == sample.currentSplitId
          : s.title.contains(split),
    );
    workout.startPlanWorkout(
      title: plan.splitDays[index].title,
      splitTitle: plan.title,
      splitId: plan.id,
      splitDayId: plan.splitDays[index].id,
      gym: await gym(at),
      exercises: planOf(plan, index, {
        for (final MapEntry(:key, :value) in sample.exerciseIds.entries)
          value: key,
      }),
    );
    await openTab(2);
  }

  /// Push, [logged] sets of the bench press done.
  Future<void> startPush({int logged = 0, String at = 'Iron Temple'}) async {
    await startDay(0, at: at);
    for (var i = 0; i < logged; i++) {
      workout.logSet(
        exerciseId: id('Bench Press'),
        exerciseName: 'Bench Press',
        weight: 80,
        reps: 8,
        type: i < 2 ? SetType.warmup : SetType.working,
      );
    }
    await Audit.wait(300);
  }

  Future<void> openExercise(String name) async {
    unawaited(pushTo<void>(tabContext(2), ExercisePage(exerciseId: id(name))));
    await Audit.wait(900);
  }
}

Future<void> _pastWorkout(Audit a) async {
  await a.openTab(1);
  await a.group('detail', _runs, (_) async {
    await a.tap(
      'Past workout page: open from History',
      a.text('Push'),
      shows: a.text('Edit'),
      settle: 800,
    );
    await a.scroll('Past workout page');
    await a.tap('Past workout: fold an exercise', a.text('Bench Press'));
    await a.tap('Past workout: unfold an exercise', a.text('Bench Press'));
    await a.back('Past workout page: close');
  });
  await a.group('restore menu', _runs, (_) async {
    await a.startPush(logged: 4);
    await a.workout.endWorkout();
    await Audit.wait(700);
    await a.openTab(1);
    await a.quiet(a.text('Push Pull Legs · Push'));
    await _openMenuAndClose(
      a,
      'Past workout menu',
      a.tip('Workout options'),
      a.text('Restore workout'),
    );
  }, cleanUp: a.dropSaved);
}

Future<void> _editWorkout(Audit a) async {
  await a.openTab(1);
  // The latest one, as anyone fixing a mistake opens.
  final session =
      ((await a.repo.sessions.getAll())
            ..sort((x, y) => y.startTime.compareTo(x.startTime)))
          .firstWhere((s) => s.title == 'Push' && s.sets.length > 10);
  Finder row(int i) => find
      .descendant(
        of: find.byType(SessionEditPage),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.hint == 'Opens the set to edit it',
        ),
      )
      .at(i);
  Future<void> open() async {
    unawaited(
      pushTo<void>(a.tabContext(1), SessionDetailPage(session: session)),
    );
    await Audit.wait(700);
    await a.quiet(a.text('Edit'), settle: 900);
    await a.expectShown(a.text('Edit workout'), 'edit');
  }

  await a.group('page', _runs, (_) async {
    unawaited(
      pushTo<void>(a.tabContext(1), SessionDetailPage(session: session)),
    );
    await Audit.wait(700);
    await a.tap(
      'Edit workout page: open',
      a.text('Edit'),
      shows: a.text('Edit workout'),
      settle: 800,
    );
    await a.scroll('Edit workout page');
    for (final (row, sheet) in const [
      ('Name', 'name'),
      ('Gym', 'gym'),
      ('Started', 'started'),
      ('Ended', 'ended'),
    ]) {
      await a.tap(
        'Edit workout, $sheet sheet: open',
        a.text(row),
        settle: 1000,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await Audit.wait(500);
      await a.back('Edit workout, $sheet sheet: close');
    }
    await _openMenuAndClose(
      a,
      'Edit workout menu',
      a.tip('Workout options'),
      a.text('Delete workout'),
    );
    await a.quiet(a.tip('Workout options'));
    await a.tap(
      'Delete workout sheet: open',
      a.text('Delete workout'),
      shows: a.text('Keep workout'),
    );
    await a.tap('Delete workout sheet: close', a.text('Keep workout'));
    await a.back('Edit workout page: close');
  });
  await a.group('rows', _runs, (_) async {
    await open();
    await a.tap('Edit workout: a set opens', row(1));
    await a.tap('Edit workout: another set opens, the first folds', row(1));
    await a.tap(
      'Edit workout: keypad slides in',
      a.field('edit set weight'),
      shows: a.sem('Close keypad'),
    );
    await a.tap(
      'Edit workout: first change, save bar slides up',
      a.sem('Increase weight'),
      last: true,
      settle: 800,
    );
    await a.tap(
      'Edit workout: a keypad step',
      a.sem('Increase weight'),
      last: true,
      settle: 400,
    );
    await a.tap('Edit workout: keypad slides out', a.sem('Close keypad'));
    await a.tap('Edit workout: rate a set', a.text('8'), last: true);
    await a.tap('Edit workout: set switched to a warm-up', a.sem('Set 1, tap'));
    await a.tap(
      'Edit workout note sheet: open',
      a.sem('Add note'),
      shows: a.text('Show next time'),
      settle: 1000,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(500);
    await a.back('Edit workout note sheet: close');
    await a.tap('Edit workout: Undo', a.text('Undo'));
    await a.quiet(a.text('8'), last: true);
    await a.tap(
      'Edit workout discard sheet: open',
      a.text('Discard'),
      shows: a.text('Keep editing'),
    );
    await a.tap('Edit workout discard sheet: close', a.text('Keep editing'));
  });
  await a.group('sets', _runs, (_) async {
    await open();
    await a.tap('Edit workout: Add set', a.text('Add set'), settle: 900);
    final spot = await a.at(row(1));
    await a.measure(
      'Edit workout: a set swiped open on Delete',
      () => a.finger(spot, const Offset(-150, 0), 180, fling: true),
    );
    await a.measure(
      'Edit workout: a set swiped away',
      () => a.finger(spot, const Offset(-200, 0), 180, fling: true),
      settle: 900,
    );
    await a.tap(
      'Exercise picker (Edit workout): open',
      a.text('Add exercise'),
      settle: 900,
    );
    await a.back('Exercise picker (Edit workout): close');
  });
}

Future<void> _start(Audit a) async {
  await a.endWorkout();
  await a.openTab(2);
  await a.group('start view', _runs, (_) async {
    await a.scroll('Start view');
    for (final day in ['Pull', 'Legs', 'Push']) {
      await a.tap('Start view: another day opens', a.sem('$day,'));
    }
    await a.tap(
      'Train from sheet: open',
      a.sem('Split: '),
      shows: a.text('Train from'),
    );
    await a.back('Train from sheet: close');
    await a.quiet(a.sem('Split: '));
    await a.tap('Start view: another split shown', a.text('Upper Lower'));
    await a.quiet(a.sem('Split: '));
    await a.quiet(a.key('train-from-${a.sample.currentSplitId}'));
    await a.tap('Gym sheet: open', a.sem('Gym: '), shows: a.text('Add gym'));
    await a.tap(
      'Gym sheet: Add a gym, keyboard up',
      a.text('Add gym'),
      settle: 1100,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(500);
    while (!a.shows(a.sem('Split: '))) {
      await a.back('Gym sheet: close');
    }
    await a.tap(
      'Start a workout: the overview comes in',
      a.has('Start P').last,
      settle: 1100,
    );
    await a.tap(
      'Finish with nothing logged: back to Start, the notice in',
      a.text('Finish'),
      settle: 1000,
    );
    await a.tap('Notice: Undo', a.text('Undo'), settle: 900);
    await a.quiet(a.text('Finish'), settle: 900);
    final notice = await a.at(a.text('Undo'));
    await a.measure(
      'Notice swiped away',
      () => a.finger(
        notice - const Offset(160, 0),
        const Offset(240, 0),
        160,
        fling: true,
      ),
      settle: 800,
    );
  }, cleanUp: a.endWorkout);
}

Future<void> _overview(Audit a) async {
  final options = a.tip('Workout options');
  await a.group('overview', _runs, (_) async {
    await a.startPush(logged: 6);
    await a.scroll('Workout overview');
    await a.measure('Workout overview at rest, 3 s', () async {}, settle: 3000);
    await _openMenuAndClose(
      a,
      'Workout menu',
      options,
      a.text('Discard workout'),
    );
    await a.tap(
      'Workout gym sheet: open',
      a.sem('Gym: '),
      shows: a.text('Add gym'),
    );
    await a.tap(
      'Workout: gym changed, last times convert',
      a.text('Hotel gym'),
      settle: 900,
    );
    final last = await a.at(a.text('Triceps Pushdown'));
    await a.measure(
      'Workout overview: an exercise held and moved up two',
      () => a.finger(last, const Offset(0, -150), 700, hold: 550, linger: 200),
      settle: 800,
    );
    await a.measure(
      'Workout overview: an exercise swiped open on Delete',
      () => a.finger(last, const Offset(-150, 0), 180, fling: true),
    );
    await a.measure(
      'Workout overview: an exercise swiped again, the sheet asks',
      () => a.finger(last, const Offset(-200, 0), 180, fling: true),
      settle: 900,
    );
    await a.tap(
      'Workout overview: the exercise removed, its row closes',
      a.text('Remove exercise'),
      settle: 900,
    );
    await a.tap(
      'Finish sheet: open',
      a.text('Finish'),
      shows: a.text('Finish workout'),
    );
    await a.tap('Finish sheet: close', a.text('Keep going'));
    await a.quiet(a.text('Finish'));
    await a.tap(
      'Save workout: back to Start',
      a.text('Finish workout'),
      last: true,
      settle: 1500,
    );
  }, cleanUp: a.dropSaved);
  await a.group('free workout', _runs, (_) async {
    await a.openTab(2);
    a.workout.startWorkout(gym: await a.gym('Iron Temple'));
    await Audit.wait(700);
    await a.tap(
      'Exercise picker: open',
      a.text('Add exercise'),
      settle: 900,
      last: true,
    );
    await a.scroll('Exercise picker');
    if (a.shows(a.text('Chest'))) {
      await a.tap('Exercise picker: a muscle group picked', a.text('Chest'));
      await a.tap('Exercise picker: every muscle group again', a.text('All'));
    }
    final search = await a.at(find.byType(EditableText));
    await a.measure(
      'Exercise picker: search focused, keyboard up',
      () => a.tester.tapAt(search),
      settle: 1000,
    );
    for (final typed in ['b', 'be', 'ben', 'bench']) {
      await a.type('Exercise picker: a letter typed', typed);
    }
    await a.tap(
      'Exercise picked: its page opens',
      a.text('Bench Press'),
      settle: 1100,
    );
  }, cleanUp: a.endWorkout);
}

Future<void> _exercisePage(Audit a) async {
  final weight = a.field('set weight');
  await a.group('page', _runs, (_) async {
    await a.startPush(logged: 2);
    await a.tap(
      'Exercise page: open',
      a.has('Continue Bench Press'),
      shows: weight,
      settle: 1000,
    );
    await a.scroll('Exercise page', reach: 260);
    await a.measure('Exercise page at rest, 3 s', () async {}, settle: 3000);
    await a.tap(
      'Exercise page: another set opens, the first folds',
      a.text('×'),
      index: 4,
    );
    await a.tap(
      'Exercise page: the set before opens again',
      a.text('×'),
      index: 2,
    );
    await a.tap('Exercise page: rate a set', a.text('8'), last: true);
    await a.tap(
      'Exercise page: log a set from the dock, the next opens',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    await a.tap(
      'Exercise page: switch a set to a warm-up',
      a.sem('Set 2, tap'),
    );
    await a.tap(
      'Exercise page: switch it back',
      a.sem('Warm-up set, tap'),
      last: true,
    );
    await a.tap(
      'Set note sheet: open, keyboard up',
      a.sem('Add note'),
      last: true,
      shows: a.text('Show next time'),
      settle: 1100,
    );
    await a.measure('Set note sheet: keyboard down', () async {
      FocusManager.instance.primaryFocus?.unfocus();
    }, settle: 800);
    await a.back('Set note sheet: close');
    await a.tap('Exercise page: Add set', a.text('Add set'), settle: 900);
    final spot = await a.at(a.text('×'), last: true);
    await a.measure(
      'Exercise page: a set swiped open on Delete',
      () => a.finger(spot, const Offset(-150, 0), 180, fling: true),
    );
    await a.measure(
      'Exercise page: a set swiped away',
      () => a.finger(spot, const Offset(-200, 0), 180, fling: true),
      settle: 900,
    );
    await _openMenuAndClose(
      a,
      'Exercise menu',
      a.tip('Exercise options'),
      a.text('Remove from workout'),
    );
    await a.quiet(a.tip('Exercise options'));
    await a.tap(
      'Remove exercise sheet: open',
      a.text('Remove from workout'),
      shows: a.text('Keep exercise'),
    );
    await a.tap('Remove exercise sheet: close', a.text('Keep exercise'));
    await a.back('Exercise page: close', settle: 800);
  }, cleanUp: a.endWorkout);
  await a.group('next', _runs, (_) async {
    await a.startPush(logged: 5);
    await a.openExercise('Bench Press');
    await a.tap(
      'Exercise page: the last set logged, the dock turns to Next',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    await a.tap(
      'Exercise page: Next slides in the next exercise',
      a.has('Next: '),
      settle: 1000,
    );
  }, cleanUp: a.endWorkout);
  a.settings.setRestClock(RestClock.timer);
  a.settings.setDefaultRest(15);
  await a.group('rest timer', math.min(_runs, 3), (_) async {
    await a.startPush(logged: 2);
    await a.openExercise('Bench Press');
    await a.tap(
      'Rest timer: a set logged, the timer comes in',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    await a.measure(
      'Rest timer: counting down, 4 s',
      () async {},
      settle: 4000,
    );
    await Audit.wait(8000);
    await a.measure('Rest timer: runs out', () async {}, settle: 4000);
  }, cleanUp: a.endWorkout);
  a.settings.setRestClock(RestClock.stopwatch);
}

Future<void> _numberEntry(Audit a) async {
  final weight = a.field('set weight');
  for (final (entry, name) in const [
    (NumberEntry.keypadSteppers, 'Keypad with steppers'),
    (NumberEntry.keypadRuler, 'Keypad with ruler'),
  ]) {
    a.settings.setNumberEntry(entry);
    await a.group(name, _runs, (_) async {
      await a.startPush(logged: 2);
      await a.openExercise('Bench Press');
      await a.tap('$name: slides in', weight, index: 2, settle: 800);
      if (entry == NumberEntry.keypadSteppers) {
        final plus = await a.at(a.sem('Increase weight'), last: true);
        final minus = await a.at(a.sem('Decrease weight'), last: true);
        await a.measure('$name: a step', () => a.tester.tapAt(plus));
        await a.measure(
          '$name: + held, steps repeat',
          () => a.finger(plus, Offset.zero, 0, hold: 1500),
        );
        final handle = Offset.lerp(plus, minus, 0.5)!;
        await a.measure('$name: the handle dragged up and down', () async {
          await a.finger(handle, const Offset(0, -120), 600);
          await a.finger(handle, const Offset(0, 120), 600);
        });
      } else {
        final ruler = await a.at(a.sem('Drag to change the weight'));
        await a.measure('$name: the ruler dragged', () async {
          await a.finger(ruler, const Offset(-150, 0), 700);
          await a.finger(ruler, const Offset(150, 0), 700);
        });
        await a.measure(
          '$name: the ruler flung',
          () => a.finger(ruler, const Offset(-150, 0), 120, fling: true),
          settle: 1700,
        );
      }
      await a.tap('$name: a digit typed', a.text('8'), last: true, settle: 400);
      await a.tap('$name: Next, to the reps', a.text('Next'), last: true);
      await a.tap(
        '$name: Log, it stays up and moves to the next set',
        a.has('Log '),
        last: true,
        settle: 900,
      );
      final panel = await a.at(a.text('5'), last: true);
      await a.measure(
        '$name: dragged a little and let go, settles back',
        () => a.finger(panel, const Offset(0, 60), 300),
      );
      await a.measure(
        '$name: flicked down',
        () => a.finger(panel, const Offset(0, 160), 120, fling: true),
        settle: 800,
      );
      await a.quiet(weight, index: 3, settle: 800);
      await a.measure(
        '$name: slides out',
        () async => FocusManager.instance.primaryFocus?.unfocus(),
      );
    }, cleanUp: a.endWorkout);
  }
  a.settings.setNumberEntry(NumberEntry.phoneKeyboard);
  await a.group('phone keyboard', _runs, (_) async {
    await a.startPush(logged: 2);
    await a.openExercise('Bench Press');
    await a.tap(
      'Phone keyboard: comes in with its bar',
      weight,
      index: 2,
      settle: 1100,
    );
    await a.measure(
      'Phone keyboard: leaves',
      () async => FocusManager.instance.primaryFocus?.unfocus(),
      settle: 900,
    );
    await a.tap(
      'Phone keyboard: + beside the open set',
      a.sem('Increase weight'),
      settle: 400,
    );
  }, cleanUp: a.endWorkout);
  a.settings.setNumberEntry(NumberEntry.keypadSteppers);
}

Future<void> _hold(Audit a) async {
  final plank = (await a.repo.exercises.getAll()).firstWhere(
    (Exercise exercise) => exercise.title == 'Plank',
  );
  await a.group('hold', _runs, (_) async {
    await a.endWorkout();
    a.workout.startPlanWorkout(
      title: 'Core',
      exercises: [
        PlanExercise(
          exerciseId: plank.id,
          name: plank.title,
          sets: [
            for (var i = 0; i < 3; i++)
              PlannedSet(order: i, minReps: 6, maxReps: 6),
          ],
        ),
      ],
    );
    await a.openTab(2);
    unawaited(
      pushTo<void>(a.tabContext(2), ExercisePage(exerciseId: plank.id)),
    );
    await Audit.wait(900);
    await a.tap('Hold: a 5 second step', a.sem('Increase time'), settle: 400);
    await a.tap(
      'Hold: Add weight, the keypad comes in',
      a.field('set weight'),
      settle: 800,
    );
    await a.measure(
      'Hold: the keypad leaves',
      () async => FocusManager.instance.primaryFocus?.unfocus(),
    );
    await a.tap(
      'Hold: Start hold, the clock grows over the row',
      a.text('Start hold'),
      settle: 900,
    );
    if (!a.shows(a.text('Leave full screen')) &&
        find.byIcon(FLucideIcons.maximize2).evaluate().isNotEmpty) {
      await a.tap(
        'Hold: the clock fills the screen',
        find.byIcon(FLucideIcons.maximize2),
        settle: 800,
      );
    }
    await a.measure(
      'Hold: full screen, counting through its target, 7 s',
      () async {},
      settle: 7000,
    );
    await a.tap(
      'Hold: the clock shrinks back',
      find.byIcon(FLucideIcons.minimize2),
      settle: 800,
    );
    await a.measure(
      'Hold: counting on its row, 2 s',
      () async {},
      settle: 2000,
    );
    await a.tap('Hold: Stop', a.text('Stop'), settle: 900);
    await a.tap('Hold: Log', a.has('Log '), last: true, settle: 900);
  }, cleanUp: a.endWorkout);
}

Future<void> _swap(Audit a) async {
  await a.group('swap', _runs, (_) async {
    await a.startPush();
    await a.openExercise('Triceps Pushdown');
    await _openMenuAndClose(
      a,
      'Swap menu',
      a.tip('Swap exercise'),
      a.text('Swap for this workout'),
    );
    await a.quiet(a.tip('Swap exercise'));
    await a.tap(
      'Choose exercise page: open',
      a.text('Swap for this workout'),
      shows: a.has('Browse all'),
      settle: 1000,
    );
    await a.scroll('Choose exercise page');
    await a.tap(
      'Choose exercise page: another one picked',
      a.text('Skull Crusher'),
    );
    await a.tap(
      'Swapped: its page slides in',
      a.has('Use '),
      last: true,
      settle: 1000,
    );
  }, cleanUp: a.endWorkout);
  await a.group('another gym', _runs, (_) async {
    await a.startPush(at: 'Hotel gym');
    await a.openExercise('Triceps Pushdown');
    await a.scroll('Exercise page with the gym conversion card', reach: 260);
    await a.tap(
      'Machine setup sheet: open, keyboard up',
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.label?.contains(' at Hotel gym') ?? false) &&
            (w.properties.label!.startsWith('Add how') ||
                w.properties.label!.startsWith('Setup')),
      ),
      settle: 1100,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(500);
    await a.back('Machine setup sheet: close');
  }, cleanUp: a.endWorkout);
  await a.group('movements', _runs, (_) async {
    await a.startDay(2, split: 'by movement');
    await a.tap(
      'Movement row: its exercises open',
      a.has('Choose '),
      last: true,
      settle: 900,
    );
    await a.tap(
      'Movement: Use, the exercise slides in',
      a.has('Use '),
      last: true,
      settle: 1000,
    );
  }, cleanUp: a.endWorkout);
}

/// A superset: two exercises on one page, logged in turns, as a list and as
/// tabs.
Future<void> _superset(Audit a) async {
  final weight = a.field('set weight');
  await a.group('list', _runs, (_) async {
    await a.startDay(1);
    final card = await a.at(a.text('Dumbbell Curl'));
    await a.measure(
      'Workout overview: a superset held and moved to the top',
      () => a.finger(card, const Offset(0, -150), 700, hold: 550, linger: 200),
      settle: 900,
    );
    await a.tap(
      'Superset page (list): open',
      a.text('Lat Pulldown'),
      shows: a.text('Superset'),
      settle: 1000,
    );
    await a.scroll('Superset page (list)', reach: 260);
    await a.tap(
      'Superset (list): a set logged, on to the other exercise',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    await a.tap(
      'Superset (list): the round done, the rest clock comes in',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    // Only the open set has its fields here.
    await a.quiet(weight, settle: 800);
    await a.quiet(a.text('Next'), last: true);
    await a.tap(
      'Superset (list): Log on the keypad, it moves to the other exercise',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(700);
    await _openMenuAndClose(
      a,
      'Superset menu',
      a.tip('Exercise options'),
      a.text('Do separately today'),
    );
    await a.quiet(a.tip('Exercise options'));
    await a.tap(
      'Superset (list): Add a round',
      a.text('Add round'),
      settle: 900,
    );
    await a.quiet(a.tip('Exercise options'));
    await a.tap(
      'Superset: Do separately today, one exercise is left on the page',
      a.text('Do separately today'),
      settle: 900,
    );
  }, cleanUp: a.endWorkout);
  a.settings.setSupersetLayout(SupersetLayout.tabs);
  await a.group('tabs', _runs, (_) async {
    await a.startDay(1);
    await a.tap(
      'Superset page (tabs): open',
      a.text('Lat Pulldown'),
      shows: a.text('Superset'),
      settle: 1000,
    );
    await a.tap(
      'Superset (tabs): the other exercise tapped',
      a.has('B\u2002'),
      settle: 800,
    );
    final tab = await a.at(a.has('B\u2002'));
    await a.measure(
      'Superset (tabs): the switch dragged back',
      () => a.finger(tab, Offset(-a.screen.width / 2 + 16, 0), 500),
      settle: 800,
    );
    await a.tap(
      'Superset (tabs): a set logged, the tabs slide over',
      a.has('Log '),
      last: true,
      settle: 900,
    );
    await a.tap(
      'Superset (tabs): the round done, back to the first tab',
      a.has('Log '),
      last: true,
      settle: 900,
    );
  }, cleanUp: a.endWorkout);
  a.settings.setSupersetLayout(SupersetLayout.list);
}

/// Personal records, from the set that beats the best one to every page that
/// shows it afterwards.
Future<void> _records(Audit a) async {
  final weight = a.field('set weight');
  Future<void> key(String label) =>
      a.quiet(a.text(label), last: true, settle: 250);
  await a.group('PR', _runs, (_) async {
    await a.startPush(logged: 2);
    await a.openExercise('Bench Press');
    await a.quiet(weight, index: 2, settle: 800);
    await key('1');
    await key('1');
    await a.tap(
      'PR: the digit that beats the best, "over your best" comes in',
      a.text('0'),
      last: true,
    );
    await key('Next');
    await a.tap(
      'PR: logged on the keypad, its row fills',
      a.has('Log '),
      last: true,
      settle: 1100,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(700);
    await a.quiet(weight, index: 3, settle: 800);
    await key('1');
    await key('1');
    await key('5');
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(700);
    await a.tap(
      'PR: a heavier one logged from the dock, one row drains as the other '
      'fills',
      a.has('Log '),
      last: true,
      settle: 1100,
    );
    await a.back('PR: back to the overview', settle: 900);
    await a.tap(
      'Finish sheet with a PR: open',
      a.text('Finish'),
      shows: a.text('Finish workout'),
      settle: 900,
    );
    await a.tap(
      'Save workout with a PR: back to Start',
      a.text('Finish workout'),
      last: true,
      settle: 1500,
    );
    await a.openTab(1);
    await a.tap(
      'Past workout page with a PR: open',
      a.text('Push Pull Legs · Push'),
      shows: a.text('Edit'),
      settle: 900,
    );
    await a.tap(
      'Past workout with a PR: fold the exercise',
      a.text('Bench Press'),
    );
    await a.tap(
      'Past workout with a PR: unfold the exercise',
      a.text('Bench Press'),
    );
    await a.quiet(a.text('Edit'), settle: 900);
    await a.tap(
      'Edit workout: the PR set turned into a warm-up, the mark moves',
      a.sem('Set 2, tap'),
      settle: 900,
    );
  }, cleanUp: a.dropSaved);
}

Future<void> _splits(Audit a) async {
  await a.openTab(3);
  final menu = a.tip('Split options');
  await a.group('page', _runs, (_) => a.scroll('Splits'));
  await a.group('menu', _runs, (_) async {
    await _openMenuAndClose(a, 'Split menu', menu, a.text('Duplicate'));
    await a.quiet(menu);
    await a.tap(
      'Split renamed in place: the field, keyboard up',
      a.text('Rename'),
      settle: 1200,
    );
    await a.tap(
      'Split renamed in place: Done',
      a.tip('Done renaming'),
      settle: 900,
    );
    await a.quiet(menu);
    await a.tap(
      'Share split sheet: open',
      a.text('Share'),
      shows: a.text('Show QR code'),
      settle: 800,
    );
    await a.tap('Split QR page: open', a.text('Show QR code'), settle: 1000);
    await a.back('Split QR page: close');
    await a.quiet(menu, index: 1);
    await a.tap(
      'Splits: Make current, the splits slide',
      a.text('Make current'),
      settle: 1000,
    );
    await a.quiet(menu, index: 1);
    await a.quiet(a.text('Make current'), settle: 900);
    await a.quiet(menu);
    await a.tap(
      'Delete split sheet: open',
      a.text('Delete'),
      last: true,
      shows: a.text('Keep split'),
    );
    await a.tap('Delete split sheet: close', a.text('Keep split'));
  });
  await a.group('duplicate', _runs, (_) async {
    final before = {for (final s in await a.repo.splits.getAll()) s.id};
    await a.quiet(menu);
    await a.tap(
      'Splits: Duplicate, a split comes in',
      a.text('Duplicate'),
      settle: 1000,
    );
    for (final s in await a.repo.splits.getAll()) {
      if (!before.contains(s.id)) await a.repo.splits.delete(s.id);
    }
    await Audit.wait(500);
  });
  await a.group('new', _runs, (_) async {
    await a.tap(
      'New split sheet: open, keyboard up',
      a.text('New'),
      shows: a.text('Create split'),
      settle: 1200,
    );
    await a.tap(
      'New split sheet: the templates unfold',
      a.text('Start from template'),
      shows: a.text('Bro Split'),
    );
    await a.tap('New split sheet: a template chosen', a.text('Bro Split'));
    FocusManager.instance.primaryFocus?.unfocus();
    await Audit.wait(500);
    await a.back('New split sheet: close');
  });
  await a.group('import', _runs, (_) async {
    await a.measure('Import split page: open', () async {
      unawaited(
        pushTo<void>(
          a.tabContext(3),
          const ImportSplitPage(bundle: sharedSplitFixture),
        ),
      );
    }, settle: 900);
    await a.scroll('Import split page', reach: 260);
    await a.back('Import split page: close');
  });
  await a.group('days', _runs, (_) async {
    final legs = await a.at(a.text('Legs'));
    final hover = await a.tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: Offset.zero);
    await a.measure(
      'Split day peek card (mouse hover): in',
      () => hover.moveTo(legs),
      settle: 1000,
    );
    await a.measure(
      'Split day peek card (mouse hover): out',
      () => hover.moveTo(Offset.zero),
    );
    await hover.removePointer();
    await a.measure(
      'Splits: a day held and moved up one, unsaved strip in',
      () => a.finger(legs, const Offset(0, -62), 500, hold: 500, linger: 200),
      settle: 900,
    );
    await a.tap(
      'Review changes sheet: open',
      a.text('Review'),
      shows: a.has('Save '),
      settle: 800,
    );
    await a.back('Review changes sheet: close');
    await a.tap(
      'Splits: Undo, the strip leaves',
      find.byIcon(FLucideIcons.undo2),
      settle: 900,
    );
    final spot = await a.at(a.text('Legs'));
    await a.measure(
      'Splits: a day swiped open on Delete',
      () => a.finger(spot, const Offset(-150, 0), 180, fling: true),
    );
    await a.measure(
      'Splits: a day swiped away',
      () => a.finger(spot, const Offset(-200, 0), 180, fling: true),
      settle: 900,
    );
    await a.tap(
      'Splits: a removed day restored',
      a.text('Restore'),
      settle: 900,
    );
  });
}

Future<void> _dayEditor(Audit a) async {
  await a.openTab(3);
  Future<void> open() async {
    unawaited(
      pushTo<void>(
        a.tabContext(3),
        SplitDayEditorPage(splitId: a.sample.currentSplitId, dayIndex: 0),
      ),
    );
    await Audit.wait(900);
  }

  await a.group('page', _runs, (_) async {
    await a.tap(
      'Split day editor: open',
      a.text('Push'),
      shows: a.tip('Day options'),
      settle: 900,
    );
    await a.scroll('Split day editor');
    await _openMenuAndClose(
      a,
      'Split day menu',
      a.tip('Day options'),
      a.text('Delete day'),
    );
    final name = await a.at(find.byType(EditableText));
    await a.measure(
      'Split day editor: name focused, keyboard up',
      () => a.tester.tapAt(name),
      settle: 1000,
    );
    await a.measure('Split day editor: keyboard down', () async {
      FocusManager.instance.primaryFocus?.unfocus();
    }, settle: 800);
    await a.back('Split day editor: close');
  });
  await a.group('sets', _runs, (_) async {
    await open();
    await a.tap(
      'Split day editor: Add set, save bar slides up',
      a.sem('Add set'),
      settle: 900,
    );
    await a.tap(
      'Set target sheet: open',
      a.sem('Set 3,'),
      shows: a.text('Done'),
      settle: 900,
    );
    final fields = find.byType(EditableText);
    if (fields.hitTestable().evaluate().isNotEmpty) {
      await a.tap('Set target sheet: keypad slides in', fields, settle: 800);
      await a.measure('Set target sheet: keypad slides out', () async {
        FocusManager.instance.primaryFocus?.unfocus();
      }, settle: 700);
    }
    await a.back('Set target sheet: close');
    final set = await a.at(a.sem('Set 2,'));
    await a.measure(
      'Split day editor: a set held, dragged and dropped',
      () => a.finger(set, const Offset(90, 0), 600, hold: 500, linger: 250),
      settle: 900,
    );
    final bin = await a.at(a.sem('Add set'));
    final from = await a.at(a.sem('Set 2,'));
    await a.measure(
      'Split day editor: a set dragged onto the bin',
      () => a.finger(from, bin - from, 600, hold: 500, linger: 250),
      settle: 900,
    );
  });
  await a.group('exercises', _runs, (_) async {
    await open();
    final grip = await a.at(a.text('Overhead Press'));
    await a.measure(
      'Split day editor: an exercise held and moved down one',
      () => a.finger(grip, const Offset(0, 130), 700, hold: 550, linger: 250),
      settle: 900,
    );
    final spot = await a.at(a.text('Overhead Press'));
    await a.measure(
      'Split day editor: an exercise swiped open on Delete',
      () => a.finger(spot, const Offset(-150, 0), 180, fling: true),
    );
    await a.measure(
      'Split day editor: an exercise swiped away',
      () => a.finger(spot, const Offset(-200, 0), 180, fling: true),
      settle: 900,
    );
    await a.tap(
      'Split day editor: a removed exercise restored',
      a.text('Restore'),
      settle: 900,
    );
    await a.tap('Movement picker: open', a.text('Movement'), settle: 900);
    await a.scroll('Movement picker');
    await a.tap('Movement picker: one ticked', a.sem('Squat'));
    await a.back('Movement picker: close');
  });
  a.settings.setRestClock(RestClock.timer);
  await a.group('rest', _runs, (_) async {
    await open();
    await a.tap(
      'Rest sheet: open',
      a.sem('Rest '),
      shows: a.text('Done'),
      settle: 800,
    );
    await a.back('Rest sheet: close');
  });
  a.settings.setRestClock(RestClock.stopwatch);
}

Future<void> _supersetEditor(Audit a) async {
  await a.openTab(3);
  a.settings.setRestClock(RestClock.timer);
  await a.group('make', _runs, (_) async {
    unawaited(
      pushTo<void>(
        a.tabContext(3),
        SplitDayEditorPage(splitId: a.sample.currentSplitId, dayIndex: 0),
      ),
    );
    await Audit.wait(900);
    final first = await a.at(a.text('Incline Bench Press'));
    await a.tester.tapAt(Offset(a.screen.width - 40, first.dy));
    await Audit.wait(650);
    await a.quiet(a.text('Superset with Triceps Pushdown'));
    await a.expectShown(a.text('Superset'), 'the menu');
    await a.tap(
      'Superset rest sheet: open',
      a.sem('Superset rest'),
      shows: a.text('Done'),
      settle: 800,
    );
    await a.back('Superset rest sheet: close');
    final card = await a.at(a.text('Triceps Pushdown'));
    await a.measure(
      'Split day editor: a superset held and moved up one',
      () => a.finger(card, const Offset(0, -190), 700, hold: 550, linger: 250),
      settle: 900,
    );
    final options = a.tip('Exercise options');
    await a.at(a.text('Triceps Pushdown'));
    await _openMenuAndClose(
      a,
      'Split day editor, exercise menu',
      options,
      a.has('Remove '),
    );
    // The menu of the superset's last exercise.
    final row = a.tester.getCenter(a.text('Triceps Pushdown').hitTestable());
    await a.tester.tapAt(Offset(a.screen.width - 40, row.dy));
    await Audit.wait(650);
    await a.tap(
      'Split day editor: taken out of the superset, the card splits',
      a.text('Take out of superset'),
      settle: 900,
    );
    await a.quiet(options);
    await a.tap(
      'Split day editor: Superset with, from the menu',
      a.has('Superset with '),
      settle: 900,
    );
  });
  a.settings.setRestClock(RestClock.stopwatch);
}

Future<void> _exercises(Audit a) async {
  await a.openTab(4);
  const views = ['Movement', 'Equipment', 'Recent', 'Muscle'];
  await a.group('views', _runs, (_) async {
    for (final view in views) {
      await a.tap('Exercises: to the $view view', a.text(view));
    }
  });
  for (final view in views) {
    await a.group('tab $view', _runs, (_) async {
      await a.quiet(a.text(view));
      await a.scroll('Exercises ($view)');
    });
  }
  await a.group('group page', _runs, (_) async {
    await a.tap(
      'Exercise group page: open',
      a.key('exercise-group-muscle-chest'),
      settle: 900,
    );
    await a.scroll('Exercise group page');
    await a.back('Exercise group page: close');
  });
  await a.group('movement page', _runs, (_) async {
    await a.quiet(a.text('Movement'));
    await a.tap(
      'Movement page: open',
      a.sem('Chest press,'),
      shows: a.has('Works '),
      settle: 900,
    );
    await a.back('Movement page: close');
  });
  await a.quiet(a.text('Muscle'));
  await a.group('search', _runs, (_) async {
    final search = await a.at(find.byType(EditableText));
    await a.measure(
      'Exercises search: focused, keyboard up',
      () => a.tester.tapAt(search),
      settle: 1000,
    );
    for (final typed in ['p', 'pr', 'pre', 'press']) {
      await a.type('Exercises search: a letter typed', typed);
    }
    await a.type(
      'Exercises search: cleared, the hub comes back',
      '',
      settle: 650,
    );
  });
  for (final name in ['Bench Press', 'Triceps Pushdown']) {
    final what = name == 'Bench Press'
        ? 'Exercise profile'
        : 'Exercise profile with Across gyms';
    await a.group(what, _runs, (_) async {
      await a.quiet(a.text('Recent'));
      await a.tap(
        '$what: open',
        a.text(name),
        shows: a.text('Edit'),
        settle: 1100,
      );
      await a.scroll(what);
      if (name == 'Bench Press') {
        await a.tap('Edit exercise page: open', a.text('Edit'), settle: 900);
        await a.scroll('Edit exercise page');
        await a.back('Edit exercise page: close');
        await a.at(a.text('PRs'));
        final more = a.has(' more');
        if (more.evaluate().isNotEmpty) {
          await a.tap('Exercise profile: every PR shown', more, last: true);
        }
      }
      await a.back('$what: close');
    });
  }
  await a.group('new exercise', _runs, (_) async {
    await a.tap('New exercise page: open', a.text('New'), settle: 900);
    await a.scroll('New exercise page');
    await a.tap('New exercise: movement row open', a.text('Movement'));
    await a.tap('New exercise: muscle row open', a.text('Primary muscles'));
    await a.tap('New exercise: muscle row closed', a.text('Primary muscles'));
    await a.back('New exercise page: close');
  });
}

Future<void> _settings(Audit a) async {
  await a.openTab(0);
  await a.group('hub', _runs, (_) async {
    await a.tap(
      'Settings page: open',
      a.text('Settings'),
      shows: a.text('Weight unit'),
      settle: 900,
    );
    await a.scroll('Settings page');
    await a.tap('Settings: weight unit to lb', a.text('lb'), settle: 800);
    a.settings.setUnit(WeightUnit.kilograms);
    await Audit.wait(500);
    await a.tap('Settings: theme to Dark', a.text('Dark'), settle: 900);
    await a.tap('Settings: theme to Light', a.text('Light'), settle: 900);
    a.settings.setTheme(AppTheme.system);
    await Audit.wait(500);
    await a.tap(
      'Rep target sheet: open',
      a.text('New exercises start at'),
      shows: a.text('Done'),
      settle: 800,
    );
    await a.back('Rep target sheet: close');
    await a.back('Settings page: close');
  });
  Future<void> page(String title, String row, Future<void> Function() body) =>
      a.group(title, _runs, (_) async {
        await a.quiet(a.text('Settings'), settle: 900);
        await a.tap('$title page: open', a.text(row), settle: 900);
        await body();
        await a.back('$title page: close');
      });
  await page('Logging sets', 'Logging sets', () async {
    await a.scroll('Logging sets page', reach: 260);
    await a.at(a.text('Number entry'));
    for (final entry in ['Ruler', 'Phone', 'Steppers']) {
      await a.tap(
        'Logging sets: number entry to $entry, the preview crossfades',
        a.text(entry),
      );
    }
    await a.tap('Logging sets: a switch', find.byType(FSwitch));
    await a.tap('Logging sets: a switch', find.byType(FSwitch));
    await a.tap('Logging sets: supersets to Tabs', a.text('Tabs'));
    await a.tap('Logging sets: supersets to List', a.text('List'));
  });
  await page('Rest settings', 'Rest', () async {
    await a.tap(
      'Rest settings: to Timer, the default rest grows in',
      a.text('Timer'),
      settle: 800,
    );
    await a.measure(
      'Rest settings: the timer running, 3 s',
      () async {},
      settle: 3000,
    );
    await a.tap(
      'Rest settings: to Stopwatch, it leaves',
      a.text('Stopwatch'),
      settle: 800,
    );
  });
  await page('Backup and export', 'Backup and export', () async {});
  await page('Gyms', 'Home gym', () async {
    await a.tap('Edit gym sheet: open', a.text('Hotel gym'), settle: 900);
    final name = await a.at(find.byType(EditableText));
    await a.measure(
      'Edit gym sheet: keyboard up',
      () => a.tester.tapAt(name),
      settle: 1000,
    );
    await a.measure('Edit gym sheet: keyboard down', () async {
      FocusManager.instance.primaryFocus?.unfocus();
    }, settle: 800);
    await a.back('Edit gym sheet: close');
  });
  a.settings.startTrainingBlock(
    start: DateTime.now().subtract(const Duration(days: 40)),
    name: 'Strength',
  );
  await page('Training block', 'Training block', () async {
    await a.tap(
      'New block sheet: open',
      a.text('Start new block'),
      last: true,
      shows: a.text('Starting weights'),
      settle: 900,
    );
    await a.tap('Date picker: open', a.text('Starts'), settle: 1000);
    await a.back('Date picker: close');
    await a.back('New block sheet: close');
  });
  a.settings.undoTrainingBlock();
  expect(a.settings.state.graphRange, isA<GraphTimeframe>());
}
