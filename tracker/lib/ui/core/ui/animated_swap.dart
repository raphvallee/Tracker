import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// Swaps [child] for the next one when its key changes, for content that
/// is replaced rather than changed (another day's plan, another page of
/// results): the old one fades out over the first 30 % of the swap, the
/// new one fades in over the last 60 %, and the room they take moves once
/// from the old height to the new on the same 220 ms (`docs/internals/11_motion.md`, M5).
/// The leaving child takes no taps and reads to no one. With reduced motion
/// the new child is there at once.
class AnimatedSwap extends StatelessWidget {
  const AnimatedSwap({super.key, this.fills = false, required this.child});

  /// Whether [child] takes all the room it is given, such as a scroll view:
  /// there is then no size to follow.
  final bool fills;

  /// Give it a key that names what it shows: a new key swaps.
  final Widget child;

  /// In the same widget either way, so [child] keeps its place in the tree
  /// when it starts to leave instead of being built again.
  Widget _placed(Widget child, {required bool leaving}) => Positioned(
    key: child.key,
    top: leaving || fills ? 0 : null,
    left: leaving || fills ? 0 : null,
    right: leaving || fills ? 0 : null,
    bottom: fills ? 0 : null,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.state);
    final switcher = AnimatedSwitcher(
      duration: duration,
      switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
      switchOutCurve: const Interval(0.7, 1),
      // Only the arriving child sizes the room; the leaving one is laid
      // over it while it fades.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        fit: fills ? StackFit.expand : StackFit.loose,
        children: <Widget>[
          for (final child in previous) _placed(child, leaving: true),
          if (current != null) _placed(current, leaving: false),
        ],
      ),
      transitionBuilder: (shown, animation) {
        final leaving = shown.key != child.key;
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: FadeTransition(opacity: animation, child: shown),
          ),
        );
      },
      child: child,
    );
    // An AnimatedSize given no time finishes inside its own layout, which
    // throws in debug builds; without it the room just follows the child.
    if (fills || duration == Duration.zero) return switcher;
    return AnimatedSize(
      duration: duration,
      curve: Motion.enter,
      alignment: Alignment.topCenter,
      child: switcher,
    );
  }
}
