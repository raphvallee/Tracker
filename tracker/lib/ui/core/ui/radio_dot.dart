import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// The ring beside one of several choices, thick once it is chosen. It only
/// draws: the row it is in takes the tap.
class RadioDot extends StatelessWidget {
  const RadioDot({super.key, required this.on, this.off = false});

  final bool on;

  /// Cannot be picked.
  final bool off;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: on
              ? colors.primary
              : colors.tint(colors.mutedForeground, off ? 0.3 : 0.7),
          width: on ? 6 : 1.5,
        ),
      ),
    );
  }
}
