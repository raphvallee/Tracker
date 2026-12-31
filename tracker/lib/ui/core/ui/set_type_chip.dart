import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';

class SetTypeChip extends StatelessWidget {
  const SetTypeChip({super.key, required this.isWarmup});

  final bool isWarmup;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final fill = isWarmup ? theme.colors.muted : theme.colors.primary;
    final textColor = isWarmup
        ? theme.colors.mutedForeground
        : theme.colors.primary;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isWarmup ? fill : theme.colors.tint(fill, 0.15),
      ),
      child: Text(
        isWarmup ? 'W' : 'S',
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
      ),
    );
  }
}
