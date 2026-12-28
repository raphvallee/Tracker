import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The platform's scrolling, with [BounceScrollPhysics] where lists bounce.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final physics = super.getScrollPhysics(context);
    return physics is BouncingScrollPhysics
        ? BounceScrollPhysics(
            decelerationRate: physics.decelerationRate,
            parent: physics.parent,
          )
        : physics;
  }
}

/// Lets a fling back into the list go on past the edge, as iOS does.
///
/// Flutter springs every release past an edge to that edge, so a fling back
/// before the bounce is over stops there, whatever its speed.
class BounceScrollPhysics extends BouncingScrollPhysics {
  const BounceScrollPhysics({super.decelerationRate, super.parent});

  @override
  BounceScrollPhysics applyTo(ScrollPhysics? ancestor) => BounceScrollPhysics(
    decelerationRate: decelerationRate,
    parent: buildParent(ancestor),
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final pixels = position.pixels;
    final min = position.minScrollExtent;
    final max = position.maxScrollExtent;
    if ((pixels > max && velocity < 0) || (pixels < min && velocity > 0)) {
      // With the near edge moved to where the finger let go, the list starts
      // in range: it slows down as in any fling, and bounces at the far edge.
      final fling = super.createBallisticSimulation(
        position.copyWith(
          minScrollExtent: math.min(min, pixels),
          maxScrollExtent: math.max(max, pixels),
        ),
        velocity,
      );
      // One too slow to reach the list still needs the spring.
      final end = fling?.x(double.infinity);
      if (end != null && (pixels > max ? end < max : end > min)) return fling;
    }
    return super.createBallisticSimulation(position, velocity);
  }
}
