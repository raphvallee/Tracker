import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/motion.dart';

const double kKeyboardRevealGap = 40;

/// Height of the on-screen keyboard (the bottom view inset).
///
/// Both shell Scaffolds (`main.dart` FScaffold and the HomePage Scaffold)
/// opt out of `resizeToAvoidBottomInset`, so the shell (app bar, tab bar,
/// backgrounds) never jumps when the keyboard opens; the keyboard simply
/// overlays it. Scrollables that host text fields instead end with a
/// [KeyboardRoom], so the focused field and trailing actions have the scroll
/// room to move above the keyboard.
///
/// It changes on every frame of the keyboard moving, and whatever reads it
/// builds again each time: read it in the smallest widget that needs it, never
/// in a page's own build.
double keyboardInsetOf(BuildContext context) =>
    MediaQuery.viewInsetsOf(context).bottom;

double keyboardClearanceOf(BuildContext context) =>
    keyboardInsetOf(context) + kKeyboardRevealGap;

/// The screen's insets as they are now, for a callback that measures. Unlike
/// `MediaQuery.of`, asking does not build [context] again with every frame of
/// the keyboard from then on.
MediaQueryData mediaNow(BuildContext context) =>
    context.getInheritedWidgetOfExactType<MediaQuery>()!.data;

/// The last sliver of a page with text fields: the room to scroll them above
/// the keyboard ([keyboardClearanceOf]). Only this builds and lays out again
/// as the keyboard moves, not the page over it.
class KeyboardRoom extends StatelessWidget {
  const KeyboardRoom({super.key, this.onlyWhileUp = false});

  /// Takes no room at all while the keyboard is down.
  final bool onlyWhileUp;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(
      height: onlyWhileUp && keyboardInsetOf(context) == 0
          ? 0
          : keyboardClearanceOf(context),
    ),
  );
}

/// The room under a page whose numbers are typed on the app's keypad or on
/// the phone's keyboard. The keypad's opens at once, so the focused row can be
/// scrolled above it, and closes as the keypad slides away, so a page scrolled
/// to its end settles instead of jumping. Like [KeyboardRoom], only this
/// follows the keyboard.
class EntryRoom extends StatelessWidget {
  const EntryRoom({
    super.key,
    required this.keypad,
    required this.gap,
    required this.atRest,
    this.padding = EdgeInsets.zero,
    required this.child,
  });

  /// How tall the keypad is while it is open, null otherwise.
  final double? keypad;

  /// What stays free over the phone's keyboard.
  final double gap;

  /// The room with neither of them up.
  final double atRest;

  /// Around [child], besides the room under it.
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboard = keypad == null ? keyboardInsetOf(context) : 0.0;
    final room = switch (keypad) {
      final keypad? => keypad + 24,
      null when keyboard > 0 => keyboard + gap,
      null => atRest,
    };
    return AnimatedPadding(
      duration: keypad != null || keyboard > 0
          ? Duration.zero
          : Motion.of(context, Motion.keypadOut),
      curve: Motion.leave,
      padding: padding.copyWith(bottom: room),
      child: child,
    );
  }
}

/// An overlay's panel along the bottom of the screen, riding on the phone's
/// keyboard when it [rides].
class OnKeyboard extends StatelessWidget {
  const OnKeyboard({super.key, required this.rides, required this.child});

  final bool rides;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: rides ? keyboardInsetOf(context) : 0,
    child: child,
  );
}

/// A page whose bottom edge rides on the phone's keyboard, for one with a dock
/// that is pressed while a name is typed. Only this builds again as the
/// keyboard moves, not [child].
class AboveKeyboard extends StatefulWidget {
  const AboveKeyboard({super.key, required this.child});

  final Widget child;

  /// How far the keyboard has lifted the page's bottom edge now.
  static double riseOf(BuildContext context) =>
      context.findAncestorStateOfType<_AboveKeyboardState>()?._rise ?? 0;

  @override
  State<AboveKeyboard> createState() => _AboveKeyboardState();
}

class _AboveKeyboardState extends State<AboveKeyboard> {
  /// What the keyboard covers before it reaches the page: the bottom bar.
  double _under = 0;
  double _rise = 0;

  void _measure(Duration _) {
    if (!mounted) return;
    final page = context.findRenderObject()! as RenderBox;
    final bottom = page.localToGlobal(Offset(0, page.size.height)).dy;
    final under = math.max(0.0, mediaNow(context).size.height - bottom);
    if ((under - _under).abs() > 0.5) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = keyboardInsetOf(context);
    // After every layout under a keyboard: the first one of a page that is
    // sliding in is not its last ([OpeningFrames]).
    SchedulerBinding.instance.addPostFrameCallback(_measure);
    _rise = math.max(0, keyboard - _under);
    return Padding(
      padding: EdgeInsets.only(bottom: _rise),
      child: widget.child,
    );
  }
}

/// The scroll padding of a number field: it is revealed clear of what types
/// it. Only the field typed in follows the keyboard.
class FieldRoom extends StatelessWidget {
  const FieldRoom({
    super.key,
    required this.keypad,
    required this.focusNode,
    required this.builder,
  });

  /// How tall the app's keypad is, null when the phone's keyboard types.
  final double? keypad;
  final FocusNode focusNode;
  final Widget Function(EdgeInsets scrollPadding) builder;

  @override
  Widget build(BuildContext context) => builder(
    EdgeInsets.only(
      bottom: switch (keypad) {
        final keypad? => keypad + 40,
        null when focusNode.hasFocus => keyboardInsetOf(context) + 120,
        null => 120,
      },
    ),
  );
}

/// Hides the phone's keyboard once a finger drags up or down over [child]: on
/// what scrolls, and where nothing does. What was typed stays. The app's own
/// keypad and a keyboard on a desk take no room on the screen, so they keep
/// the focus.
///
/// Wraps the whole app in `MyApp`'s builder, so no page opts in. Not the scroll
/// views' `keyboardDismissBehavior`: that one also answers a long text scrolled
/// sideways in its field, closes the app's keypad too, and does nothing on a
/// page too short to scroll.
class KeyboardDismiss extends StatelessWidget {
  const KeyboardDismiss({
    super.key,
    this.slop = kPanSlop + 4,
    required this.child,
  });

  /// How far a finger goes where nothing scrolls. The default is further than
  /// any other drag needs, so a text selection's handles keep theirs.
  final double slop;
  final Widget child;

  static void _hide() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  Widget build(BuildContext context) {
    // Not MediaQuery: a sheet takes the keyboard out of its own.
    final view = View.of(context);
    return NotificationListener<ScrollStartNotification>(
      onNotification: (start) {
        if (start.dragDetails != null &&
            start.metrics.axis == Axis.vertical &&
            view.viewInsets.bottom > 0 &&
            // A long note scrolls in its own field.
            start.context?.findAncestorStateOfType<EditableTextState>() ==
                null) {
          _hide();
        }
        return false;
      },
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          _KeyboardDrag: GestureRecognizerFactoryWithHandlers<_KeyboardDrag>(
            _KeyboardDrag.new,
            (drag) => drag
              ..view = view
              ..gestureSettings = DeviceGestureSettings(touchSlop: slop)
              ..onStart = (_) => _hide(),
          ),
        },
        child: child,
      ),
    );
  }
}

/// A drag that only exists while the keyboard is up.
class _KeyboardDrag extends VerticalDragGestureRecognizer {
  _KeyboardDrag()
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      );

  late FlutterView view;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      view.viewInsets.bottom > 0 && super.isPointerAllowed(event);
}

/// Keeps the focused text field [kKeyboardRevealGap] above the on-screen
/// keyboard: on every frame of the keyboard opening, and when focus moves to
/// another field while it is up.
///
/// Flutter reveals a focused caret only until it clears its scrollable's
/// bounds. Since the shell does not resize for the keyboard, those bounds
/// still end at the screen bottom, behind the keyboard, so on its own a field
/// near the bottom stays hidden. This scrolls the field's vertical
/// scrollables just enough to lift it above the keyboard; the padding from
/// [keyboardClearanceOf] gives a page the scroll room. It only ever scrolls
/// further than the field's own reveal (a field with a larger
/// `scrollPadding` keeps its spot), and it rebuilds nothing, so the keyboard
/// animation stays as cheap as the frames around it.
///
/// Wraps the whole app in `MyApp`'s builder, so every route (tab roots,
/// pushed pages, bottom sheets) gets it without each field opting in. A
/// bottom sheet already rides up with the keyboard, so there it does nothing.
class KeyboardReveal extends StatefulWidget {
  const KeyboardReveal({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardReveal> createState() => _KeyboardRevealState();
}

class _KeyboardRevealState extends State<KeyboardReveal>
    with WidgetsBindingObserver {
  double _inset = 0;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChange);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  FlutterView get _view => View.of(context);

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = _view;
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    final opening = inset > _inset;
    _inset = inset;
    if (opening) _schedule();
  }

  void _onFocusChange() {
    if (_inset > 0) _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _reveal())
      ..ensureVisualUpdate();
  }

  /// Measures right after layout, then scrolls in a microtask: it runs once
  /// every post-frame callback has, including the caret reveal the field
  /// schedules for the same frame, so this one never gets undone.
  void _reveal() {
    _scheduled = false;
    if (!mounted || _inset <= 0) return;
    final field = FocusManager.instance.primaryFocus?.context;
    // Only a text field brings up the keyboard; EditableText holds its
    // FocusNode in a Focus right under it.
    if (field == null ||
        !field.mounted ||
        field.findAncestorStateOfType<EditableTextState>() == null) {
      return;
    }
    final box = field.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final view = _view;
    final keyboardTop =
        view.physicalSize.height / view.devicePixelRatio - _inset;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    var overlap = bottom + kKeyboardRevealGap - keyboardTop;
    final targets = <(ScrollPosition, double)>[];
    var scrollable = _verticalScrollableAbove(field);
    while (overlap > 0 && scrollable != null) {
      final position = scrollable.position;
      final sign = position.axisDirection == AxisDirection.up ? -1 : 1;
      final target = (position.pixels + sign * overlap).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      overlap -= (target - position.pixels).abs();
      targets.add((position, target));
      scrollable = _verticalScrollableAbove(scrollable.context);
    }
    if (targets.isEmpty) return;
    scheduleMicrotask(() {
      for (final (position, target) in targets) {
        if (!position.hasPixels) continue;
        final further = position.axisDirection == AxisDirection.up
            ? target < position.pixels
            : target > position.pixels;
        if (further) position.jumpTo(target);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The nearest vertical [Scrollable] above [context], skipping a text
/// field's own horizontal one. Looked up without a dependency: this runs
/// outside any build.
ScrollableState? _verticalScrollableAbove(BuildContext context) {
  var state = context.findAncestorStateOfType<ScrollableState>();
  while (state != null &&
      axisDirectionToAxis(state.axisDirection) != Axis.vertical) {
    state = state.context.findAncestorStateOfType<ScrollableState>();
  }
  return state;
}
