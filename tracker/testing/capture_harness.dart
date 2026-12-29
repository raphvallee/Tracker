// Headless capture session of capture.ps1: pumps the real app on the sweep
// fixtures inside a widget test, then either captures labelled stills
// (RepaintBoundary PNGs) or, for video, every pumped frame as a PNG sequence
// that capture.ps1 encodes once with ffmpeg.
//
// Why headless for both: the sweep already proved taps, sheets, dialogs and
// typed text work under testWidgets. Capturing the boundary needs no visible
// window, no ffmpeg gdigrab, and no sentinel file racing the test exit - and
// fake-clock pumps make video timing exact instead of wall-clock racy.
//
// A scenario is written once and works for both modes:
//   still:  holds collapse to settle(), shot() writes the labelled PNG.
//   video:  holds pump (and capture) every frame, shot() adds one frame.
// Fake-async rules mirror visual_screenshot_sweep.dart: never pumpAndSettle
// (spinners animate forever), Isar IO only inside runAsync/runWithApp, and
// captures happen before a pop or the boundary shows the page beneath.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'fakes/in_memory_storage.dart';
import 'screenshot_helpers.dart';
import 'simulated_keyboard.dart';
import 'test_fixtures.dart';
import 'test_fonts.dart';
import 'test_helpers.dart';

enum CaptureMode { still, video }

class CaptureConfig {
  const CaptureConfig({
    required this.mode,
    required this.width,
    required this.height,
    required this.pixelRatio,
    required this.fps,
    required this.stillDir,
    required this.framesDir,
  });

  final CaptureMode mode;
  final int width;
  final int height;
  final double pixelRatio;
  final int fps;

  /// Where labelled stills (and manifest.json) go.
  final Directory stillDir;

  /// Where video frames (`frame_00001.png`...) go.
  final Directory framesDir;

  bool get isVideo => mode == CaptureMode.video;

  String get sizeLabel => '${width}x$height';
}

/// Reads the CAPTURE_* environment variables capture.ps1 sets. Not
/// `--dart-define`: Flutter keeps one compiled app per set of defines, so every
/// new value compiled the whole app again.
CaptureConfig captureConfig(String scenario) {
  final env = Platform.environment;
  final size = env['CAPTURE_SIZE'] ?? '375x667';
  final parts = size.split('x').map(int.tryParse).nonNulls.toList();
  if (parts.length != 2) {
    throw ArgumentError('CAPTURE_SIZE must look like 375x667, got "$size"');
  }
  Directory folder(String kind) => Directory(
    [captureDir().path, kind, scenario].join(Platform.pathSeparator),
  )..createSync(recursive: true);
  return CaptureConfig(
    mode: env['CAPTURE_MODE'] == 'video'
        ? CaptureMode.video
        : CaptureMode.still,
    width: parts[0],
    height: parts[1],
    pixelRatio: double.tryParse(env['CAPTURE_DPR'] ?? '') ?? 2,
    fps: int.tryParse(env['CAPTURE_FPS'] ?? '') ?? 30,
    stillDir: folder('stills'),
    framesDir: folder('frames'),
  );
}

typedef CaptureScenario = Future<void> Function(CaptureSession session);

bool hasText(CaptureSession s, String text) => s.tester.any(find.text(text));

class CaptureSession {
  CaptureSession(
    this.tester,
    this.config,
    this.recorder,
    this.fixtures,
    this.navigator,
    this.cubit,
    this.settings,
    this.drafts,
    this._keyboard,
  );

  final WidgetTester tester;
  final CaptureConfig config;
  final ScreenshotRecorder recorder;
  final SweepFixtures fixtures;
  final NavigatorState navigator;
  final WorkoutCubit cubit;
  final SettingsCubit settings;
  final SplitDraftsCubit drafts;
  final SimulatedKeyboard _keyboard;

  final List<String> _failures = [];
  int _frameCounter = 0;

  bool get isVideo => config.isVideo;

  Duration get _frameStep =>
      Duration(milliseconds: (1000 / config.fps).round());

  // Same settle as the sweep: real 50 ms gaps let Isar watcher events land,
  // fake pumps finish transitions. Frame exceptions land in the binding, so
  // takeException() here is what turns a render overflow into a failure
  // instead of silently capturing it.
  //
  // A field focused meanwhile brings the keyboard up, which the page answers.
  Future<void> settle() async {
    await _settle();
    if (_keyboard.jump()) await _settle();
  }

  Future<void> _settle() async {
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final dynamic pending = tester.takeException();
    if (pending != null) _failures.add('$pending');
  }

  Future<void> settleForData(bool Function() found) async {
    if (isVideo) {
      // Pump captured frames while waiting so a sheet that opens on data
      // still animates into the video instead of appearing by jump cut.
      for (var i = 0; i < 200 && !found(); i++) {
        await _playFrame();
      }
      return;
    }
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

  /// One pumped frame, captured in video mode. Every ~12 frames a short real
  /// delay lets Isar events land; it does not advance the fake clock, so the
  /// video timeline stays exactly the pumped durations.
  Future<void> _playFrame() async {
    _keyboard.move(_frameStep);
    await tester.pump(_frameStep);
    await _captureFrame();
    if (_frameCounter % 12 == 0) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<void> _captureFrame() async {
    final bytes = await recorder.capturePngBytes(pixelRatio: config.pixelRatio);
    if (bytes == null) {
      // A missing frame would silently corrupt the sequence numbering.
      throw StateError('video frame capture returned no bytes');
    }
    final n = ++_frameCounter;
    final file = File(
      '${config.framesDir.path}${Platform.pathSeparator}'
      'frame_${n.toString().padLeft(5, '0')}.png',
    );
    await tester.runAsync(() => file.writeAsBytes(bytes, flush: false));
  }

  /// Plays [duration] of fake time: every frame in video mode, one settle
  /// in still mode. Call after a tap/switch to let the motion play.
  Future<void> hold(Duration duration) async {
    if (!isVideo) {
      await settle();
      return;
    }
    final steps = (duration.inMilliseconds / _frameStep.inMilliseconds).ceil();
    for (var i = 0; i < steps; i++) {
      await _playFrame();
    }
  }

  /// Tap, then settle (still) or leave the following hold to play the
  /// motion (video).
  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    if (!isVideo) await settle();
  }

  /// The still point of the scenario. In video mode this adds a single frame
  /// of the current state (the surrounding holds already recorded it).
  Future<void> shot(String label) async {
    if (isVideo) {
      await _captureFrame();
      print('CAPTURE-FRAME: $label');
      return;
    }
    await recorder.capture(label, pixelRatio: config.pixelRatio);
  }

  /// Pushes [page] and waits for it (played in video, settled in stills).
  /// Pair with [closePage] when the scenario drives the page by hand.
  Future<void> openPage(
    Widget page, {
    bool Function()? dataReady,
    Duration holdAfter = const Duration(milliseconds: 900),
  }) async {
    unawaited(pushTo<void>(navigator.context, page));
    if (isVideo) {
      await hold(const Duration(milliseconds: 500));
      if (dataReady != null) await settleForData(dataReady);
      await hold(holdAfter);
      return;
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
    if (dataReady != null) await settleForData(dataReady);
  }

  Future<void> closePage() async {
    navigator.pop();
    if (isVideo) {
      await hold(const Duration(milliseconds: 400));
      return;
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await settle();
  }

  /// Opens [page], captures it as [label], pops. Capture must happen before
  /// the pop: afterwards the boundary shows the page beneath again.
  Future<void> visit(
    String label,
    Widget page, {
    bool Function()? dataReady,
    Duration holdAfter = const Duration(milliseconds: 900),
  }) async {
    await openPage(page, dataReady: dataReady, holdAfter: holdAfter);
    try {
      await shot(label);
    } finally {
      await closePage();
    }
  }

  void finishChecks() {
    final dynamic pending = tester.takeException();
    if (pending != null) _failures.add('$pending');
    if (_failures.isNotEmpty) {
      fail('Render failures during capture:\n${_failures.join('\n---\n')}');
    }
  }
}

/// The whole of a capture file: a test that captures [scenario] as [name].
///
/// One per file, each with an Isar of its own (docs/internals/14_isar-tests.md).
void captureScenario(
  String name,
  CaptureScenario scenario, {
  TrackerRepository Function(Isar isar) openRepository = TrackerRepository.new,
}) {
  setUpAll(initIsarCore);
  testWidgets(
    'capture: $name',
    (tester) => _runCaptureScenario(
      tester,
      captureConfig(name),
      scenario,
      openRepository: openRepository,
    ),
    timeout: screenshotTimeout,
  );
}

/// Pumps the app on the sweep fixtures (same providers and workout start as
/// the sweep, so a scenario captured here matches the sweep's stills) and
/// runs [scenario] against it.
Future<void> _runCaptureScenario(
  WidgetTester tester,
  CaptureConfig config,
  CaptureScenario scenario, {
  required TrackerRepository Function(Isar isar) openRepository,
}) async {
  await tester.runAsync(loadTestFonts);
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(
    config.width.toDouble(),
    config.height.toDouble(),
  );
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final recorder = ScreenshotRecorder(tester);
  recorder.beginRun(
    sizeLabel: config.sizeLabel,
    width: config.width,
    height: config.height,
    outputDir: config.stillDir,
    stableFileNames: true,
  );

  late TrackerRepository repo;
  late Isar isar;
  late SweepFixtures fixtures;
  await tester.runAsync(() async {
    isar = await openTestIsar([
      ExerciseSchema,
      GymSchema,
      WorkoutSplitSchema,
      WorkoutSessionSchema,
    ], name: 'isar_capture_${config.sizeLabel}');
    repo = openRepository(isar);
    await seedExercisesIfNeeded(repo);
    fixtures = await seedSweepFixtures(repo);
  });

  HydratedBloc.storage = InMemoryStorage();
  final cubit = WorkoutCubit(repository: repo);
  addTearDown(cubit.close);
  startSweepWorkout(cubit, fixtures);
  final drafts = SplitDraftsCubit(repository: repo);
  addTearDown(drafts.close);
  late SettingsCubit settings;
  late NavigatorState navigator;
  final keyboard = SimulatedKeyboard(
    tester,
    isDark: () => navigator.context.theme.colors.brightness == Brightness.dark,
  );

  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<WorkoutCubit>.value(value: cubit),
        BlocProvider<SplitDraftsCubit>.value(value: drafts),
        BlocProvider<SettingsCubit>(
          create: (_) => settings = SettingsCubit()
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
        // Above MaterialApp so captures include dialogs, sheets, toasts,
        // the bottom bar and the keyboard.
        child: RepaintBoundary(
          key: screenshotBoundaryKey,
          child: keyboard.over(const MyApp()),
        ),
      ),
    ),
  );

  navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  final session = CaptureSession(
    tester,
    config,
    recorder,
    fixtures,
    navigator,
    cubit,
    settings,
    drafts,
    keyboard,
  );

  await session.settle();
  await session.settleForData(session.dataLoaded);
  await scenario(session);

  // Fire pending hydration-debounce timers before the binding checks for
  // leaked timers, as in the sweep. Uncaptured: the video has ended.
  await tester.pump(const Duration(seconds: 5));
  debugDefaultTargetPlatformOverride = null;
  session.finishChecks();
}
