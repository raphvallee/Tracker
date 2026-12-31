import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/item_card.dart';

// What deletes, removes or discards is red, everywhere: these two on a page
// or in a sheet, `MenuAction.destructive` in a menu, and
// `ConfirmTone.destructive` on the sheet that asks.

/// A button that deletes or discards.
class DestructiveButton extends StatelessWidget {
  const DestructiveButton({
    super.key,
    required this.label,
    required this.onPress,
    this.icon,
  }) : variant = .outline,
       size = .md,
       mainAxisSize = .max;

  /// Without an outline, under or beside a stronger button.
  const DestructiveButton.quiet({
    super.key,
    required this.label,
    required this.onPress,
    this.icon,
    this.size = .md,
    this.mainAxisSize = .max,
  }) : variant = .ghost;

  final String label;
  final VoidCallback? onPress;
  final IconData? icon;
  final FButtonVariant variant;
  final FButtonSizeVariant size;
  final MainAxisSize mainAxisSize;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final color = onPress == null
        ? colors.disable(colors.destructive)
        : colors.destructive;
    return FButton(
      variant: variant,
      size: size,
      mainAxisSize: mainAxisSize,
      onPress: onPress,
      prefix: icon == null ? null : AppIcon(icon, color: color),
      child: Text(label, style: TextStyle(color: color)),
    );
  }
}

/// A row that deletes or replaces. Its [subtitle] stays grey: only what the
/// row does is red. Disabled, it is grey altogether.
class DestructiveItem extends StatelessWidget with FItemMixin {
  const DestructiveItem({
    super.key,
    required this.title,
    required this.onPress,
    this.icon = FLucideIcons.trash2,
    this.subtitle,
  });

  final String title;

  /// Null disables the row.
  final VoidCallback? onPress;
  final IconData icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final enabled = onPress != null;
    final subtitle = this.subtitle;
    return FItem(
      variant: enabled ? .destructive : .primary,
      enabled: enabled,
      prefix: AppIcon(icon),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : enabled
          ? DefaultTextStyle.merge(
              style: TextStyle(color: context.theme.colors.mutedForeground),
              child: wrappingText(subtitle),
            )
          : wrappingText(subtitle),
      onPress: onPress,
    );
  }
}
