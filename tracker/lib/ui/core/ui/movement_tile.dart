import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/drawn_text.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';

/// A movement to tick: its figure over its name, outlined in ink and badged
/// while [ticked].
class MovementTile extends StatelessWidget {
  const MovementTile({
    super.key,
    required this.pattern,
    required this.ticked,
    required this.onPress,
  });

  final MovementPattern pattern;
  final bool ticked;
  final VoidCallback onPress;

  static const double _least = 96;
  static const double _figure = 48;
  static const double _gap = 6;

  /// Its padding and its outline.
  static const double _inset = 9;

  static TextStyle _nameStyle(BuildContext context) => context
      .theme
      .typography
      .body
      .xs
      .copyWith(fontWeight: FontWeight.w600, height: 1.2);

  /// The height that fits each of [patterns] at [width]. A list that scrolls
  /// sideways needs it up front.
  static double heightOf(
    BuildContext context,
    List<MovementPattern> patterns,
    double width,
  ) {
    final style = drawnTextStyle(
      context,
      DefaultTextStyle.of(context).style.merge(_nameStyle(context)),
    );
    final painter = TextPainter(
      textAlign: TextAlign.center,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var tallest = 0.0;
    for (final pattern in patterns) {
      painter
        ..text = TextSpan(text: pattern.label, style: style)
        ..layout(maxWidth: width - 2 * _inset);
      tallest = math.max(tallest, painter.height);
    }
    painter.dispose();
    return math.max(_least, 2 * _inset + _figure + _gap + tallest);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final changes = Motion.of(context, Motion.state);
    return FTappable(
      semanticsLabel: pattern.label,
      selected: ticked,
      onPress: onPress,
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          AnimatedContainer(
            duration: changes,
            curve: Motion.enter,
            constraints: const BoxConstraints(minHeight: _least),
            // The outline grows inward: what is inside stays in place.
            padding: EdgeInsets.all(_inset - (ticked ? 2 : 1)),
            decoration: BoxDecoration(
              color: theme.colors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: ticked ? theme.colors.primary : theme.colors.border,
                width: ticked ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                MovementFigure(pattern, size: _figure),
                const SizedBox(height: _gap),
                ExcludeSemantics(
                  child: Text(
                    pattern.label,
                    textAlign: TextAlign.center,
                    style: _nameStyle(context),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: AnimatedOpacity(
              opacity: ticked ? 1 : 0,
              duration: changes,
              curve: Motion.enter,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.colors.primary,
                ),
                child: AppIcon(
                  FLucideIcons.check,
                  size: 12,
                  color: theme.colors.primaryForeground,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
