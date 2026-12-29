import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// What a [NoticeStrip] says: what just happened, and one thing to do about
/// it.
class Notice {
  const Notice({
    required this.id,
    required this.title,
    this.detail,
    required this.actionLabel,
    this.actionSemantics,
    required this.onAction,
    this.live = false,
  });

  /// What it is about: another id is another notice, with its own time.
  final Object id;
  final String title;
  final String? detail;
  final String actionLabel;

  /// What a screen reader reads for [actionLabel], when that says too little
  /// on its own.
  final String? actionSemantics;

  /// The owner drops the notice here too, if the action settles it.
  final VoidCallback onAction;

  /// Draws the action in blue: it starts or restores a workout.
  final bool live;
}

/// A notice in the page itself, right above its dock, for an action that can
/// be taken back: unlike a toast it never covers the buttons there. It leaves
/// by itself after [duration], or with a swipe to either side or down. A
/// finger or a mouse on it holds it there, and so does a screen reader, which
/// needs the time to get to it. Its room opens and closes with it.
class NoticeStrip extends StatelessWidget {
  const NoticeStrip({
    super.key,
    required this.notice,
    required this.onDismiss,
    this.duration = const Duration(seconds: 5),
  });

  /// Null while there is nothing to say.
  final Notice? notice;

  /// It ran out or was swiped away: the owner sets [notice] to null.
  final VoidCallback onDismiss;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final notice = this.notice;
    return AnimatedReveal(
      child: notice == null
          ? null
          : MaxWidth(
              child: _Dismissible(
                key: ValueKey(notice.id),
                duration: duration,
                onDismiss: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: _NoticeCard(notice),
                ),
              ),
            ),
    );
  }
}

/// Times [child] out and lets it be swiped away.
class _Dismissible extends StatefulWidget {
  const _Dismissible({
    super.key,
    required this.duration,
    required this.onDismiss,
    required this.child,
  });

  final Duration duration;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<_Dismissible> createState() => _DismissibleState();
}

class _DismissibleState extends State<_Dismissible>
    with SingleTickerProviderStateMixin {
  /// A quicker release leaves however far it got, in pixels a second.
  static const double _flickSpeed = 700;

  /// How far it is from its place, in pixels along [_axis].
  late final AnimationController _moved = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Axis _axis = Axis.horizontal;
  Timer? _timer;
  bool _pressed = false;
  bool _hovered = false;

  /// Swiped away: it takes no more taps while it goes.
  bool _leaving = false;

  /// Its size along [_axis], measured as a drag starts.
  double _extent = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _moved.dispose();
    super.dispose();
  }

  /// Starts its time over, or stops it while something holds it there.
  void _restart() {
    _timer?.cancel();
    final reader = MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
    if (_pressed || _hovered || _leaving || reader) return;
    _timer = Timer(widget.duration, widget.onDismiss);
  }

  void _press(bool pressed) {
    _pressed = pressed;
    // The finger may lift after the notice has gone.
    if (mounted) _restart();
  }

  void _hover(bool hovered) {
    _hovered = hovered;
    _restart();
  }

  void _onStart(Axis axis) {
    _moved.stop();
    // Caught while it settles back from the other axis: from its place.
    if (axis != _axis) _moved.value = 0;
    _axis = axis;
    final size = context.size ?? Size.zero;
    _extent = math.max(1, axis == Axis.horizontal ? size.width : size.height);
  }

  void _onUpdate(DragUpdateDetails details) {
    final next = _moved.value + details.primaryDelta!;
    // There is no leaving upward.
    _moved.value = _axis == Axis.vertical ? math.max(0, next) : next;
  }

  Future<void> _onEnd(DragEndDetails details) async {
    final moved = _moved.value;
    final speed = details.primaryVelocity ?? 0;
    final extent = _extent;
    final flicked = speed.abs() > _flickSpeed;
    final way = flicked ? speed.sign : moved.sign;
    final leaves =
        (flicked || moved.abs() > extent / 3) &&
        way != 0 &&
        (_axis == Axis.horizontal || way > 0);
    if (!leaves) return _settle(speed);
    setState(() => _leaving = true);
    _timer?.cancel();
    if (!Motion.reduced(context)) {
      // It keeps the finger's speed, and is never slow to go.
      final left = math.max(0.0, extent - moved * way);
      final pace = math.max(speed.abs(), extent * 6);
      await _moved.animateTo(
        extent * way,
        duration: Duration(milliseconds: (left / pace * 1000).round()),
        curve: Curves.linear,
      );
      if (!mounted) return;
    }
    widget.onDismiss();
  }

  void _settle(double speed) {
    if (Motion.reduced(context)) {
      _moved.value = 0;
      return;
    }
    _moved.animateWith(
      SpringSimulation(
        SpringDescription.withDurationAndBounce(duration: Motion.state),
        _moved.value,
        0,
        speed,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: _leaving,
      child: MouseRegion(
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: Listener(
          onPointerDown: (_) => _press(true),
          onPointerUp: (_) => _press(false),
          onPointerCancel: (_) => _press(false),
          child: GestureDetector(
            onHorizontalDragStart: (_) => _onStart(Axis.horizontal),
            onHorizontalDragUpdate: _onUpdate,
            onHorizontalDragEnd: _onEnd,
            onVerticalDragStart: (_) => _onStart(Axis.vertical),
            onVerticalDragUpdate: _onUpdate,
            onVerticalDragEnd: _onEnd,
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              onDismiss: widget.onDismiss,
              child: AnimatedBuilder(
                animation: _moved,
                builder: (context, child) {
                  final moved = _moved.value;
                  return Opacity(
                    opacity: moved == 0
                        ? 1
                        : (1 - moved.abs() / _extent).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: _axis == Axis.horizontal
                          ? Offset(moved, 0)
                          : Offset(0, moved),
                      child: child,
                    ),
                  );
                },
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard(this.notice);

  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      decoration: BoxDecoration(
        color: theme.colors.muted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    notice.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (notice.detail case final detail?)
                    Text(
                      detail,
                      style: theme.typography.body.xs.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                ],
              ),
            ),
          ),
          FTappable(
            semanticsLabel: notice.actionSemantics,
            onPress: notice.onAction,
            builder: (context, states, child) => AnimatedOpacity(
              duration: Motion.of(context, Motion.press),
              curve: Motion.enter,
              opacity: states.contains(FTappableVariant.pressed) ? 0.6 : 1,
              child: child,
            ),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                notice.actionLabel,
                style: theme.typography.body.sm.copyWith(
                  color: notice.live
                      ? TrackerAccents.of(context).live
                      : theme.colors.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
