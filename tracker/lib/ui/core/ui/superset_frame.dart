import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'app_icon.dart';
import 'motion.dart';

/// A superset's card: one outline around its exercises, with its name on the
/// top edge. Whatever else belongs to the whole superset ([end]) sits on the
/// edge too, at the other side.
class SupersetFrame extends StatelessWidget {
  const SupersetFrame({
    super.key,
    required this.child,
    this.outline,
    this.accent,
    this.current = false,
    this.labelInset = 8,
    this.end,
    this.appear = false,
  });

  final Widget child;

  /// The outline's color; the usual border without one.
  final Color? outline;

  /// The outline and the name in the hand of [current].
  final Color? accent;

  /// Being done: drawn in [accent], heavier.
  final bool current;

  /// Where the name starts, from the card's edge.
  final double labelInset;
  final Widget? end;

  /// Fades the name in as the exercises come together, for a superset made
  /// on the page.
  final bool appear;

  /// The room over the card, which the name and [end] stand in by half. It
  /// grows with the phone's text as far as an icon does, so "Superset" stays
  /// readable on the outline.
  static double labelRoomOf(BuildContext context) => AppIcon.sizeOf(context, 8);

  static const radius = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final border = outline ?? theme.colors.border;
    final accent = this.accent ?? theme.colors.foreground;
    final labelRoom = labelRoomOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: current ? 1 : 0),
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      builder: (context, t, child) => Stack(
        children: <Widget>[
          Container(
            margin: EdgeInsets.only(top: labelRoom),
            padding: const EdgeInsets.all(1),
            // Over the rows: a swiped one never covers it.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Color.lerp(border, accent, t)!,
                width: 1 + t,
              ),
            ),
            child: child,
          ),
          Positioned(
            left: labelInset,
            top: 0,
            height: labelRoom * 2,
            child: _FadeIn(
              appear: appear,
              child: SupersetLabel(
                color: Color.lerp(theme.colors.mutedForeground, accent, t),
                weight: t > 0.5 ? FontWeight.w700 : null,
              ),
            ),
          ),
          if (end case final end?)
            Positioned(
              right: 0,
              top: 0,
              child: _FadeIn(appear: appear, child: end),
            ),
        ],
      ),
      child: child,
    );
  }
}

/// Fades [child] in when it is first built, if it is to [appear].
class _FadeIn extends StatefulWidget {
  const _FadeIn({required this.appear, required this.child});

  final bool appear;
  final Widget child;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> {
  late final double _from = widget.appear ? 0 : 1;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: _from, end: 1),
    duration: Motion.of(context, Motion.roomIn),
    // Once the exercises are nearly in place.
    curve: const Interval(0.4, 1, curve: Curves.easeOut),
    builder: (context, t, child) => Opacity(opacity: t, child: child),
    child: widget.child,
  );
}

/// "Superset", cutting through the outline it stands on.
class SupersetLabel extends StatelessWidget {
  const SupersetLabel({super.key, this.color, this.weight});

  final Color? color;
  final FontWeight? weight;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ColoredBox(
      color: theme.colors.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        // Large text shrinks to the room on the outline.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Superset',
            style: theme.typography.body.xs.copyWith(
              color: color ?? theme.colors.mutedForeground,
              fontWeight: weight,
              height: 1.3,
            ),
          ),
        ),
      ),
    );
  }
}
