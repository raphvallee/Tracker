// The harness of frame_audit_device_test.dart: the real app on test mode's
// sample data, driven by real pointer events, every frame an action causes
// recorded under a name.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
// ignore_for_file: invalid_use_of_protected_member

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/sample_data.dart';
import 'package:tracker/data/services/test_mode.dart';
import 'package:tracker/main.dart';
import 'package:tracker/routing/app_session.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// What to run, read on the device so one build does every run: `adb push` a
/// JSON object to [_configPath] with `areas` and `trace` (lists) and `runs`.
/// Without it, everything runs five times and nothing is traced.
const String _configPath = '/data/local/tmp/frame_audit.json';
final Map<String, dynamic> _config = () {
  final file = File(_configPath);
  return file.existsSync()
      ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic>
      : const <String, dynamic>{};
}();

/// The areas to run; empty runs all.
final List<String> auditAreas = [...?(_config['areas'] as List?)?.cast()];

final int auditRuns = _config['runs'] as int? ?? 5;

/// Only the actions whose "area | name" contains one of these are traced,
/// and nothing is timed then; empty traces nothing.
final List<String> traceFilter = [...?(_config['trace'] as List?)?.cast()];

/// Reads the raster thread's own work from the timeline instead of timing
/// frames: on an emulator a frame's raster time is mostly its wait for the
/// screen to take the last one.
final bool traceRaster = _config['raster'] as bool? ?? false;

/// The live test binding draws a frame every vsync, whether or not the app
/// asked for one, and draws rings where the test touches. This one tells the
/// app's own frames apart and lets touches in like a finger's, unmarked.
class AuditBinding extends IntegrationTestWidgetsFlutterBinding {
  AuditBinding() {
    framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;
    shouldPropagateDevicePointerEvents = true;
  }

  /// The frames the app scheduled or had something to build for, by number.
  final Set<int> asked = {};
  bool _toBuild = false;

  @override
  void initInstances() {
    super.initInstances();
    final schedule = buildOwner!.onBuildScheduled;
    buildOwner!.onBuildScheduled = () {
      _toBuild = true;
      schedule?.call();
    };
  }

  @override
  void handleDrawFrame() {
    super.handleDrawFrame();
    if (_toBuild) {
      asked.add(PlatformDispatcher.instance.frameData.frameNumber);
    }
    _toBuild = false;
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    if (hasScheduledFrame) {
      asked.add(PlatformDispatcher.instance.frameData.frameNumber);
    }
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handlePointerEventForSource(
    PointerEvent event, {
    TestBindingEventSource source = TestBindingEventSource.device,
  }) => super.handlePointerEventForSource(event);
}

class Run {
  Run(this.name, this.repeat, this.from, this.to);
  final String name;

  /// Which repeat of its group it was recorded in.
  final int repeat;
  final int from;
  final int to;
}

class Audit {
  Audit(this.tester, this.binding);

  final WidgetTester tester;
  final AuditBinding binding;
  final Map<int, FrameTiming> _timings = {};
  final List<Run> _runs = [];
  final List<String> failures = [];
  String area = '';
  int _repeat = 0;

  late TrackerRepository repo;
  late SampleData sample;
  late WorkoutCubit workout;
  late SettingsCubit settings;
  late SplitDraftsCubit drafts;

  int get _frame => PlatformDispatcher.instance.frameData.frameNumber;

  Future<void> start() async {
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final timing in timings) {
        _timings[timing.frameNumber] = timing;
      }
    });
    final (opened, seeded) = await TestMode.openSandbox();
    repo = opened;
    sample = seeded;
    HydratedBloc.storage = sandboxStorage(MemoryStorage(), sample);
    workout = WorkoutCubit(repository: repo);
    settings = SettingsCubit();
    drafts = SplitDraftsCubit(repository: repo);
    area = 'shell';
    // As main() does while it opens the database.
    warmUpLaunch();
    // Making the sample data left a lot to clean up, which is not the launch's.
    await wait(1500);
    await measure(
      'launch: first frames, History prebuilt behind the Feed',
      () => tester.pumpWidget(
        RepositoryProvider<TrackerRepository>.value(
          value: repo,
          child: RepositoryScope(
            repository: repo,
            child: MultiBlocProvider(
              providers: [
                BlocProvider<WorkoutCubit>.value(value: workout),
                BlocProvider<SettingsCubit>.value(value: settings),
                BlocProvider<SplitDraftsCubit>.value(value: drafts),
              ],
              child: const MyApp(),
            ),
          ),
        ),
      ),
      settle: 3500,
    );
  }

  static Future<void> wait(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  /// Records every frame from [act] until [settle] ms after it.
  Future<void> measure(
    String name,
    Future<void> Function() act, {
    int settle = 650,
  }) async {
    final full = '$area | $name';
    if (traceFilter.isNotEmpty) {
      if (!traceFilter.any(full.contains)) {
        await act();
        await wait(settle);
        return;
      }
      await _trace(full, () async {
        await act();
        await wait(settle);
      });
      return;
    }
    // Whatever is still in flight is not this action's.
    await wait(60);
    if (traceRaster) {
      await _traceRaster(full, () async {
        await act();
        await wait(settle);
      });
      return;
    }
    final from = _frame + 1;
    try {
      await act();
      await wait(settle);
    } finally {
      _runs.add(Run(full, _repeat, from, _frame));
    }
  }

  // Finding --------------------------------------------------------------

  Finder text(String label) => find.text(label);

  Finder has(String part) => find.textContaining(part, findRichText: true);

  Finder tip(String tooltip) => find.byWidgetPredicate(
    (w) => w is FButton && w.semanticsTooltip == tooltip,
  );

  Finder sem(String label) => find.byWidgetPredicate(
    (w) =>
        (w is Semantics && (w.properties.label?.startsWith(label) ?? false)) ||
        (w is FTappable && (w.semanticsLabel?.startsWith(label) ?? false)),
  );

  /// A text field by the label of its global key, which profile mode keeps
  /// (a focus node's it drops).
  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && '${w.key}'.contains(' $label field]'),
  );

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  bool shows(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;

  /// Where to tap [finder], scrolled into view first when it is off screen.
  Future<Offset> at(Finder finder, {int index = 0, bool last = false}) async {
    for (var i = 0; i < 40; i++) {
      final hit = finder.hitTestable();
      final count = hit.evaluate().length;
      if (count > index) {
        return tester.getCenter(last ? hit.last : hit.at(index));
      }
      if (i == 10 || i == 20) {
        final any = finder.evaluate().toList();
        if (any.length > index) {
          await Scrollable.ensureVisible(any[index], alignment: 0.4);
        }
      }
      await wait(50);
    }
    throw StateError('not on screen: $finder');
  }

  Future<void> expectShown(Finder finder, String what) async {
    for (var i = 0; i < 40; i++) {
      if (shows(finder)) return;
      await wait(50);
    }
    throw StateError('after "$what" expected $finder');
  }

  // Acting ---------------------------------------------------------------

  /// A measured tap; [shows] is what must be on screen after it.
  Future<void> tap(
    String name,
    Finder finder, {
    Finder? shows,
    int index = 0,
    bool last = false,
    int settle = 650,
  }) async {
    final spot = await at(finder, index: index, last: last);
    await measure(name, () => tester.tapAt(spot), settle: settle);
    if (shows != null) await expectShown(shows, name);
  }

  /// A tap that is not measured.
  Future<void> quiet(
    Finder finder, {
    int index = 0,
    bool last = false,
    int settle = 650,
  }) async {
    await tester.tapAt(await at(finder, index: index, last: last));
    await wait(settle);
  }

  /// What the keyboard sends the field for one more letter: [text] with the
  /// caret behind it, through the field's own input path (its formatters and
  /// what listens to its changes included), which setting a controller skips.
  Future<void> type(String name, String text, {int settle = 350}) => measure(
    name,
    () async => tester
        .state<EditableTextState>(find.byType(EditableText).hitTestable().first)
        .updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        ),
    settle: settle,
  );

  /// Every tab opened once, as in an app in use: a hidden tab stays mounted
  /// and rebuilds with what it reads (the theme, the unit, a saved workout).
  Future<void> visitTabs() async {
    for (final tab in [1, 2, 3, 4, 0]) {
      await openTab(tab);
    }
  }

  /// The system's back.
  Future<void> back(String name, {int settle = 650}) =>
      measure(name, () => binding.handlePopRoute(), settle: settle);

  Future<void> quietBack() async {
    await binding.handlePopRoute();
    await wait(600);
  }

  /// A finger from [from] by [delta] in [ms], a move every ~8 ms; held still
  /// before it lets go unless [fling]; [hold] ms down before it moves.
  Future<void> finger(
    Offset from,
    Offset delta,
    int ms, {
    bool fling = false,
    int hold = 0,
    int linger = 0,
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    final clock = Stopwatch()..start();
    final gesture = await tester.createGesture(kind: kind);
    await gesture.down(from, timeStamp: clock.elapsed);
    if (hold > 0) await wait(hold);
    final began = clock.elapsedMilliseconds;
    var done = Offset.zero;
    while (clock.elapsedMilliseconds - began < ms) {
      await wait(8);
      final share = ((clock.elapsedMilliseconds - began) / ms).clamp(0.0, 1.0);
      final to = delta * share;
      await gesture.moveBy(to - done, timeStamp: clock.elapsed);
      done = to;
    }
    if (done != delta) {
      await gesture.moveBy(delta - done, timeStamp: clock.elapsed);
    }
    if (linger > 0) await wait(linger);
    if (!fling) {
      await wait(100);
      await gesture.moveBy(Offset.zero, timeStamp: clock.elapsed);
    }
    await gesture.up(timeStamp: clock.elapsed);
  }

  Size get screen => tester.view.physicalSize / tester.view.devicePixelRatio;

  Offset get middle => Offset(screen.width / 2, screen.height / 2);

  /// Slow drag down the page, flings to its end and back up.
  Future<void> scroll(String page, {double? y, double reach = 380}) async {
    final from = Offset(screen.width / 2, y ?? screen.height * 0.72);
    await measure(
      '$page: slow scroll',
      () => finger(from, Offset(0, -reach * 0.6), 700),
      settle: 300,
    );
    await measure('$page: fling down', () async {
      for (var i = 0; i < 3; i++) {
        await finger(from, Offset(0, -reach), 110, fling: true);
        await wait(450);
      }
    }, settle: 900);
    await measure('$page: fling up', () async {
      for (var i = 0; i < 4; i++) {
        await finger(
          from - Offset(0, reach),
          Offset(0, reach),
          110,
          fling: true,
        );
        await wait(350);
      }
    }, settle: 900);
  }

  Future<void> openTab(int index) async {
    HomePageSingleton().indexSetState?.call(index);
    await wait(900);
  }

  // Running --------------------------------------------------------------

  /// [body] [runs] times. One that fails is noted and cleaned up after, and
  /// the rest goes on.
  Future<void> group(
    String title,
    int runs,
    Future<void> Function(int run) body, {
    Future<void> Function()? cleanUp,
  }) async {
    for (var i = 0; i < runs; i++) {
      _repeat = i;
      try {
        await body(i);
      } catch (error) {
        final first = '$error'.split('\n').first;
        failures.add('$area | $title #$i: $first');
        print('AUDITFAIL $area | $title #$i: $first');
      }
      await reset();
      await cleanUp?.call();
    }
    print('AUDITDONE $area | $title');
  }

  /// Every tab back at its root, nothing open, no keyboard.
  Future<void> reset() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(150);
    drafts.discardAll();
    final root = tester.state<NavigatorState>(find.byType(Navigator).first);
    for (var i = 0; i < 6 && root.canPop(); i++) {
      root.pop();
      await wait(350);
    }
    for (var tab = 0; tab < 5; tab++) {
      final navigator = HomePageSingleton().navigatorOf?.call(tab);
      if (navigator?.canPop() ?? false) {
        navigator!.popUntil((route) => route.isFirst);
        await wait(400);
      }
    }
    await wait(150);
  }

  // Reporting ------------------------------------------------------------

  /// Prints what was recorded so far and keeps the raw numbers.
  Future<void> report() async {
    await wait(1500);
    final frames = <Map<String, Object>>[];
    for (final run in _runs) {
      final ui = <int>[], raster = <int>[], late = <int>[];
      for (var f = run.from; f <= run.to; f++) {
        final timing = _timings[f];
        if (timing == null || !binding.asked.contains(f)) continue;
        ui.add(timing.buildDuration.inMicroseconds);
        raster.add(timing.rasterDuration.inMicroseconds);
        late.add(timing.vsyncOverhead.inMicroseconds);
      }
      frames.add({
        'name': run.name,
        'repeat': run.repeat,
        'ui': ui,
        'raster': raster,
        'late': late,
      });
      print(
        'AUDIT ${run.name} | frames=${ui.length} '
        'idle=${run.to - run.from + 1 - ui.length} '
        'ui=${_max(ui)} raster=${_max(raster)} late=${_max(late)}',
      );
    }
    _runs.clear();
    final data = binding.reportData ??= <String, dynamic>{};
    ((data['runs'] ??= <Object>[]) as List).addAll(frames);
    data['failures'] = failures;
    // Survives a crash later on, too.
    final file = File('${Directory.systemTemp.path}/frame_audit.json');
    file.writeAsStringSync(jsonEncode(data));
  }

  static String _max(List<int> v) =>
      v.isEmpty ? '-' : (v.reduce(math.max) / 1000).toStringAsFixed(1);

  // Tracing --------------------------------------------------------------

  Future<void> _traceRaster(String name, Future<void> Function() act) async {
    final timeline = await binding.traceTimeline(act, streams: ['Embedder']);
    final events = [
      for (final event in timeline.traceEvents ?? const [])
        Map<String, dynamic>.from(event.json!),
    ];
    final data = binding.reportData ??= <String, dynamic>{};
    ((data['raster'] ??= <Object>[]) as List).add({
      'name': name,
      'repeat': _repeat,
      'frames': [
        for (final frame in rasterFrames(events))
          if (frame[0] < 0 || binding.asked.contains(frame[0])) frame,
      ],
    });
  }

  Future<void> _trace(String name, Future<void> Function() act) async {
    debugProfileBuildsEnabled = true;
    debugProfileLayoutsEnabled = true;
    debugProfilePaintsEnabled = true;
    try {
      final timeline = await binding.traceTimeline(act);
      final events = [
        for (final event in timeline.traceEvents ?? const [])
          Map<String, dynamic>.from(event.json!),
      ];
      final data = binding.reportData ??= <String, dynamic>{};
      ((data['traces'] ??= <Object>[]) as List).add({
        'name': name,
        'frames': slowFrames(events),
      });
      print('AUDITTRACE $name | events=${events.length}');
    } finally {
      debugProfileBuildsEnabled = false;
      debugProfileLayoutsEnabled = false;
      debugProfilePaintsEnabled = false;
    }
  }
}

/// Every frame the raster thread drew, in microseconds: its number, its whole
/// time, and the part of it that waited for the screen to take the last frame
/// (what handing it over took beyond sending its drawing commands).
List<List<int>> rasterFrames(List<Map<String, dynamic>> events) {
  final frames = <List<int>>[];
  int sum(_Span span, String name) => span.name == name
      ? span.length
      : span.children.fold(0, (total, kid) => total + sum(kid, name));
  int waited(_Span span) => span.name == 'SurfaceFrame::Submit'
      ? span.length - sum(span, 'ReactorGLES::React')
      : span.children.fold(0, (total, kid) => total + waited(kid));
  final built = <_Span>[];
  final drawn = <_Span>[];
  void collect(_Span span) {
    switch (span.name) {
      case 'GPURasterizer::Draw':
        drawn.add(span);
      case 'Animator::BeginFrame' when sum(span, 'Animator::Render') > 0:
        built.add(span);
      default:
        span.children.forEach(collect);
    }
  }

  _spans(events).forEach(collect);
  int byStart(_Span a, _Span b) => a.start.compareTo(b.start);
  built.sort(byStart);
  drawn.sort(byStart);
  // Frames are drawn in the order they were built.
  var next = 0;
  for (final span in drawn) {
    if (next >= built.length || built[next].start > span.start) continue;
    frames.add([built[next++].frame ?? -1, span.length, waited(span)]);
  }
  return frames;
}

/// The spans of a trace, nested per thread.
List<_Span> _spans(List<Map<String, dynamic>> events) {
  final roots = <_Span>[];
  final stacks = <Object?, List<_Span>>{};
  // Steps that began in the same microsecond keep the order they came in.
  final sorted =
      [
        for (final (i, event) in events.indexed)
          if (event['ts'] != null && 'BEX'.contains('${event['ph']}'))
            (i, event),
      ]..sort((a, b) {
        final byTime = (a.$2['ts'] as int).compareTo(b.$2['ts'] as int);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
  for (final (_, event) in sorted) {
    final stack = stacks.putIfAbsent(event['tid'], () => []);
    final ts = event['ts'] as int;
    switch (event['ph']) {
      case 'B':
        final span = _Span('${event['name']}', ts)
          ..frame = int.tryParse('${(event['args'] as Map?)?['frame_number']}');
        (stack.isEmpty ? roots : stack.last.children).add(span);
        stack.add(span);
      case 'E' when stack.isNotEmpty:
        stack.removeLast().end = ts;
      case 'X':
        final span = _Span('${event['name']}', ts)
          ..end = ts + ((event['dur'] as int?) ?? 0);
        (stack.isEmpty ? roots : stack.last.children).add(span);
    }
  }
  return roots;
}

/// The three heaviest UI frames of a trace: each phase's time, and what in it
/// took the most time by itself.
List<Map<String, Object>> slowFrames(List<Map<String, dynamic>> events) {
  final frames = <_Span>[];
  void collect(_Span span) {
    if (span.name.contains('BeginFrame')) {
      frames.add(span);
    } else {
      span.children.forEach(collect);
    }
  }

  _spans(events).forEach(collect);
  frames.sort((a, b) => b.length.compareTo(a.length));
  return [
    for (final frame in frames.take(3))
      () {
        final phases = <String, int>{};
        final self = <String, int>{};
        final total = <String, int>{};
        final count = <String, int>{};
        void walk(_Span span, Set<String> inside) {
          final phase = span.name.split(' ').first;
          if (const {
                'BUILD',
                'LAYOUT',
                'PAINT',
                'COMPOSITING',
                'SEMANTICS',
                'FINALIZE',
                'UPDATING',
                'POST_FRAME',
              }.contains(phase) &&
              !inside.contains(phase)) {
            phases[phase] = (phases[phase] ?? 0) + span.length;
          }
          final kids = span.children.fold(0, (sum, kid) => sum + kid.length);
          self[span.name] = (self[span.name] ?? 0) + span.length - kids;
          count[span.name] = (count[span.name] ?? 0) + 1;
          if (!inside.contains(span.name)) {
            total[span.name] = (total[span.name] ?? 0) + span.length;
          }
          final below = {...inside, span.name, phase};
          for (final kid in span.children) {
            walk(kid, below);
          }
        }

        walk(frame, const {});
        List<String> top(Map<String, int> of) =>
            (of.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                .take(40)
                .map((e) => '${e.key} x${count[e.key]} ${e.value}us')
                .toList();
        return <String, Object>{
          'us': frame.length,
          'phases': phases,
          'self': top(self),
          'total': top(total),
        };
      }(),
  ];
}

class _Span {
  _Span(this.name, this.start) : end = start;
  final String name;
  final int start;
  int end;
  int? frame;
  final List<_Span> children = [];
  int get length => end - start;
}
