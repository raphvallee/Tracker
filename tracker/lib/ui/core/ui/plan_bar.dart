import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// One exercise on the [PlanBar].
class PlanSegment {
  const PlanSegment({
    required this.sets,
    this.progress = 0,
    this.isCurrent = false,
    this.joinsPrevious = false,
  });

  /// Its working sets: how wide the segment is next to the others.
  final int sets;

  /// How much of it is logged, from 0 to 1.
  final double progress;

  /// The exercise being done: its track stands out from the ones waiting.
  final bool isCurrent;

  /// In one superset with the exercise before it: the two sit closer, their
  /// ends between them square.
  final bool joinsPrevious;
}

/// The workout as one bar: a segment per exercise, as wide as its sets,
/// filling as they are logged. The same bar before the workout (empty: the
/// shape of the day), on the exercise list and on each exercise. A finished
/// workout's bar is drawn in [ink]: it is a record, not a live workout.
class PlanBar extends StatelessWidget {
  const PlanBar({
    super.key,
    required this.segments,
    this.ink = false,
    this.height = 6,
  });

  final List<PlanSegment> segments;

  /// Fills in the foreground color instead of the live accent.
  final bool ink;

  /// How thick it is drawn: thicker where the bar is what the screen shows.
  final double height;

  /// How strongly a segment's track shows: waiting, and being done.
  static const waiting = 0.12;
  static const current = 0.4;

  /// The track of a segment, [strength] of the way to the muted ink. Stronger
  /// than the muted fill: before a workout the whole bar is empty, and its
  /// shape is the point.
  static Color track(FColors colors, double strength) => Color.alphaBlend(
    colors.tint(colors.mutedForeground, strength),
    colors.muted,
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final fill = ink
        ? colors.foreground.withValues(alpha: 0.8)
        : TrackerAccents.of(context).live;
    final changes = Motion.of(context, Motion.state);
    final round = Radius.circular(height / 2);
    BorderRadius cornersOf(int i) => BorderRadius.horizontal(
      left: segments[i].joinsPrevious ? Radius.zero : round,
      right: i + 1 < segments.length && segments[i + 1].joinsPrevious
          ? Radius.zero
          : round,
    );
    return ExcludeSemantics(
      child: Row(
        children: <Widget>[
          for (final (i, segment) in segments.indexed) ...[
            if (i > 0) SizedBox(width: segment.joinsPrevious ? 1.5 : 4),
            Expanded(
              flex: math.max(segment.sets, 1),
              child: ClipRRect(
                borderRadius: cornersOf(i),
                child: SizedBox(
                  height: height,
                  // A live bar fills as a set is logged, on the same clock
                  // as the set's tick; a finished one is drawn as it is.
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      end: segment.isCurrent ? current : waiting,
                    ),
                    duration: ink ? Duration.zero : changes,
                    curve: Motion.enter,
                    builder: (context, strength, child) => ColoredBox(
                      color: track(colors, strength),
                      child: child,
                    ),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        end: segment.progress.clamp(0.0, 1.0),
                      ),
                      duration: ink ? Duration.zero : changes,
                      curve: Motion.enter,
                      builder: (context, progress, child) =>
                          FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: progress,
                            child: child,
                          ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: segment.progress < 1
                              ? BorderRadius.circular(height / 2)
                              : cornersOf(i),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
