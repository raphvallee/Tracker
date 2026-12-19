import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// Slides its child up from the bottom edge when it first shows; [hide]
/// slides it back down, all the way off. Instant when the platform asks for
/// less motion. The number keypads ride on it.
///
/// With [onDismiss] it can be dragged down from anywhere on it: it follows
/// the finger, and let go a third of the way down, or flicked, it asks to be
/// dismissed and leaves at the finger's speed.
class SlideUpPanel extends StatefulWidget {
  const SlideUpPanel({
    super.key,
    required this.child,
    this.onDismiss,
    this.takesRoom = false,
  });

  final Widget child;

  /// The finger sent the panel away: the owner should call
  /// [SlideUpPanelState.hide] before the next frame is drawn, or the panel
  /// comes back up. Null for a panel that does not drag.
  final VoidCallback? onDismiss;

  /// Whether the panel only takes the room it shows in, so what is above it
  /// moves with it. False slides it over what is there.
  final bool takesRoom;

  @override
  State<SlideUpPanel> createState() => SlideUpPanelState();
}

class SlideUpPanelState extends State<SlideUpPanel>
    with SingleTickerProviderStateMixin {
  /// The slowest a panel leaves after a drag, in logical pixels per second.
  static const double minReleaseSpeed = 1800;

  /// A release faster than this, in logical pixels per second, is a flick.
  static const double _flickSpeed = 450;

  /// How much of the panel shows: 0 off the screen, 1 all of it.
  late final AnimationController _shown = AnimationController(vsync: this);
  late final Animation<Offset> _offset = _shown.drive(
    Tween(begin: const Offset(0, 1), end: Offset.zero),
  );
  final ValueNotifier<bool> _dragging = ValueNotifier(false);
  final GlobalKey _childKey = GlobalKey();
  bool _arrived = false;
  bool _leaving = false;

  /// How the panel leaves after a drag, from the finger's speed as it let
  /// go, until [hide] plays it.
  _Release? _release;

  /// Whether a finger is dragging the panel, for its grab handle.
  ValueListenable<bool> get dragging => _dragging;

  bool get _instant => Motion.reduced(context);

  double get _height =>
      math.max(1, _childKey.currentContext?.size?.height ?? 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrived) return;
    _arrived = true;
    show();
  }

  void show() {
    _leaving = false;
    _release = null;
    if (_instant) {
      _shown.value = 1;
    } else {
      _shown.animateTo(1, duration: Motion.panelIn, curve: Motion.enter);
    }
  }

  Future<void> hide() {
    final release = _release;
    _release = null;
    _leaving = true;
    _dragging.value = false;
    if (_instant) {
      _shown.value = 0;
      return Future<void>.value();
    }
    if (release != null) {
      return _shown.animateBackWith(release);
    }
    return _shown.animateBack(
      0,
      duration: Motion.keypadOut,
      curve: Motion.leave,
    );
  }

  void _onDragStart(DragStartDetails details) {
    if (_leaving) return;
    _shown.stop();
    _dragging.value = true;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging.value) return;
    _shown.value -= details.delta.dy / _height;
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging.value) return;
    _dragging.value = false;
    final speed = details.velocity.pixelsPerSecond.dy;
    final away =
        speed > _flickSpeed || (speed > -_flickSpeed && _shown.value < 2 / 3);
    if (!away) {
      show();
      return;
    }
    final height = _height;
    _release = _Release(
      from: _shown.value,
      speed: math.max(0, speed) / height,
      minimum: minReleaseSpeed / height,
    );
    widget.onDismiss?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _release != null) show();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onDragCancel() {
    if (!_dragging.value) return;
    _dragging.value = false;
    show();
  }

  @override
  void dispose() {
    _shown.dispose();
    _dragging.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget panel = RepaintBoundary(key: _childKey, child: widget.child);
    if (widget.onDismiss != null) {
      panel = GestureDetector(
        onVerticalDragStart: _onDragStart,
        onVerticalDragUpdate: _onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        onVerticalDragCancel: _onDragCancel,
        child: panel,
      );
    }
    return widget.takesRoom
        ? SizeTransition(
            sizeFactor: _shown,
            alignment: AlignmentDirectional.topStart,
            child: panel,
          )
        : SlideTransition(position: _offset, child: panel);
  }
}

/// A panel let go of: it keeps the finger's speed until it is off the
/// screen. Under the [minimum] it gets there within a few frames, so it
/// never jumps to it. Speeds are in panel heights per second.
class _Release extends Simulation {
  _Release({required this.from, required this.speed, required this.minimum});

  final double from;
  final double speed;
  final double minimum;

  /// How fast it picks up, in seconds.
  static const double _pickUp = 0.03;

  double get _cruise => math.max(speed, minimum);

  @override
  double x(double time) =>
      from -
      _cruise * time +
      (_cruise - speed) * _pickUp * (1 - math.exp(-time / _pickUp));

  @override
  double dx(double time) =>
      -_cruise + (_cruise - speed) * math.exp(-time / _pickUp);

  @override
  bool isDone(double time) => x(time) <= 0;
}

/// A [panel] that slides up over [child] inside a page or a sheet, opening
/// the room it needs: what is above moves with its top edge. A null [panel]
/// slides the last one away.
class SlideUpRoom extends StatefulWidget {
  const SlideUpRoom({
    super.key,
    required this.panel,
    required this.onDismiss,
    required this.child,
  });

  final Widget? panel;

  /// See [SlideUpPanel.onDismiss].
  final VoidCallback onDismiss;

  /// What the panel covers.
  final Widget child;

  @override
  State<SlideUpRoom> createState() => _SlideUpRoomState();
}

class _SlideUpRoomState extends State<SlideUpRoom> {
  final _panelKey = GlobalKey<SlideUpPanelState>();
  late Widget? _last = widget.panel;
  bool _closing = false;

  @override
  void didUpdateWidget(SlideUpRoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    final panel = widget.panel;
    if (panel != null) {
      _last = panel;
      if (_closing) {
        _closing = false;
        _panelKey.currentState?.show();
      }
    } else if (_last != null && !_closing) {
      _closing = true;
      _panelKey.currentState?.hide().then((_) {
        if (!mounted || !_closing) return;
        setState(() {
          _closing = false;
          _last = null;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _last;
    final covered = widget.panel != null;
    return Stack(
      alignment: Alignment.bottomCenter,
      children: <Widget>[
        ExcludeFocus(
          excluding: covered,
          child: ExcludeSemantics(
            excluding: covered,
            child: IgnorePointer(ignoring: covered, child: widget.child),
          ),
        ),
        if (last != null)
          ExcludeSemantics(
            excluding: _closing,
            child: IgnorePointer(
              ignoring: _closing,
              child: SlideUpPanel(
                key: _panelKey,
                takesRoom: true,
                onDismiss: widget.onDismiss,
                child: last,
              ),
            ),
          ),
      ],
    );
  }
}
