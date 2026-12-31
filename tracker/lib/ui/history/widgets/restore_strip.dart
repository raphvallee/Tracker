import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

/// A discarded workout that can still come back: what it was, when it was
/// discarded and what it had logged. Restore is in the live accent: it makes
/// the workout the running one again.
class RestoreStrip extends StatelessWidget {
  const RestoreStrip({
    super.key,
    required this.title,
    required this.discardedAt,
    required this.sets,
    required this.onRestore,
  });

  final String title;
  final DateTime discardedAt;

  /// The sets it had logged, in words: "2 sets, 1 warm-up".
  final String sets;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final format = dateFormatOf(context);
    final day = dayLabel(discardedAt, format);
    final when =
        '${day[0].toUpperCase()}${day.substring(1)} at '
        '${timeLabel(discardedAt, format)}';
    // Large text leaves the words half a line beside the button: it goes
    // under them.
    final tight = isTightOf(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '$title was discarded',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '$when, $sets logged',
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.3,
          ),
        ),
      ],
    );
    final restore = FTappable(
      semanticsLabel: 'Restore $title',
      onPress: onRestore,
      builder: (context, states, child) => AnimatedOpacity(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        opacity: states.contains(FTappableVariant.pressed) ? 0.85 : 1,
        child: child,
      ),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: accents.live,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AppIcon(
              FLucideIcons.rotateCcw,
              size: 15,
              color: accents.liveForeground,
            ),
            const SizedBox(width: 6),
            Text(
              'Restore',
              style: theme.typography.body.xs.copyWith(
                color: accents.liveForeground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: accents.liveSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colors.tint(accents.live, 0.5)),
      ),
      child: tight
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                words,
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: restore,
                ),
              ],
            )
          : Row(
              children: <Widget>[
                Expanded(child: words),
                const SizedBox(width: 10),
                restore,
              ],
            ),
    );
  }
}
