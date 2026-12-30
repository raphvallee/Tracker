import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';

/// Opens [destination] on a page that slides in. It stays off the screen for
/// [offScreen] frames: a page that takes longer to build than one frame has
/// asks for as many as it takes ([OpeningFrames.isFirst]), so it is whole when
/// it is first seen.
Future<T?> pushTo<T>(
  BuildContext context,
  Widget destination, {
  int offScreen = 1,
}) {
  final Color backgroundColor = context.theme.colors.background;
  return Navigator.of(context).push<T>(
    _createRoute(
      backgroundColor,
      destination,
      Motion.reduced(context),
      offScreen: offScreen,
    ),
  );
}

/// Replaces the current page with [destination], sliding in like [pushTo].
Future<T?> replaceWith<T>(BuildContext context, Widget destination) {
  final Color backgroundColor = context.theme.colors.background;
  return Navigator.of(context).pushReplacement<T, Object?>(
    _createRoute(backgroundColor, destination, Motion.reduced(context)),
  );
}

/// Closes the page or sheet of [context], with [result], after a wait. It is
/// still mounted while it slides out and while another one covers it, and a
/// plain pop would then close the page on top, with a result meant for this
/// one.
void closeOwnRoute(BuildContext context, [Object? result]) {
  if (!context.mounted) return;
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  if (route.isCurrent) {
    Navigator.of(context).pop(result);
  } else {
    Navigator.of(context).removeRoute(route, result);
  }
}

/// The first page of a navigator, which nothing closes. A row or an answer that
/// is activated twice before a frame, as a screen reader can, would close it
/// after the page or sheet it is on, and leave an empty screen.
class FirstPageRoute extends MaterialPageRoute<void> {
  FirstPageRoute({required super.builder, super.settings});

  @override
  bool didPop(void result) => willHandlePopInternally && super.didPop(result);
}

/// The sliding route [pushTo] uses, for pushing on another navigator. With
/// [atOnce] the page is there without sliding in: it was before it was seen.
Route<T> slideRoute<T>(
  BuildContext context,
  Widget destination, {
  bool atOnce = false,
}) => _createRoute(
  context.theme.colors.background,
  destination,
  Motion.reduced(context),
  atOnce: atOnce,
);

Route<T> _createRoute<T>(
  Color backgroundColor,
  Widget destination,
  bool reduced, {
  int offScreen = 1,
  bool atOnce = false,
}) => _SlideRoute<T>(
  background: backgroundColor,
  destination: destination,
  reduced: reduced,
  offScreen: offScreen,
  atOnce: atOnce,
);

/// A page slides in from the side like a panel (M11): it eases into place
/// over 240 ms and leaves faster, over 170 ms. With reduced motion it is
/// there at once.
///
/// On iOS it also goes back with a swipe toward the trailing edge (M14),
/// started on the leading edge or anywhere on the page: the page follows the
/// finger, the one under it shows through, and on release it leaves or
/// settles back from the finger's speed. A page that asks before it closes
/// (a [PopScope] that refuses) resists the swipe and asks instead.
class _SlideRoute<T> extends PageRoute<T> {
  _SlideRoute({
    required this.background,
    required this.destination,
    required this.reduced,
    required this.offScreen,
    required this.atOnce,
  });

  final Color background;
  final Widget destination;
  final bool reduced;
  final int offScreen;
  final bool atOnce;

  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: offScreen > 1 ? _LateStart(navigator!, offScreen) : navigator!,
  );

  /// A release this fast, in page widths per second, decides on its own.
  static const double _flingVelocity = 1;

  /// How far a guarded page gives way, as a share of its width, at most.
  static const double _guardedGive = 0.3;

  @override
  Duration get transitionDuration =>
      reduced || atOnce ? Duration.zero : Motion.panelIn;

  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : Motion.panelOut;

  /// The page underneath fades into the background as this one slides over
  /// it, and back out as this one leaves.
  @override
  Color? get barrierColor => background;

  /// While a finger drags the page, the one underneath comes through as soon
  /// as the page starts to move, so the swipe shows where it goes.
  @override
  Curve get barrierCurve => _swiping ? Motion.exit : super.barrierCurve;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      // Opaque routes ignore the barrier color, so the destination must paint
      // the background itself or the body renders black. It reads the theme
      // here, not [background], so a page open while the theme changes
      // (Settings, where it is picked) follows it.
      OpeningFrames(
        split: true,
        child: ColoredBox(
          color: context.theme.colors.background,
          child: destination,
        ),
      );

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: animation!,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );

  static final Animatable<Offset> _fromSide = Tween<Offset>(
    begin: const Offset(1, 0),
    end: Offset.zero,
  );

  late final Animation<Offset> _slide = _curved.drive(_fromSide);

  /// What the finger drags: the page stays under it, no curve.
  late final Animation<Offset> _underFinger = animation!.drive(_fromSide);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: popGestureInProgress ? _underFinger : _slide,
    textDirection: Directionality.of(context),
    child: defaultTargetPlatform == TargetPlatform.iOS
        ? _BackSwipeDetector(route: this, child: child)
        : child,
  );

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  // The back swipe. It drives [controller], so it lives on the route.

  /// From the first drag until the page has settled.
  bool _swiping = false;

  /// How far the finger has dragged the page, as a share of its width.
  double _travel = 0;

  /// The page asks before it closes: the swipe resists, then asks.
  bool _guarded = false;

  /// Whether a back swipe may start now: the page is in place over another
  /// one and nothing else (a swipe still settling, an inner history) is
  /// going on.
  bool get _canSwipe {
    final navigator = this.navigator;
    return navigator != null &&
        isCurrent &&
        !isFirst &&
        !willHandlePopInternally &&
        animation!.isCompleted &&
        !navigator.userGestureInProgress;
  }

  void _startSwipe() {
    _swiping = true;
    _travel = 0;
    _guarded = popDisposition == RoutePopDisposition.doNotPop;
    navigator!.didStartUserGesture();
    // The barrier takes its swipe curve.
    changedInternalState();
  }

  /// [delta] is the finger's move toward the trailing edge, as a share of
  /// the page's width.
  void _updateSwipe(double delta) {
    // Navigated away mid-swipe: the navigator moves the page now.
    if (!isCurrent) return;
    _travel = (_travel + delta).clamp(0.0, 1.0);
    final shown = _guarded
        ? _guardedGive * (1 - math.exp(-_travel / _guardedGive))
        : _travel;
    controller!.value = 1 - shown;
  }

  /// [velocity] is the finger's speed toward the trailing edge, in page
  /// widths per second.
  void _endSwipe(double velocity) {
    final controller = this.controller!;
    final bool wantsOut;
    if (!isCurrent) {
      // Navigated away mid-swipe: finish whichever way the stack went.
      wantsOut = !isActive;
    } else if (velocity.abs() >= _flingVelocity) {
      wantsOut = velocity > 0;
    } else {
      wantsOut = _travel > 0.5;
    }
    final leaves = wantsOut && (!_guarded || !isCurrent);
    final asks = wantsOut && _guarded && isCurrent;
    // Popping starts the leaving motion; the settle below takes it over
    // from where the finger let go.
    if (leaves && isCurrent) navigator!.pop();

    final target = leaves ? 0.0 : 1.0;
    if (controller.value != target) {
      if (reduced) {
        controller.value = target;
      } else {
        // A spring from the finger's speed, so the page carries on as it was
        // moving and never restarts from rest on a curve. Its velocity is in
        // controller units: toward 0 is out.
        final speed = -velocity;
        controller.fling(
          velocity: leaves ? math.min(speed, -0.01) : math.max(speed, 0.01),
        );
      }
    }
    if (controller.isAnimating) {
      late final AnimationStatusListener settled;
      settled = (status) {
        if (status.isAnimating) return;
        controller.removeStatusListener(settled);
        _stopSwipe();
      };
      controller.addStatusListener(settled);
    } else {
      _stopSwipe();
    }
    // The page's own guard asks (a dialog, say) and closes it if it may.
    if (asks) navigator!.maybePop();
  }

  void _stopSwipe() {
    if (!_swiping) return;
    _swiping = false;
    navigator?.didStopUserGesture();
    // Back to the barrier's own curve; a page on its way out keeps it.
    if (isActive) changedInternalState();
  }

  /// The detector went away mid-drag: let the navigator go.
  void _abandonSwipe() {
    if (!_swiping) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_swiping) return;
      _swiping = false;
      final navigator = this.navigator;
      if (navigator != null && navigator.mounted) {
        navigator.didStopUserGesture();
      }
    });
  }
}

/// Holds the first animation at its start for its first [frames] frames.
class _LateStart implements TickerProvider {
  _LateStart(this.tickers, this.frames);

  final TickerProvider tickers;
  final int frames;

  @override
  Ticker createTicker(TickerCallback onTick) {
    var left = frames;
    var start = Duration.zero;
    return tickers.createTicker((elapsed) {
      if (left > 0) {
        left--;
        start = elapsed;
      } else if (elapsed < start) {
        // Another animation, which starts over from nothing.
        start = Duration.zero;
      }
      onTick(elapsed - start);
    });
  }
}

/// What a page's back swipe (iOS) tells the widgets on the page. A row with
/// its own sideways swipe ([SwipeToDelete]) asks it whether a swipe toward
/// the trailing edge goes back, and keeps the swipes it moves with itself.
class BackSwipe extends InheritedWidget {
  const BackSwipe._(this._state, {required super.child});

  final _BackSwipeDetectorState _state;

  /// The back swipe of the page around [context], if it has one.
  static BackSwipe? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BackSwipe>();

  /// Whether a swipe toward the trailing edge starting now goes back.
  bool get available => _state.widget.route._canSwipe;

  /// Keeps the swipe of [pointer] from going back unless it started on the
  /// leading edge: the widget it went down on moves with it instead. Call it
  /// on pointer down.
  void keep(int pointer) => _state._kept = pointer;

  @override
  bool updateShouldNotify(BackSwipe oldWidget) => false;
}

/// Feeds a back swipe to its route: from the leading edge it beats every
/// sideways drag on the page, from anywhere else it only takes a swipe
/// nothing on the page wants (a chart scrub, a ruler, a text field's caret
/// keep theirs).
class _BackSwipeDetector extends StatefulWidget {
  const _BackSwipeDetector({required this.route, required this.child});

  final _SlideRoute<dynamic> route;
  final Widget child;

  /// The leading strip where a swipe always goes back, as on iOS; wider on
  /// a notch side.
  static const double edgeWidth = 20;

  @override
  State<_BackSwipeDetector> createState() => _BackSwipeDetectorState();
}

class _BackSwipeDetectorState extends State<_BackSwipeDetector> {
  late final _BackSwipeRecognizer _edge = _recognizer();
  late final _BackSwipeRecognizer _content = _recognizer();

  bool _dragging = false;

  /// The pointer the edge took, so the page-wide swipe leaves it alone.
  int? _edgePointer;

  /// The pointer a widget on the page keeps for itself ([BackSwipe.keep]).
  int? _kept;

  _BackSwipeRecognizer _recognizer() => _BackSwipeRecognizer(debugOwner: this)
    ..onStart = _onStart
    ..onUpdate = _onUpdate
    ..onEnd = _onEnd
    ..onCancel = _onCancel;

  @override
  void dispose() {
    _edge.dispose();
    _content.dispose();
    if (_dragging) widget.route._abandonSwipe();
    super.dispose();
  }

  /// +1 when the trailing edge is on the right.
  double get _sign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _onStart(DragStartDetails details) {
    if (!widget.route._canSwipe) return;
    _dragging = true;
    widget.route._startSwipe();
  }

  void _onUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    widget.route._updateSwipe(
      _sign * details.primaryDelta! / context.size!.width,
    );
  }

  void _onEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    widget.route._endSwipe(
      _sign * details.velocity.pixelsPerSecond.dx / context.size!.width,
    );
  }

  void _onCancel() {
    if (!_dragging) return;
    _dragging = false;
    widget.route._endSwipe(0);
  }

  void _onEdgeDown(PointerDownEvent event) {
    if (!widget.route._canSwipe) return;
    _edgePointer = event.pointer;
    _edge
      ..direction = Directionality.of(context)
      ..addPointer(event);
  }

  void _onContentDown(PointerDownEvent event) {
    final kept = _kept == event.pointer;
    _kept = null;
    if (kept || _edgePointer == event.pointer) return;
    if (!widget.route._canSwipe) return;
    _content
      ..direction = Directionality.of(context)
      ..addPointer(event);
  }

  @override
  Widget build(BuildContext context) {
    final notch = switch (Directionality.of(context)) {
      TextDirection.ltr => MediaQuery.paddingOf(context).left,
      TextDirection.rtl => MediaQuery.paddingOf(context).right,
    };
    return BackSwipe._(
      this,
      // A pointer down reaches the edge strip on top first, then the page
      // from its deepest widget out, then the page-wide listener around it,
      // and recognizers join the gesture arena in that order. A tie goes to
      // the first: the edge beats the page's own sideways drags, the
      // page-wide swipe loses to them.
      child: Listener(
        onPointerDown: _onContentDown,
        behavior: HitTestBehavior.translucent,
        child: Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            widget.child,
            PositionedDirectional(
              start: 0,
              width: math.max(notch, _BackSwipeDetector.edgeWidth),
              top: 0,
              bottom: 0,
              child: Listener(
                onPointerDown: _onEdgeDown,
                behavior: HitTestBehavior.translucent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sideways drag that only starts toward the trailing edge: a swipe the
/// other way never moves the page, and leaves it to whatever else wants it.
class _BackSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _BackSwipeRecognizer({super.debugOwner})
    // A finger or a pen, as on iOS: a mouse drag on an iPad never goes back.
    : super(
        supportedDevices: const <PointerDeviceKind>{
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      ) {
    // Won without moving far enough (nothing else in the arena), it still
    // never starts.
    onlyAcceptDragOnThreshold = true;
  }

  TextDirection direction = TextDirection.ltr;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final toTrailing = direction == TextDirection.rtl
        ? -globalDistanceMoved
        : globalDistanceMoved;
    return toTrailing > computeHitSlop(pointerDeviceKind, gestureSettings);
  }
}
