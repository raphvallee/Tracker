import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// A card peeking out beside a row, in the row's [Overlay] (a tab's overlay
/// ends above the bottom nav): below the row when it fits, else above.
///
/// It is for a hover: it lets the pointer through, and whoever showed it
/// closes it.
class Peek {
  Peek._(this._open);

  final ValueNotifier<bool> _open;

  bool get isOpen => _open.value;

  /// Shows [builder]'s card beside [anchor]'s render box, as wide as it.
  static Peek show(BuildContext anchor, {required WidgetBuilder builder}) {
    final overlay = Overlay.of(anchor);
    final overlayBox = overlay.context.findRenderObject()! as RenderBox;
    final box = anchor.findRenderObject()! as RenderBox;
    final rect =
        box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    final open = ValueNotifier(true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _PeekLayer(
        anchor: rect,
        open: open,
        builder: builder,
        onGone: () {
          entry
            ..remove()
            ..dispose();
          open.dispose();
        },
      ),
    );
    overlay.insert(entry);
    return Peek._(open);
  }

  void close() {
    if (isOpen) _open.value = false;
  }
}

class _PeekLayer extends StatefulWidget {
  const _PeekLayer({
    required this.anchor,
    required this.open,
    required this.builder,
    required this.onGone,
  });

  final Rect anchor;
  final ValueNotifier<bool> open;
  final WidgetBuilder builder;
  final VoidCallback onGone;

  @override
  State<_PeekLayer> createState() => _PeekLayerState();
}

class _PeekLayerState extends State<_PeekLayer>
    with SingleTickerProviderStateMixin {
  // Comes in like a panel and goes faster (M11); with reduced motion it is
  // there and gone at once.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.panelIn,
    reverseDuration: Motion.panelOut,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_onOpen);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Motion.reduced(context) ? _controller.value = 1 : _controller.forward();
  }

  void _onOpen() {
    if (widget.open.value) return;
    // Closing: it reads to no one while it goes.
    setState(() {});
    if (Motion.reduced(context)) {
      _controller.value = 0;
      // Not inside the notifier's own call: onGone disposes it.
      scheduleMicrotask(() {
        if (mounted) widget.onGone();
      });
      return;
    }
    _controller.reverse().whenComplete(() {
      if (mounted) widget.onGone();
    });
  }

  @override
  void dispose() {
    widget.open.removeListener(_onOpen);
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = CustomSingleChildLayout(
      delegate: _PeekPlacement(
        anchor: widget.anchor,
        padding: MediaQuery.paddingOf(context),
      ),
      child: ExcludeSemantics(
        excluding: !widget.open.value,
        child: FadeTransition(
          opacity: _curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(_curve),
            child: widget.builder(context),
          ),
        ),
      ),
    );
    return IgnorePointer(child: card);
  }
}

/// Below the anchor when the card fits there, else above it, else on the
/// roomier side; as wide as the anchor and inside the overlay's edges.
class _PeekPlacement extends SingleChildLayoutDelegate {
  _PeekPlacement({required this.anchor, required this.padding});

  final Rect anchor;
  final EdgeInsets padding;

  static const double _gap = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(anchor.width, constraints.maxWidth - 2 * _gap);
    final height =
        constraints.maxHeight - padding.top - padding.bottom - 2 * _gap;
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(height, 0),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final top = padding.top + _gap;
    final bottom = size.height - padding.bottom - _gap;
    final below = anchor.bottom + _gap;
    final above = anchor.top - _gap - childSize.height;
    final double y;
    if (below + childSize.height <= bottom) {
      y = below;
    } else if (above >= top) {
      y = above;
    } else {
      y = bottom - anchor.bottom > anchor.top - top
          ? math.min(below, bottom - childSize.height)
          : math.max(above, top);
    }
    final x = anchor.left.clamp(_gap, size.width - childSize.width - _gap);
    return Offset(x.toDouble(), y);
  }

  @override
  bool shouldRelayout(_PeekPlacement oldDelegate) =>
      anchor != oldDelegate.anchor || padding != oldDelegate.padding;
}
