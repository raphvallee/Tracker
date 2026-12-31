import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshot_helpers.dart';

/// Checks a drawn page against Apple's Human Interface Guidelines wherever the
/// sweep would take a picture of it: what only shows once a page is drawn, so
/// that the rules of tools/tracker_lints cannot see it. `hig.yaml` there says
/// how much each of them matters.
///
/// Every finding names the line of lib/ that made the widget, once however many
/// pages it is on, and `// ignore: hig_lints/<rule>` works there as it does for
/// the rules read from the code. On a shared widget it covers every use of it.
/// What cannot be measured, such as text on a picture, is skipped.
class HigChecks extends ScreenshotRecorder {
  HigChecks(super.tester) : _severity = _readSeverities();

  /// Accessibility: 11 pt is the least on iOS, a finger needs 44 x 44, text
  /// needs a contrast of 4.5, or 3 from 18 pt or in bold, and it has to grow to
  /// twice its size.
  static const _smallest = 11.0;
  static const _finger = 44.0;
  static const _largeText = 18.0;
  static const _textScale = 2.0;

  static const _rules = {
    'rendered_contrast',
    'rendered_overflow',
    'rendered_small_text',
    'rendered_tap_target',
    'rendered_unnamed_control',
  };

  final Map<String, String> _severity;

  /// What was found first, and on how many more pages, by rule and place.
  final Map<(String rule, String place), ({String what, Set<String> pages})>
  _found = {};

  final Map<String, List<String>> _sources = {};

  @override
  Future<void> capture(
    String label, {
    bool fail = false,
    double pixelRatio = 1,
  }) async {
    if (fail) return;
    final phone = tester.platformDispatcher;
    final texts = _textsOnScreen();
    if (_runs('rendered_small_text')) _checkSize(texts, label);
    _checkControls(label);
    if (_runs('rendered_contrast')) {
      await _checkContrast(texts, '$label, light');
      phone.platformBrightnessTestValue = Brightness.dark;
      await _redraw();
      await _checkContrast(_textsOnScreen(), '$label, dark');
    }
    if (_runs('rendered_overflow')) {
      final report = FlutterError.onError;
      FlutterError.onError = (details) =>
          _checkOverflow(details, label, report);
      phone.textScaleFactorTestValue = _textScale;
      await _redraw();
      phone.clearTextScaleFactorTestValue();
      await _redraw();
      FlutterError.onError = report;
    }
    phone.clearPlatformBrightnessTestValue();
    await _redraw();
  }

  /// Prints what was found, and fails the test when some of it is an error.
  void finish() {
    final lines = <String>[
      for (final MapEntry(key: (rule, place), value: (:what, :pages))
          in _found.entries)
        '$place ${_severity[rule]} hig_lints/$rule - $what (${pages.first}'
            '${pages.length > 1 ? ' and ${pages.length - 1} more' : ''})',
    ]..sort();
    lines.forEach(debugPrintSynchronously);
    final errors = _found.keys.where((key) => _severity[key.$1] == 'error');
    if (errors.isNotEmpty) {
      fail('${errors.length} errors against hig.yaml, listed above.');
    }
  }

  bool _runs(String rule) => _severity[rule] != 'off';

  /// [detail] tells apart findings that one line can have several of.
  void _add(
    String rule,
    RenderObject drawn,
    String what,
    String page, {
    String detail = '',
  }) {
    final place = _placeOf(drawn);
    if (_isIgnored(rule, place)) return;
    (_found[(rule, '$place$detail')] ??= (
      what: what,
      pages: {},
    )).pages.add(page);
  }

  /// The line of lib/ that made the closest widget around [drawn].
  static String _placeOf(RenderObject drawn) {
    final creator = drawn.debugCreator;
    if (creator is! DebugCreator) return 'somewhere';
    String? place;
    bool visit(Element element) {
      final json = element.widget.toDiagnosticsNode().toJsonMap(
        InspectorSerializationDelegate(
          service: WidgetInspectorService.instance,
          subtreeDepth: 0,
        ),
      );
      if (json['creationLocation'] case {
        'file': final String file,
        'line': final int line,
      }) {
        final path = Uri.parse(file).path;
        final start = path.lastIndexOf('/tracker/lib/');
        if (start >= 0) {
          place = '${path.substring(start + '/tracker/'.length)}:$line';
        }
      }
      return place == null;
    }

    if (visit(creator.element)) creator.element.visitAncestorElements(visit);
    return place ?? 'somewhere';
  }

  bool _isIgnored(String rule, String place) {
    final [path, ...rest] = place.split(':');
    if (rest.isEmpty) return false;
    final lines = _sources[path] ??= File(path).readAsLinesSync();
    final line = int.parse(rest.single);
    final ignore = RegExp('// *ignore:.*\\bhig_lints/$rule\\b');
    bool ignores(int at, {required bool alone}) =>
        at >= 0 &&
        ignore.hasMatch(lines[at]) &&
        (!alone || lines[at].trimLeft().startsWith('//'));
    final ignoreAll = RegExp('// *ignore_for_file:.*\\bhig_lints/$rule\\b');
    return lines.any(ignoreAll.hasMatch) ||
        ignores(line - 1, alone: false) ||
        ignores(line - 2, alone: true);
  }

  /// The parts of a page take a new look one frame each, under a picture of the
  /// old one (LookFade). A fade starts to count at the frame after the one that
  /// began it, and some parts begin theirs when the first is over.
  Future<void> _redraw() async {
    await tester.pump();
    for (var i = 0; i < 30 && tester.binding.hasScheduledFrame; i++) {
      await tester.pump();
    }
    for (var i = 0; i < 2; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  void _checkSize(List<RenderParagraph> texts, String page) {
    for (final text in texts) {
      final size = _styleOf(text)?.fontSize;
      if (size == null) continue;
      final shown = text.textScaler.scale(size) * _zoomOf(text);
      if (shown < _smallest - 0.05) {
        _add(
          'rendered_small_text',
          text,
          '"${_wordsOf(text)}" is ${_short(shown)} pt, the least is 11',
          page,
        );
      }
    }
  }

  /// How much larger than its size [text] is drawn, in a FittedBox for example.
  /// Taken from its width: a wheel tilts its rows, which makes them only lower.
  static double _zoomOf(RenderParagraph text) {
    final matrix = text.getTransformTo(null).storage;
    return math.sqrt(matrix[0] * matrix[0] + matrix[1] * matrix[1]);
  }

  /// What a screen reader can press: large enough for a finger, and named.
  void _checkControls(String page) {
    final drawn = <int, RenderObject>{};
    void collect(RenderObject object) {
      final node = object.debugSemantics;
      if (node != null) drawn.putIfAbsent(node.id, () => object);
      object.visitChildren(collect);
    }

    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      final flags = data.flagsCollection;
      final object = drawn[node.id];
      if (object != null && !node.isMergedIntoParent && !flags.isHidden) {
        final pressed =
            data.hasAction(SemanticsAction.tap) ||
            data.hasAction(SemanticsAction.longPress);
        // Apple's own switch is lower than 44 pt too.
        final isSwitch = flags.isToggled != Tristate.none;
        if (_runs('rendered_tap_target') && pressed && !isSwitch) {
          _checkTarget(node, object, page);
        }
        if (_runs('rendered_unnamed_control') &&
            (pressed || flags.isTextField) &&
            _nameOf(node) == null) {
          _add(
            'rendered_unnamed_control',
            object,
            'A ${flags.isTextField ? 'text field' : 'control'} has no name for '
                'a screen reader',
            page,
          );
        }
      }
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    for (final view in tester.binding.renderViews) {
      collect(view);
      visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
    }
  }

  /// What a screen reader says for [node], or null. A tooltip and the page
  /// itself react to a finger around what has the name.
  static String? _nameOf(SemanticsNode node) {
    final data = node.getSemanticsData();
    for (final name in [data.label, data.tooltip, data.hint]) {
      if (name.trim().isNotEmpty) return _shortened(name);
    }
    String? found;
    node.visitChildren((child) => (found = _nameOf(child)) == null);
    return found;
  }

  /// The box a screen reader outlines is often smaller than what reacts to a
  /// finger, and is cut where the page scrolls. So this presses around the
  /// middle instead, when the box that listens there is small.
  void _checkTarget(SemanticsNode node, RenderObject object, String page) {
    var toScreen = Matrix4.identity();
    for (SemanticsNode? at = node; at != null; at = at.parent) {
      if (at.transform case final transform?) toScreen = transform * toScreen;
    }
    final middle = MatrixUtils.transformRect(toScreen, node.rect).center;
    final all = _tapsAt(middle);
    // The middle of a row may be another control, inside it or over it.
    final own = [
      for (final box in all)
        if (_belongsTo(node, box)) box,
    ];
    if (own.isEmpty) return;
    final isField = node.getSemanticsData().flagsCollection.isTextField;
    final target = isField && all.length > 2
        // A tap beside the number of a field often opens the field too.
        ? all[1]
        : own.last;
    const reach = _finger / 2 - 0.5;
    bool reaches(Offset by) => _tapsAt(middle + by).contains(target);
    final size = target.size;
    final wide =
        size.width >= _finger ||
        reaches(const Offset(-reach, 0)) && reaches(const Offset(reach, 0));
    final high =
        size.height >= _finger ||
        reaches(const Offset(0, -reach)) && reaches(const Offset(0, reach));
    if (wide && high) return;
    _add(
      'rendered_tap_target',
      target,
      '"${_nameOf(node) ?? 'A control'}" is ${_short(size.width)} x ${_short(size.height)},'
          ' a finger needs 44 x 44',
      page,
    );
  }

  /// Whether a tap on [box] is what a screen reader does with [node].
  static bool _belongsTo(SemanticsNode node, RenderBox box) {
    for (RenderObject? at = box; at != null; at = at.parent) {
      final its = at.debugSemantics;
      if (its == null) continue;
      if (its.id == node.id) return true;
      if (!its.isMergedIntoParent) return false;
    }
    return false;
  }

  /// The boxes at [position] that react to a tap, the innermost first. The last
  /// is the app itself, which puts the keyboard away.
  List<RenderBox> _tapsAt(Offset position) => [
    for (final entry in tester.hitTestOnBinding(position).path)
      if (entry.target case final RenderPointerListener target
          when _reactsToTap(target))
        target,
  ];

  static bool _reactsToTap(RenderPointerListener listener) {
    final creator = listener.debugCreator;
    if (creator is! DebugCreator) return false;
    var taps = false;
    creator.element.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is RawGestureDetector) {
        taps = widget.gestures.keys.any((type) => '$type'.contains('Tap'));
      }
      // A detector builds its listener in a private widget for its semantics.
      return '${widget.runtimeType}' == '_GestureSemantics';
    });
    return taps;
  }

  /// Anything else that goes wrong at this size is a bug, not a guideline: the
  /// test fails on it whatever `hig.yaml` says.
  void _checkOverflow(
    FlutterErrorDetails details,
    String page,
    FlutterExceptionHandler? report,
  ) {
    final words = details.exceptionAsString().split('\n').first;
    final drawn = details.informationCollector
        ?.call()
        .map((node) => node.value)
        .whereType<RenderObject>()
        .firstOrNull;
    if (drawn == null || !words.contains(' overflowed by ')) {
      report?.call(details);
      return;
    }
    _add(
      'rendered_overflow',
      drawn,
      '${words.replaceFirst(RegExp(r'\.$'), '')} when the phone asks for text '
          'at twice its size',
      page,
    );
  }

  /// Flutter's textContrastGuideline guesses the color of a text from its
  /// pixels, which for small text are mostly its blurred edges, and skips every
  /// text that is read together with others. So this takes the color from the
  /// style, and only what is behind it from the pixels.
  Future<void> _checkContrast(List<RenderParagraph> texts, String page) async {
    final boundary =
        screenshotBoundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    late ByteData pixels;
    late int width;
    late int height;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      pixels = (await image.toByteData())!;
      (width, height) = (image.width, image.height);
      image.dispose();
    });
    for (final text in texts) {
      final style = _styleOf(text);
      final color = style?.color;
      if (style == null || color == null || color.a == 0) continue;
      if (_isInactive(text) || _isRecolored(text)) continue;
      final behind = _behind(text, pixels, width, height);
      if (behind == null) continue;
      final ink = Color.alphaBlend(color, behind);
      // Letters that fill their box hide what is behind them.
      if (_hex(ink) == _hex(behind)) continue;
      final (a, b) = (ink.computeLuminance(), behind.computeLuminance());
      final ratio = (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
      final size = text.textScaler.scale(style.fontSize ?? 14) * _zoomOf(text);
      final bold = (style.fontWeight ?? FontWeight.w400).value >= 700;
      final least = bold || size >= _largeText ? 3.0 : 4.5;
      if (ratio < least - 0.01) {
        final pair = '${_hex(ink)} on ${_hex(behind)}';
        _add(
          'rendered_contrast',
          text,
          '"${_wordsOf(text)}" is $pair, a contrast of '
              '${ratio.toStringAsFixed(2)}, the least is $least',
          page,
          detail: ' $pair',
        );
      }
    }
  }

  /// A disabled button may be faint: that is how it shows.
  static bool _isInactive(RenderObject drawn) {
    final creator = drawn.debugCreator;
    if (creator is! DebugCreator) return false;
    var inactive = false;
    creator.element.visitAncestorElements((element) {
      if (element.widget case Semantics(:final properties)) {
        inactive = properties.enabled == false;
      }
      return !inactive;
    });
    return inactive;
  }

  /// Whether something around [text] gives it another color than its style.
  static bool _isRecolored(RenderObject text) {
    for (var at = text.parent; at != null; at = at.parent) {
      if (at is RenderShaderMask && at.blendMode != BlendMode.dstIn) {
        return true;
      }
    }
    return false;
  }

  /// The color in and right around [text], or null when no single one is behind
  /// most of it: then its contrast differs from letter to letter.
  static Color? _behind(
    RenderParagraph text,
    ByteData pixels,
    int width,
    int height,
  ) {
    final box = MatrixUtils.transformRect(
      text.getTransformTo(null),
      Offset.zero & text.size,
    ).inflate(2).intersect(Offset.zero & Size(width * 1.0, height * 1.0));
    if (box.isEmpty) return null;
    final counts = <int, int>{};
    for (var y = box.top.floor(); y < box.bottom.floor(); y++) {
      for (var x = box.left.floor(); x < box.right.floor(); x++) {
        final rgba = pixels.getUint32((y * width + x) * 4);
        counts[rgba] = (counts[rgba] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;
    final rgba = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final all = counts.values.fold(0, (sum, count) => sum + count);
    if (rgba.value * 2 < all) return null;
    return Color(0xFF000000 | rgba.key >> 8);
  }

  /// Every text a finger could touch: not under another page, not scrolled
  /// away, and not in a preview, which is a picture.
  List<RenderParagraph> _textsOnScreen() => [
    for (final element in find.byType(RichText).hitTestable().evaluate())
      if (element.renderObject case final RenderParagraph text
          when !_isIcon(text) && !_isInvisible(text))
        text,
  ];

  static bool _isInvisible(RenderObject text) {
    for (var at = text.parent; at != null; at = at.parent) {
      final opacity = switch (at) {
        RenderOpacity(:final opacity) => opacity,
        RenderAnimatedOpacity(:final opacity) => opacity.value,
        _ => 1,
      };
      if (opacity == 0) return true;
    }
    return false;
  }

  /// Icons are drawn as a letter of their font.
  static bool _isIcon(RenderParagraph text) {
    final words = text.text.toPlainText().trim();
    return words.isEmpty || words.runes.every((rune) => rune >= 0xE000);
  }

  static TextStyle? _styleOf(RenderParagraph text) {
    TextStyle? found;
    void visit(InlineSpan span, TextStyle? inherited) {
      if (found != null || span is! TextSpan) return;
      final style = inherited?.merge(span.style) ?? span.style;
      if (span.text?.trim().isNotEmpty ?? false) found = style;
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit(text.text, null);
    return found;
  }

  static String _wordsOf(RenderParagraph text) =>
      _shortened(text.text.toPlainText());

  static String _shortened(String text) {
    final words = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    return words.length > 40 ? '${words.substring(0, 40)}...' : words;
  }

  static String _short(double value) =>
      value.toStringAsFixed(1).replaceFirst('.0', '');

  static String _hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// The program of tools/tracker_lints checks the whole of the file.
  static Map<String, String> _readSeverities() {
    final file = File('../tools/tracker_lints/hig.yaml');
    final lines = RegExp(
      r'''^(rendered_\w+): *["']?(error|warn|off)\b''',
      multiLine: true,
    ).allMatches(file.readAsStringSync());
    final severities = {for (final line in lines) line[1]!: line[2]!};
    final missing = _rules.difference(severities.keys.toSet());
    if (missing.isNotEmpty) {
      throw StateError(
        '${missing.join(', ')}: needs error, warn or off in ${file.path}',
      );
    }
    return severities;
  }
}
