import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';

/// A set's mark at the start of its row: its number among the working sets,
/// or W for a warm-up, in a small outlined circle, dashed for a warm-up.
class SetBadge extends StatelessWidget {
  const SetBadge({
    super.key,
    required this.label,
    required this.warmup,
    this.size = 22,
    this.onInk = false,
  });

  final String label;
  final bool warmup;
  final double size;

  /// On a row filled with ink: the number on a faint disc.
  final bool onInk;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // It grows as an icon does, and its number with it.
    final scale = AppIcon.scaleOf(context);
    final size = this.size * scale;
    final muted = onInk
        ? theme.colors.background
        : theme.colors.mutedForeground;
    final text = Center(
      child: Text(
        label,
        maxLines: 1,
        textScaler: TextScaler.linear(scale),
        style: theme.typography.body.xs3.copyWith(
          fontSize: 11,
          height: 1,
          fontWeight: FontWeight.w600,
          color: muted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: warmup
          ? CustomPaint(
              painter: DashedOutline(
                color: muted,
                radius: size / 2,
                dash: 2.5,
                gap: 2,
              ),
              child: text,
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: onInk ? theme.colors.tint(muted, 0.18) : null,
                border: onInk ? null : Border.all(color: theme.colors.border),
              ),
              child: text,
            ),
    );
  }
}
