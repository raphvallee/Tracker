import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show FrictionSimulation, Tolerance;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/decimal_input_formatter.dart';
import 'package:tracker/ui/core/ui/slide_up_panel.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/utils/duration_input.dart';

/// A key of [NumberKeypad]: a digit or '.', or one of the actions.
enum KeypadKey { digit, backspace, clear, sign, next, hide }

/// Applies one press of the time keypad to [controller]. The digits fill in
/// from the right (1, 3, 0 is 1:30); the first one after focusing starts the
/// time over.
void applyTimeKey(
  TextEditingController controller,
  KeypadKey key, {
  String digit = '',
}) {
  final text = controller.text;
  final selection = controller.selection;
  final replaces = selection.isValid && !selection.isCollapsed;
  final next = switch (key) {
    KeypadKey.digit => spellDuration('${replaces ? '' : text}$digit'),
    KeypadKey.backspace =>
      text.isEmpty ? '' : spellDuration(text.substring(0, text.length - 1)),
    KeypadKey.clear => '',
    KeypadKey.sign || KeypadKey.next || KeypadKey.hide => text,
  };
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: next.length),
  );
}

/// Applies one keypad press to [controller]: the typed character replaces the
/// selection (the whole value right after focusing), backspace deletes, sign
/// flips a leading minus. The result passes through the same formatter as
/// typed input.
void applyKeypadKey(
  TextEditingController controller,
  KeypadKey key, {
  String digit = '',
  bool allowNegative = false,
}) {
  final old = controller.value;
  final text = old.text;
  final selection = old.selection.isValid
      ? old.selection
      : TextSelection.collapsed(offset: text.length);
  final start = selection.start;
  final end = selection.end;
  String next;
  int caret;
  switch (key) {
    case KeypadKey.digit:
      next = text.replaceRange(start, end, digit);
      caret = start + digit.length;
    case KeypadKey.backspace:
      if (start != end) {
        next = text.replaceRange(start, end, '');
        caret = start;
      } else if (start > 0) {
        next = text.replaceRange(start - 1, start, '');
        caret = start - 1;
      } else {
        return;
      }
    case KeypadKey.sign:
      if (!allowNegative) return;
      if (text.startsWith('-')) {
        next = text.substring(1);
        caret = (end - 1).clamp(0, next.length);
      } else {
        next = '-$text';
        caret = end + 1;
      }
    case KeypadKey.clear:
      next = '';
      caret = 0;
    case KeypadKey.next:
    case KeypadKey.hide:
      return;
  }
  controller.value = DecimalInputFormatter(allowNegative: allowNegative)
      .formatEditUpdate(
        old,
        TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: caret),
        ),
      );
}

/// The steppers the Keypad and steppers and Keypad and ruler number entries
/// put in [NumberKeypad]: the value they move, how far one step goes and
/// how it reads.
class KeypadSteps {
  const KeypadSteps({
    required this.ruler,
    required this.value,
    required this.step,
    required this.what,
    required this.label,
    required this.onStep,
    this.labelEvery = 5,
    this.last,
  });

  /// A weight's steps: 2.5 kg or 5 lb, a label every 10 kg or 20 lb.
  factory KeypadSteps.weight({
    required bool ruler,
    required double value,
    required WeightUnit unit,
    required ValueChanged<int> onStep,
    double? last,
  }) => KeypadSteps(
    ruler: ruler,
    value: value,
    step: unit == WeightUnit.kilograms ? 2.5 : 5,
    what: 'weight',
    label: (value) => '${formatDecimal(value)} ${unit.symbol}',
    labelEvery: 4,
    last: last,
    onStep: onStep,
  );

  /// A rep count's steps: one rep, a label every 5. [what] names it for
  /// screen readers.
  factory KeypadSteps.reps({
    required bool ruler,
    required double value,
    required ValueChanged<int> onStep,
    String what = 'reps',
    double? last,
  }) => KeypadSteps(
    ruler: ruler,
    value: value,
    step: 1,
    what: what,
    label: (value) => value == 1 ? '1 rep' : '${formatDecimal(value)} reps',
    last: last,
    onStep: onStep,
  );

  /// A hold's steps: five seconds. They put the keypad in its time layout.
  factory KeypadSteps.time({
    required double value,
    required ValueChanged<int> onStep,
  }) => KeypadSteps(
    ruler: false,
    value: value,
    step: holdStep,
    what: _time,
    label: (value) => '${formatDecimal(value)} s',
    onStep: onStep,
  );

  static const _time = 'time';

  /// How far a step moves a hold, in seconds.
  static const double holdStep = 5;

  /// The steps of a time, which is typed on keys of its own.
  bool get isTime => what == _time;

  /// A ruler on top of the keys; false puts a rocker in their last column.
  final bool ruler;

  /// The value a step starts from: what is typed, else the placeholder.
  final double value;

  /// How far one step goes.
  final double step;

  /// What the value is, for screen readers: "weight", "reps".
  final String what;

  /// A value with its unit: "82.5 kg", "1 rep".
  final String Function(double value) label;

  /// Moves the value this many steps, down when negative: one for a tap,
  /// several at once when a drag or a fling covers them in one frame.
  final ValueChanged<int> onStep;

  /// The ruler labels a tick every this many steps: 4 for weights (10 kg,
  /// 20 lb), 5 for reps.
  final int labelEvery;

  /// Last time's value, marked on the ruler.
  final double? last;
}

/// The in-app number keypad of the Keypad number entries: big keys, a sign
/// key for assisted machines, Next and a Log button that says what it saves.
/// With [steps] it carries steppers too: a rocker in the key column, or a
/// ruler on top of the keys.
class NumberKeypad extends StatefulWidget {
  const NumberKeypad({
    super.key,
    required this.semanticsLabel,
    required this.onKey,
    required this.logLabel,
    required this.onLog,
    this.logTrailing,
    this.logKey,
    this.logLeading,
    this.allowSign = true,
    this.live = true,
    this.steps,
  });

  /// What it types, for screen readers: "Set 2 weight, in kg". On screen the
  /// field being typed in says it.
  final String semanticsLabel;
  final void Function(KeypadKey key, String digit) onKey;
  final String logLabel;

  /// The rating the set logs with, beside [logLabel].
  final String? logTrailing;

  /// What the Log button stands for (see [AccentButton.labelKey]).
  final Object? logKey;

  /// Beside the Log button (the rest clock), growing in as it arrives.
  final Widget? logLeading;
  final VoidCallback? onLog;
  final bool allowSign;

  /// The Log button in the live accent, for a running workout; false draws
  /// it in ink, for values that start nothing.
  final bool live;

  /// The steppers in the keypad, for the number entries that have them.
  final KeypadSteps? steps;

  /// Height of the panel without the bottom safe area, so pages can keep
  /// the focused row above it.
  static const double height = 356;

  /// What the ruler adds to [height].
  static const double rulerHeight = 60;

  /// [height] for [entry]'s keypad.
  static double heightOf(NumberEntry entry) =>
      entry == NumberEntry.keypadRuler ? height + rulerHeight : height;

  @override
  State<NumberKeypad> createState() => _NumberKeypadState();
}

class _NumberKeypadState extends State<NumberKeypad> {
  /// The keys, kept while they look the same: a step or a typed digit
  /// changes what is around them every frame of a drag, never the keys. They
  /// call back through [widget], so they always reach the current field.
  Widget? _keys;

  /// The room between two keys, and beside the outer ones.
  static const double _gap = 6;
  static const double _side = 12;

  /// A key is 52 px tall; its tap zone adds half the gap above and below.
  static const double _zoneHeight = 52 + _gap;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keys = null;
  }

  @override
  void didUpdateWidget(NumberKeypad oldWidget) {
    super.didUpdateWidget(oldWidget);
    final steps = widget.steps;
    final old = oldWidget.steps;
    if (widget.allowSign != oldWidget.allowSign ||
        steps?.ruler != old?.ruler ||
        steps?.what != old?.what ||
        steps?.step != old?.step ||
        steps?.label(steps.step) != old?.label(old.step)) {
      _keys = null;
    }
  }

  Widget _buildKeys(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final steps = widget.steps;
    final rocker = steps != null && !steps.ruler;
    Widget key(
      String label, {
      KeypadKey kind = KeypadKey.digit,
      IconData? icon,
      bool action = false,
      bool primary = false,
      bool enabled = true,
      String? semantics,
      EdgeInsets zone = const EdgeInsets.all(_gap / 2),
    }) {
      final background = primary
          ? colors.primary
          : action
          ? colors.background
          : colors.muted;
      final foreground = primary
          ? colors.primaryForeground
          : enabled
          ? colors.foreground
          : colors.mutedForeground;
      return FTappable(
        semanticsLabel: semantics ?? label,
        excludeSemantics: true,
        onPress: enabled ? () => widget.onKey(kind, label) : null,
        builder: (context, states, child) => AnimatedOpacity(
          duration: Motion.of(context, Motion.press),
          curve: Motion.enter,
          opacity: states.contains(FTappableVariant.pressed) ? 0.6 : 1,
          child: child,
        ),
        // The room around the key takes taps too.
        child: Container(
          margin: zone,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(10),
            border: action ? Border.all(color: colors.border) : null,
          ),
          alignment: Alignment.center,
          child: icon != null
              ? Icon(icon, color: foreground, size: 20)
              : Text(
                  label,
                  style:
                      (action || primary
                              ? theme.typography.body.sm
                              : theme.typography.body.xl)
                          .copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                            height: 1,
                          ),
                ),
        ),
      );
    }

    // The keys' zones share their edges, and the outer ones reach the
    // panel's: no tap between two keys is lost.
    const left = EdgeInsets.fromLTRB(_side, _gap / 2, _gap / 2, _gap / 2);
    const right = EdgeInsets.fromLTRB(_gap / 2, _gap / 2, _side, _gap / 2);
    Widget digit(String label, {EdgeInsets? zone}) =>
        key(label, zone: zone ?? const EdgeInsets.all(_gap / 2));
    Widget backspace() => key(
      '',
      kind: KeypadKey.backspace,
      icon: FLucideIcons.delete,
      action: true,
      semantics: 'Delete',
      zone: right,
    );
    Widget sign({EdgeInsets? zone}) => key(
      '±',
      kind: KeypadKey.sign,
      action: true,
      enabled: widget.allowSign,
      semantics: 'Negative weight',
      zone: zone ?? const EdgeInsets.all(_gap / 2),
    );
    Widget next() =>
        key('Next', kind: KeypadKey.next, primary: true, zone: right);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Three columns of 5 and one of 6, between the gaps and the sides.
        final unit = (constraints.maxWidth - 2 * _side - 3 * _gap) / 21;
        final first = _side + 5 * unit + _gap / 2;
        final middle = 5 * unit + _gap;
        final last = _gap / 2 + 6 * unit + _side;
        Widget row(List<Widget> keys, [List<double>? widths]) => Row(
          children: <Widget>[
            for (final (i, k) in keys.indexed)
              SizedBox(
                width: (widths ?? [first, middle, middle, last])[i],
                height: _zoneHeight,
                child: k,
              ),
          ],
        );
        // Two rows of three keys beside one key as tall as both.
        Widget block(List<Widget> top, List<Widget> bottom, Widget side) => Row(
          children: <Widget>[
            SizedBox(
              width: first + 2 * middle,
              child: Column(children: <Widget>[row(top), row(bottom)]),
            ),
            SizedBox(width: last, height: 2 * _zoneHeight, child: side),
          ],
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: rocker
              ? <Widget>[
                  row([
                    digit('1', zone: left),
                    digit('2'),
                    digit('3'),
                    backspace(),
                  ]),
                  block(
                    [digit('4', zone: left), digit('5'), digit('6')],
                    [digit('7', zone: left), digit('8'), digit('9')],
                    Padding(
                      padding: right,
                      child: _Rocker(
                        what: steps.what,
                        stepLabel: steps.label(steps.step),
                        onStep: (count) => widget.steps?.onStep(count),
                      ),
                    ),
                  ),
                  if (steps.isTime)
                    // A time has no dot and no sign: its zero takes the room.
                    row(
                      [
                        key(
                          'Clear',
                          kind: KeypadKey.clear,
                          action: true,
                          zone: left,
                        ),
                        digit('0'),
                        digit('00', zone: right),
                      ],
                      [first, 2 * middle, last],
                    )
                  else
                    row([digit('.', zone: left), digit('0'), sign(), next()]),
                ]
              : <Widget>[
                  row([
                    digit('1', zone: left),
                    digit('2'),
                    digit('3'),
                    backspace(),
                  ]),
                  row([
                    digit('4', zone: left),
                    digit('5'),
                    digit('6'),
                    sign(zone: right),
                  ]),
                  block(
                    [digit('7', zone: left), digit('8'), digit('9')],
                    [
                      digit('.', zone: left),
                      digit('0'),
                      key(
                        '',
                        kind: KeypadKey.hide,
                        icon: FLucideIcons.chevronDown,
                        action: true,
                        semantics: 'Close keypad',
                      ),
                    ],
                    next(),
                  ),
                ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final steps = widget.steps;
    final rocker = steps != null && !steps.ruler;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticsLabel,
      child: Container(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(top: BorderSide(color: colors.border)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 24,
              offset: Offset(0, -6),
              spreadRadius: -12,
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: rocker ? 44 : 21,
                  child: Stack(
                    children: <Widget>[
                      const Positioned(
                        top: 8,
                        left: 0,
                        right: 0,
                        child: Center(child: _GrabHandle()),
                      ),
                      if (rocker)
                        // The rocker takes the close key's place: it moves
                        // up here.
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: FTappable(
                            semanticsLabel: 'Close keypad',
                            excludeSemantics: true,
                            onPress: () => widget.onKey(KeypadKey.hide, ''),
                            child: SizedBox(
                              width: 68,
                              height: 44,
                              child: Icon(
                                FLucideIcons.chevronDown,
                                size: 18,
                                color: colors.foreground,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (steps != null && steps.ruler) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _side),
                    child: _Ruler(steps: steps, live: widget.live),
                  ),
                  const SizedBox(height: 8 - _gap / 2),
                ],
                // Painted once: what changes is around them.
                _keys ??= RepaintBoundary(child: _buildKeys(context)),
                const SizedBox(height: 10 - _gap / 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _side),
                  child: widget.live
                      ? Row(
                          children: <Widget>[
                            AnimatedReveal(
                              axis: Axis.horizontal,
                              child: widget.logLeading == null
                                  ? null
                                  : Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: widget.logLeading,
                                    ),
                            ),
                            Expanded(
                              child: AccentButton(
                                large: true,
                                prefix: widget.logLeading == null
                                    ? FLucideIcons.check
                                    : null,
                                label: widget.logLabel,
                                labelKey: widget.logKey,
                                trailing: widget.logTrailing,
                                onPress: widget.onLog,
                              ),
                            ),
                          ],
                        )
                      : FButton(
                          size: .lg,
                          onPress: widget.onLog,
                          prefix: const Icon(FLucideIcons.check),
                          child: Text(widget.logLabel),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar a thumb drags the keypad down by, darker and wider while it does.
class _GrabHandle extends StatelessWidget {
  const _GrabHandle();

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    Widget bar(bool dragged) => AnimatedContainer(
      duration: Motion.of(context, Motion.press),
      curve: Motion.enter,
      width: dragged ? 44 : 36,
      height: 4,
      decoration: BoxDecoration(
        color: dragged
            ? colors.foreground
            : colors.mutedForeground.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(2),
      ),
    );
    final panel = context.findAncestorStateOfType<SlideUpPanelState>();
    if (panel == null) return bar(false);
    return ValueListenableBuilder<bool>(
      valueListenable: panel.dragging,
      builder: (context, dragged, _) => bar(dragged),
    );
  }
}

/// A step control of the keypad: a tap steps once, a hold repeats.
class _StepPress extends StatefulWidget {
  const _StepPress({
    required this.what,
    required this.onStep,
    required this.direction,
    required this.builder,
  });

  /// What it steps, for screen readers.
  final String what;
  final ValueChanged<int> onStep;
  final int direction;
  final Widget Function(BuildContext context, bool pressed) builder;

  @override
  State<_StepPress> createState() => _StepPressState();
}

class _StepPressState extends State<_StepPress> {
  Timer? _repeat;
  bool _pressed = false;

  // Read at each step: the keypad is rebuilt with the new value.
  void _step() => widget.onStep(widget.direction);

  void _press(bool pressed) {
    if (_pressed != pressed && mounted) setState(() => _pressed = pressed);
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
    _press(false);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label:
        '${widget.direction > 0 ? 'Increase' : 'Decrease'} '
        '${widget.what}',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(true),
      onTapCancel: () => _press(false),
      onTap: () {
        _press(false);
        _step();
      },
      onLongPressStart: (_) {
        _press(true);
        _repeat?.cancel();
        _repeat = Timer.periodic(
          const Duration(milliseconds: 120),
          (_) => _step(),
        );
      },
      onLongPressEnd: (_) => _stop(),
      onLongPressCancel: _stop,
      child: widget.builder(context, _pressed),
    ),
  );
}

/// The Keypad and steppers rocker, as tall as two keys: + on top, - below,
/// the step between. A drag along it steps every 14 px, up adds.
class _Rocker extends StatefulWidget {
  const _Rocker({
    required this.what,
    required this.stepLabel,
    required this.onStep,
  });

  final String what;

  /// How far one step goes: "2.5 kg".
  final String stepLabel;
  final ValueChanged<int> onStep;

  @override
  State<_Rocker> createState() => _RockerState();
}

class _RockerState extends State<_Rocker> {
  double _scrubbed = 0;

  void _scrub(double dy) {
    _scrubbed += dy;
    final moved = (_scrubbed / 14).truncate();
    if (moved == 0) return;
    _scrubbed -= moved * 14;
    widget.onStep(-moved);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    Widget half(int direction) => Expanded(
      child: _StepPress(
        what: widget.what,
        onStep: widget.onStep,
        direction: direction,
        builder: (context, pressed) => ColoredBox(
          color: pressed ? colors.muted : colors.background,
          child: Center(
            child: Icon(
              direction > 0 ? FLucideIcons.plus : FLucideIcons.minus,
              size: 22,
              color: colors.foreground,
            ),
          ),
        ),
      ),
    );
    return GestureDetector(
      onVerticalDragStart: (_) => _scrubbed = 0,
      onVerticalDragUpdate: (details) => _scrub(details.delta.dy),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                half(1),
                Container(height: 1, color: colors.border),
                half(-1),
              ],
            ),
            IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: colors.border),
                ),
                child: Text(
                  widget.stepLabel,
                  maxLines: 1,
                  style: theme.typography.body.xs3.copyWith(
                    color: colors.mutedForeground,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Keypad and ruler ruler: a tick per step sliding under a fixed index,
/// last time's value marked on it. A drag moves it a step every
/// [_Ruler.spacing] px and a fling carries on; the round buttons at its
/// ends step once.
class _Ruler extends StatefulWidget {
  const _Ruler({required this.steps, required this.live});

  final KeypadSteps steps;
  final bool live;

  static const double spacing = 12;
  static const double height = 72;

  @override
  State<_Ruler> createState() => _RulerState();
}

class _RulerState extends State<_Ruler> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onMotion);

  /// How far the ruler is dragged past the value, in steps: under half of
  /// one, as every half step crossed steps the value. The ticks repaint from
  /// it: between two steps nothing is rebuilt.
  final ValueNotifier<double> _carry = ValueNotifier(0);
  final _RulerLabels _labels = _RulerLabels();
  double _lastMotion = 0;

  /// The motion is easing the carry back to the value's tick, not
  /// carrying a fling.
  bool _settling = false;

  @override
  void didUpdateWidget(covariant _Ruler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.steps.what != widget.steps.what) {
      // Another value: start it on its own tick.
      _motion.stop();
      _settling = false;
      _carry.value = 0;
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    _carry.dispose();
    _labels.dispose();
    super.dispose();
  }

  bool get _instant => MediaQuery.disableAnimationsOf(context);

  void _move(double steps) {
    var carry = _carry.value + steps;
    // All the steps a move covers at once: the page works them out once.
    final moved = carry >= 0.5
        ? (carry + 0.5).floor()
        : carry <= -0.5
        ? (carry - 0.5).ceil()
        : 0;
    carry -= moved;
    _carry.value = carry;
    if (moved == 0) return;
    widget.steps.onStep(moved);
    HapticFeedback.selectionClick();
  }

  void _onMotion() {
    final value = _motion.value;
    if (_settling) {
      _carry.value = value;
      return;
    }
    final delta = value - _lastMotion;
    _lastMotion = value;
    _move(delta);
  }

  void _onDragStart(DragStartDetails details) {
    _motion.stop();
    _settling = false;
  }

  void _onDragEnd(DragEndDetails details) {
    // Steps per second, capped so a fling stays within reach of the eye.
    final velocity = (-details.velocity.pixelsPerSecond.dx / _Ruler.spacing)
        .clamp(-80.0, 80.0);
    if (velocity.abs() < 6 || _instant) {
      _settle();
      return;
    }
    _settling = false;
    _lastMotion = 0;
    _motion.value = 0;
    _motion
        .animateWith(
          FrictionSimulation(
            0.02,
            0,
            velocity,
            tolerance: const Tolerance(velocity: 0.5),
          ),
        )
        .whenComplete(_settle);
  }

  /// Eases the ruler onto the value's tick.
  void _settle() {
    if (!mounted) return;
    if (_instant) {
      _carry.value = 0;
      return;
    }
    _settling = true;
    _motion.value = _carry.value;
    _motion.animateTo(
      0,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    final steps = widget.steps;
    final mark = widget.live ? accents.live : colors.foreground;
    final onMark = widget.live ? accents.liveForeground : colors.background;
    final labelStyle = theme.typography.body.xs3.copyWith(
      color: colors.mutedForeground,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget end(int direction) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _StepPress(
        what: steps.what,
        onStep: steps.onStep,
        direction: direction,
        builder: (context, pressed) => Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pressed ? colors.muted : colors.background,
            border: Border.all(color: colors.border),
          ),
          child: Icon(
            direction > 0 ? FLucideIcons.plus : FLucideIcons.minus,
            size: 18,
            color: colors.foreground,
          ),
        ),
      ),
    );

    final readout = steps.label(steps.value);
    final ruler = Semantics(
      slider: true,
      label: 'Drag to change the ${steps.what}',
      value: readout,
      increasedValue: steps.label(steps.value + steps.step),
      decreasedValue: steps.label(steps.value - steps.step),
      onIncrease: () => steps.onStep(1),
      onDecrease: () => steps.onStep(-1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: (details) =>
            _move(-details.delta.dx / _Ruler.spacing),
        onHorizontalDragEnd: _onDragEnd,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _RulerPainter(
                    value: steps.value,
                    carry: _carry,
                    step: steps.step,
                    labelEvery: steps.labelEvery,
                    last: steps.last,
                    tick: colors.mutedForeground,
                    lastTick: colors.foreground,
                    background: colors.background,
                    labels: _labels,
                    labelStyle: labelStyle,
                    lastStyle: labelStyle.copyWith(
                      color: colors.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 22,
              bottom: 18,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  width: 2,
                  decoration: BoxDecoration(
                    color: mark,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: mark,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      readout,
                      maxLines: 1,
                      style: theme.typography.body.xs.copyWith(
                        color: onMark,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // A step repaints the ruler, not the keys under it.
    return RepaintBoundary(
      child: SizedBox(
        height: _Ruler.height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            end(-1),
            const SizedBox(width: 6),
            Expanded(child: ruler),
            const SizedBox(width: 6),
            end(1),
          ],
        ),
      ),
    );
  }
}

/// The ruler's laid out labels, by text and style: a drag draws the same few
/// every frame.
class _RulerLabels {
  final Map<(String, TextStyle), TextPainter> _painters = {};

  TextPainter of(String text, TextStyle style) {
    // More than a screen of them, however far the ruler goes.
    if (_painters.length > 80) dispose();
    return _painters[(text, style)] ??= TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void dispose() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }
}

/// The ruler's ticks around [value] and [carry], the value under its centre:
/// long and labelled every [labelEvery] steps, half as long halfway between, and
/// last time's value in ink. They fade out towards the ends, under the
/// keypad's own [background] (a mask would draw them in a layer of their own
/// first, every frame).
class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.value,
    required this.carry,
    required this.step,
    required this.labelEvery,
    required this.last,
    required this.tick,
    required this.lastTick,
    required this.background,
    required this.labels,
    required this.labelStyle,
    required this.lastStyle,
  }) : super(repaint: carry);

  final double value;

  /// How far it is dragged past [value], in steps.
  final ValueListenable<double> carry;
  final double step;
  final int labelEvery;
  final double? last;
  final Color tick;
  final Color lastTick;
  final Color background;
  final _RulerLabels labels;
  final TextStyle labelStyle;
  final TextStyle lastStyle;

  /// Where the ticks stand.
  static const double baseline = 52;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = _Ruler.spacing;
    final centre = size.width / 2;
    final position = value + carry.value * step;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    double xOf(double value) => centre + (value - position) / step * spacing;

    void label(String text, double x, TextStyle style) {
      final painter = labels.of(text, style);
      painter.paint(canvas, Offset(x - painter.width / 2, baseline + 5));
    }

    final minor = Paint()
      ..color = tick.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final major = Paint()
      ..color = tick
      ..strokeWidth = 1.5;
    final half = labelEvery.isEven ? labelEvery ~/ 2 : null;
    final lastX = last == null ? null : xOf(last!);
    final reach = centre / spacing + 1;
    final first = (position / step - reach).floor();
    final end = (position / step + reach).ceil();
    for (var i = first; i <= end; i++) {
      final x = xOf(i * step);
      final long = i % labelEvery == 0;
      final length = long
          ? 20.0
          : half != null && i % half == 0
          ? 14.0
          : 9.0;
      canvas.drawLine(
        Offset(x, baseline - length),
        Offset(x, baseline),
        long ? major : minor,
      );
      // Last time's label wins the room around it.
      if (long && (lastX == null || (x - lastX).abs() > 30)) {
        label(formatDecimal(i * step), x, labelStyle);
      }
    }
    if (lastX != null && lastX > -40 && lastX < size.width + 40) {
      canvas.drawLine(
        Offset(lastX, baseline - 26),
        Offset(lastX, baseline),
        Paint()
          ..color = lastTick
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      label('last ${formatDecimal(last!)}', lastX, lastStyle);
    }
    final clear = background.withValues(alpha: 0);
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [background, clear, clear, background],
          stops: const [0, 0.22, 0.78, 1],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.carry != carry ||
      oldDelegate.background != background ||
      oldDelegate.step != step ||
      oldDelegate.labelEvery != labelEvery ||
      oldDelegate.last != last ||
      oldDelegate.tick != tick ||
      oldDelegate.lastTick != lastTick ||
      oldDelegate.labelStyle != labelStyle ||
      oldDelegate.lastStyle != lastStyle;
}

/// The bar the Phone keyboard number entry shows on top of the keyboard,
/// which covers the page's Log button: sign, Next and Log.
class KeyboardToolbar extends StatelessWidget {
  const KeyboardToolbar({
    super.key,
    required this.onSign,
    required this.onNext,
    required this.logLabel,
    required this.onLog,
    this.logTrailing,
    this.logKey,
    this.leading,
    this.live = true,
  });

  final VoidCallback? onSign;
  final VoidCallback onNext;
  final String logLabel;

  /// The rating the set logs with, beside [logLabel].
  final String? logTrailing;

  /// What the Log button stands for (see [AccentButton.labelKey]).
  final Object? logKey;

  /// After the sign key (the rest clock), growing in as it arrives. Log
  /// drops its tick for it, so its label keeps the room.
  final Widget? leading;
  final VoidCallback? onLog;

  /// The Log button in the live accent; false draws it in ink.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: <Widget>[
          FButton(
            variant: .outline,
            size: .sm,
            mainAxisSize: .min,
            onPress: onSign,
            semanticsTooltip: 'Negative weight',
            child: const Text('±'),
          ),
          AnimatedReveal(
            axis: Axis.horizontal,
            child: leading == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: leading,
                  ),
          ),
          // Log takes most of the free room, so the gap before Next stays
          // small and shrinks smoothly while the rest clock grows in.
          const Spacer(),
          FButton(
            variant: .outline,
            size: .sm,
            mainAxisSize: .min,
            onPress: onNext,
            child: const Text('Next'),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 6,
            child: live
                ? AccentButton(
                    prefix: leading == null ? FLucideIcons.check : null,
                    label: logLabel,
                    labelKey: logKey,
                    trailing: logTrailing,
                    onPress: onLog,
                  )
                : FButton(
                    onPress: onLog,
                    prefix: const Icon(FLucideIcons.check),
                    child: Text(logLabel),
                  ),
          ),
        ],
      ),
    );
  }
}
