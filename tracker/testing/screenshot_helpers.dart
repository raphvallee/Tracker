// Fake-async caveats (all load-bearing):
//  * Every capture's IO/encoding runs inside `tester.runAsync` - real file IO
//    and PNG encoding never complete in the testWidgets fake-async zone.
//  * Capture strictly between settle and pop: after pop the boundary shows the
//    base page again.
//  * `image.dispose()` after encoding (leak-tracker hygiene).
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wrap the app under test in
/// `RepaintBoundary(key: screenshotBoundaryKey, child: const MyApp())` ABOVE
/// MaterialApp so captures include dialogs, sheets, toasts and the bottom bar
/// (route-level boundaries can exclude overlay entries).
final GlobalKey screenshotBoundaryKey = GlobalKey();

/// Resolve `<packageRoot>/build/test_screenshots`, creating it. `flutter test`
/// runs with the package root as CWD; the walk-up is defensive. Do NOT use
/// `Platform.script` - under flutter test it points at the test-runner
/// bootstrap kernel, not at a test file.
Directory screenshotDir() {
  var dir = Directory.current;
  for (var i = 0; i < 3; i++) {
    if (File('${dir.path}${Platform.pathSeparator}pubspec.yaml').existsSync()) {
      break;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  final out = Directory(
    '${dir.path}${Platform.pathSeparator}build'
    '${Platform.pathSeparator}test_screenshots',
  );
  out.createSync(recursive: true);
  return out;
}

/// `<packageRoot>/build/captures`, next to [screenshotDir], where capture.ps1
/// looks for the stills and video frames.
Directory captureDir() {
  final out = Directory(
    '${screenshotDir().parent.path}${Platform.pathSeparator}captures',
  );
  out.createSync(recursive: true);
  return out;
}

/// `<packageRoot>/build/test_screenshots_large_text`, next to
/// [screenshotDir]: what the large-text guard sweep draws.
Directory largeTextScreenshotDir() {
  final out = Directory('${screenshotDir().path}_large_text');
  out.createSync(recursive: true);
  return out;
}

/// The room an iPhone keeps for its island or status bar and its home bar, by
/// screen size: at large text the height is what runs out, so a capture has to
/// lose it too.
///
/// 375x667 is an iPhone SE only when [largeText] is asked for. Without it the
/// size is one of the everyday four, which run as a desktop window.
FakeViewPadding? _phonePadding(
  Size size, {
  required bool largeText,
}) => switch (size) {
  Size(width: 440, height: 956) => const FakeViewPadding(top: 62, bottom: 34),
  Size(width: 402, height: 874) => const FakeViewPadding(top: 62, bottom: 34),
  Size(width: 393, height: 852) => const FakeViewPadding(top: 59, bottom: 34),
  Size(width: 375, height: 667) when largeText => const FakeViewPadding(
    top: 20,
  ),
  _ => null,
};

/// Sets the window to [size] and turns on what `-TextScale` and `-Bold` of the
/// capture scripts ask for, the way the phone's accessibility settings would.
/// From the environment, as `--dart-define` compiles the app again per value.
/// A test that is about large text names [textScale] and [bold] itself.
///
/// A phone's size runs as iOS and every other size as Windows: the app draws
/// a phone in larger type than a desktop, so a phone captured as Windows shows
/// text about a sixth smaller than the phone does.
/// [platform] names another one.
void setCaptureView(
  WidgetTester tester,
  Size size, {
  TargetPlatform? platform,
  double? textScale,
  bool bold = false,
}) {
  final env = Platform.environment;
  final scale = textScale ?? double.tryParse(env['CAPTURE_TEXT_SCALE'] ?? '');
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  final padding = _phonePadding(size, largeText: scale != null);
  if (padding != null) {
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
  }
  addTearDown(tester.view.reset);
  debugDefaultTargetPlatformOverride =
      platform ??
      (padding != null ? TargetPlatform.iOS : TargetPlatform.windows);
  addTearDown(() => debugDefaultTargetPlatformOverride = null);

  if (scale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
  }
  if (bold || env['CAPTURE_BOLD'] == '1') {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(boldText: true);
  }
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

class ScreenshotRecorder {
  ScreenshotRecorder(this.tester);

  final WidgetTester tester;
  late String _sizeLabel;
  late int _width;
  late int _height;
  int _counter = 0;
  bool _manifestAnnounced = false;
  final List<Map<String, Object?>> _entries = [];

  Directory? _outputDir;
  bool _stableFileNames = false;

  void beginRun({
    required String sizeLabel,
    required int width,
    required int height,
    Directory? outputDir,
    bool stableFileNames = false,
  }) {
    _sizeLabel = sizeLabel;
    _width = width;
    _height = height;
    _counter = 0;
    _outputDir = outputDir;
    _stableFileNames = stableFileNames;
  }

  /// PNG bytes of the boundary at [pixelRatio] (1.0 = logical size, 2.0 =
  /// retina), or null when there is no boundary to capture. Encoding runs
  /// inside `runAsync`: it never completes in the fake-async zone.
  Future<List<int>?> capturePngBytes({double pixelRatio = 1.0}) async {
    List<int>? bytes;
    await tester.runAsync(() async {
      final obj = screenshotBoundaryKey.currentContext?.findRenderObject();
      if (obj is! RenderRepaintBoundary) return;
      final image = await obj.toImage(pixelRatio: pixelRatio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) {
          bytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        }
      } finally {
        image.dispose();
      }
    });
    return bytes;
  }

  Future<void> capture(
    String label, {
    bool fail = false,
    double pixelRatio = 1.0,
  }) async {
    final n = ++_counter;
    // Stable names (no counter) let a before/after pair be matched by name
    // alone; the sweep keeps the counter because it writes many labels that
    // could repeat within one run.
    final fileName = _stableFileNames
        ? '${_sanitize(label)}${fail ? '_FAIL' : ''}@${_width}x$_height.png'
        : '${n.toString().padLeft(3, '0')}_${_sanitize(label)}'
              '${fail ? '_FAIL' : ''}@${_width}x$_height.png';
    final dir = _outputDir ?? screenshotDir();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    final bytes = await capturePngBytes(pixelRatio: pixelRatio);
    if (bytes == null) {
      print('SCREENSHOT-SKIP (no boundary or null bytes): $fileName');
      return;
    }
    await tester.runAsync(() => file.writeAsBytes(bytes, flush: true));
    _entries.add({
      'file': fileName,
      'label': label,
      'size': _sizeLabel,
      'width': _width,
      'height': _height,
      'pixelRatio': pixelRatio,
      'fail': fail,
    });
    await tester.runAsync(() => _writeManifest(dir));
    print('SCREENSHOT: ${file.path}');
  }

  /// Best-effort capture of a screen that threw; never throws itself - a
  /// capture problem must not turn into a second test failure.
  Future<void> captureFailure(String label) async {
    try {
      await capture(label, fail: true);
    } catch (e) {
      print('SCREENSHOT: failure capture failed: $e');
    }
  }

  /// Rewritten after every capture so it exists even if a later size run
  /// crashes the suite. Each sweep size runs in its own process, so entries
  /// other processes already wrote are kept (minus files this run replaced);
  /// run-visual-tests.ps1 runs the sizes one at a time so writes never race.
  Future<void> _writeManifest(Directory dir) async {
    final manifest = File('${dir.path}${Platform.pathSeparator}manifest.json');
    final mine = {for (final entry in _entries) entry['file']};
    final others = <Object?>[];
    if (manifest.existsSync()) {
      try {
        final previous = jsonDecode(await manifest.readAsString());
        if (previous is Map && previous['entries'] is List) {
          for (final entry in previous['entries'] as List) {
            if (entry is Map && !mine.contains(entry['file'])) {
              others.add(entry);
            }
          }
        }
      } on FormatException {
        // A torn write from a concurrent run: start the index over.
      }
    }
    const encoder = JsonEncoder.withIndent('  ');
    await manifest.writeAsString(
      encoder.convert({
        'outputDir': dir.path,
        'entries': [...others, ..._entries],
      }),
      flush: true,
    );
    if (!_manifestAnnounced) {
      _manifestAnnounced = true;
      print('MANIFEST: ${manifest.path}');
    }
  }

  String _sanitize(String label) {
    final dashed = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    return dashed.replaceAll(RegExp(r'^-+|-+$'), '');
  }
}
