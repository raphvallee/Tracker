import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// Pages side by side in the room of one: the one at [at] shows, and picking
/// another slides the row of them over, its height moving with it. The ones
/// out of sight stay built, so nothing typed in them is lost.
class SlideTrack extends StatelessWidget {
  const SlideTrack({super.key, required this.at, required this.children});

  final int at;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final pages = [
      for (final (i, child) in children.indexed)
        IgnorePointer(
          ignoring: i != at,
          child: ExcludeSemantics(excluding: i != at, child: child),
        ),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween(end: at.toDouble()),
      duration: Motion.of(context, Motion.panelIn),
      curve: Motion.enter,
      builder: (context, position, _) =>
          _Track(position: position, children: pages),
    );
  }
}

class _Track extends MultiChildRenderObjectWidget {
  const _Track({required this.position, required super.children});

  /// Which page shows; between two of them while they slide.
  final double position;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTrack(position);

  @override
  void updateRenderObject(BuildContext context, _RenderTrack renderObject) =>
      renderObject.position = position;
}

class _TrackParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderTrack extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TrackParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TrackParentData> {
  _RenderTrack(this._position);

  double _position;
  set position(double value) {
    if (value == _position) return;
    _position = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TrackParentData) {
      child.parentData = _TrackParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final heights = <double>[];
    for (final (i, child) in getChildrenAsList().indexed) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      heights.add(child.size.height);
      (child.parentData! as _TrackParentData).offset = Offset(
        (i - _position) * width,
        0,
      );
    }
    final from = _position.floor().clamp(0, heights.length - 1);
    final to = math.min(from + 1, heights.length - 1);
    size = constraints.constrain(
      Size(width, lerpDouble(heights[from], heights[to], _position - from)!),
    );
  }

  /// Whether any of [child] is in sight: the others are neither drawn nor
  /// tapped.
  bool _shows(RenderBox child) {
    final x = (child.parentData! as _TrackParentData).offset.dx;
    return x > -size.width && x < size.width;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushClipRect(needsCompositing, offset, Offset.zero & size, (
      context,
      offset,
    ) {
      for (final child in getChildrenAsList()) {
        if (!_shows(child)) continue;
        context.paintChild(
          child,
          offset + (child.parentData! as _TrackParentData).offset,
        );
      }
    }, oldLayer: layer as ClipRectLayer?);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
