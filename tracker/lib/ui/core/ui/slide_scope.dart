import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// Slides the [SlidePart]s in it from where they were to where they are when
/// its [arrangement] changes, whichever card each of them ends up in. A
/// [SlidingColumn] does it for its own children only.
class SlideScope extends StatefulWidget {
  const SlideScope({super.key, required this.arrangement, required this.child});

  /// What the parts' places follow from: they slide when it changes, and
  /// stay with the layout when anything else does. Compared with `==`.
  final Object arrangement;
  final Widget child;

  @override
  State<SlideScope> createState() => SlideScopeState();
}

class SlideScopeState extends State<SlideScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.roomIn,
    value: 1,
  );
  late final CurvedAnimation _progress = CurvedAnimation(
    parent: _controller,
    curve: Motion.enter,
  );
  final _parts = <_RenderSlidePart>{};

  /// Where each part was when the arrangement last changed.
  var _from = <Object, double>{};

  /// The next change starts here for the part [id], let go at [top] on the
  /// screen.
  final _dropped = <Object, double>{};

  void drop(Object id, double top) => _dropped[id] = top;

  RenderBox? get _box => context.findRenderObject() as RenderBox?;

  @override
  void didUpdateWidget(SlideScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.arrangement == widget.arrangement) return;
    final box = _box;
    if (box == null || !box.hasSize || Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      // The layout is still the one on the screen.
      _from = {
        for (final part in _parts)
          if (part.hasSize) part.id: part._topIn(box) + part._shift,
        for (final MapEntry(key: id, value: top) in _dropped.entries)
          id: box.globalToLocal(Offset(0, top)).dy,
      };
      _controller.forward(from: 0);
    }
    _dropped.clear();
  }

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SlideScope(state: this, child: widget.child);
}

class _SlideScope extends InheritedWidget {
  const _SlideScope({required this.state, required super.child});

  final SlideScopeState state;

  @override
  bool updateShouldNotify(_SlideScope oldWidget) => state != oldWidget.state;
}

/// A part of a [SlideScope] known by [id] in every arrangement. Outside a
/// scope, as in the hand that drags it, it is its child alone.
class SlidePart extends SingleChildRenderObjectWidget {
  const SlidePart({super.key, required this.id, required super.child});

  final Object id;

  static SlideScopeState? _scopeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SlideScope>()?.state;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSlidePart(id, _scopeOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSlidePart)
      ..id = id
      ..scope = _scopeOf(context);
  }
}

class _RenderSlidePart extends RenderProxyBox {
  _RenderSlidePart(this.id, this._scope);

  Object id;

  SlideScopeState? _scope;
  set scope(SlideScopeState? value) {
    if (value == _scope) return;
    if (attached) _leave();
    _scope = value;
    if (attached) _enter();
    markNeedsPaint();
  }

  /// What the last paint moved it by.
  double _shift = 0;

  void _enter() {
    _scope?._parts.add(this);
    _scope?._progress.addListener(markNeedsPaint);
  }

  void _leave() {
    _scope?._parts.remove(this);
    _scope?._progress.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _enter();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  double _topIn(RenderBox scope) =>
      localToGlobal(Offset.zero, ancestor: scope).dy;

  double _nextShift() {
    final scope = _scope;
    if (scope == null || scope._progress.value >= 1) return 0;
    final from = scope._from[id];
    final box = scope._box;
    if (from == null || box == null) return 0;
    return (from - _topIn(box)) * (1 - scope._progress.value);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _shift = _nextShift();
    super.paint(context, offset + Offset(0, _shift));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(0, _shift, 0, 1);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      super.hitTest(result, position: position - Offset(0, _shift));
}
