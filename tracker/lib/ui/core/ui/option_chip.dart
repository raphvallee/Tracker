import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// One of a few options: outlined, or filled in ink when picked.
class OptionChip extends StatelessWidget {
  const OptionChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPress,
    this.semanticsLabel,
    this.center = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onPress;
  final String? semanticsLabel;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return FTappable(
      selected: selected,
      semanticsLabel: semanticsLabel ?? label,
      onPress: onPress,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        constraints: const BoxConstraints(minHeight: 36),
        alignment: center ? Alignment.center : null,
        padding: EdgeInsets.symmetric(horizontal: center ? 2 : 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.foreground : colors.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? colors.foreground : colors.border,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w500,
            height: 1.25,
            color: selected ? colors.background : colors.foreground,
          ),
        ),
      ),
    );
  }
}
