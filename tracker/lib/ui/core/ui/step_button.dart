import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';

/// The press every step control shares: a tap steps once, a hold repeats
/// until it ends or is cancelled. [builder] draws it.
class StepPress extends StatefulWidget {
  const StepPress({
    super.key,
    required this.what,
    required this.onStep,
    required this.direction,
    required this.builder,
    this.onHoldDrag,
    this.onHoldDragEnd,
  });

  /// What it steps, for screen readers: "Increase [what]".
  final String what;

  /// Called with [direction].
  final ValueChanged<int> onStep;
  final int direction;
  final Widget Function(BuildContext context, bool pressed) builder;

  /// A finger that held still first and then moved, with how far down it is
  /// from where it held: the repeat stops and the move is a drag.
  final ValueChanged<double>? onHoldDrag;
  final VoidCallback? onHoldDragEnd;

  @override
  State<StepPress> createState() => _StepPressState();
}

class _StepPressState extends State<StepPress> {
  Timer? _repeat;
  bool _pressed = false;
  bool _holdDragging = false;

  // Read at each step: the control is rebuilt with the new value.
  void _step() => widget.onStep(widget.direction);

  void _press(bool pressed) {
    if (_pressed != pressed && mounted) setState(() => _pressed = pressed);
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
    _press(false);
    if (_holdDragging) {
      _holdDragging = false;
      widget.onHoldDragEnd?.call();
    }
  }

  void _holdMove(double dy) {
    final onHoldDrag = widget.onHoldDrag;
    if (onHoldDrag == null) return;
    if (!_holdDragging) {
      if (dy.abs() < 6) return;
      _holdDragging = true;
      _repeat?.cancel();
      _repeat = null;
      _press(false);
    }
    onHoldDrag(dy);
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
      onLongPressMoveUpdate: (details) =>
          _holdMove(details.localOffsetFromOrigin.dy),
      onLongPressEnd: (_) => _stop(),
      onLongPressCancel: _stop,
      child: widget.builder(context, _pressed),
    ),
  );
}

/// The - or + beside a value, [drawnSize] big. Given more room than that, it
/// takes taps in all of it and stands at the outer edge, [edge] from it.
class StepButton extends StatelessWidget {
  const StepButton({
    super.key,
    required this.what,
    required this.direction,
    required this.onStep,
    this.drawnSize = compactSize,
    this.edge = 0,
  });

  final String what;
  final int direction;
  final ValueChanged<int> onStep;
  final Size drawnSize;
  final double edge;

  /// Two of these pairs fit side by side on a 320 px screen. They are under
  /// [minTapSize], so what holds them gives them the room to be tapped in.
  static const Size compactSize = Size(34, 40);

  /// The least room a finger gets, each way.
  static const double minTapSize = 44;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final more = direction > 0;
    return StepPress(
      what: what,
      direction: direction,
      onStep: onStep,
      builder: (context, _) => Align(
        alignment: more
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: Container(
          width: drawnSize.width,
          height: drawnSize.height,
          margin: EdgeInsets.symmetric(horizontal: edge),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.muted,
            borderRadius: BorderRadius.circular(7),
          ),
          child: AppIcon(
            more ? FLucideIcons.plus : FLucideIcons.minus,
            size: 18,
            color: colors.foreground,
          ),
        ),
      ),
    );
  }
}

/// A value between its two [StepButton]s. Their tap zones reach over the
/// edges of [child], so it keeps the width they are drawn beside.
class StepRow extends StatelessWidget {
  const StepRow({
    super.key,
    required this.what,
    required this.onStep,
    required this.child,
  });

  final String what;
  final ValueChanged<int> onStep;
  final Widget child;

  static const double _inset = 3;

  @override
  Widget build(BuildContext context) {
    Widget button(int direction) => PositionedDirectional(
      start: direction < 0 ? 0 : null,
      end: direction > 0 ? 0 : null,
      top: 0,
      bottom: 0,
      width: StepButton.minTapSize,
      child: StepButton(
        what: what,
        direction: direction,
        onStep: onStep,
        edge: _inset,
      ),
    );
    return Stack(
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: StepButton.compactSize.height + 2 * _inset,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: _inset + StepButton.compactSize.width,
              vertical: _inset,
            ),
            child: Center(heightFactor: 1, child: child),
          ),
        ),
        button(-1),
        button(1),
      ],
    );
  }
}
