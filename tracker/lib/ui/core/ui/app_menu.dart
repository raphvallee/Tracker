import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';

/// One row of an [AppMenu].
class MenuAction {
  const MenuAction({
    required this.icon,
    required this.label,
    required this.onPress,
    this.iconColor,
    this.afterClose = false,
  }) : destructive = false,
       labelKey = null;

  /// Deletes, removes or discards something: red, with a bin.
  const MenuAction.destructive({
    required this.label,
    required this.onPress,
    this.labelKey,
  }) : icon = FLucideIcons.trash2,
       iconColor = null,
       afterClose = false,
       destructive = true;

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  /// An accent for [icon] (blue for what restores a workout).
  final Color? iconColor;

  /// Whether [onPress] waits for the menu to be gone, for an action that
  /// takes the focus.
  final bool afterClose;

  final Key? labelKey;
  final bool destructive;
}

/// A button that opens a small menu of [actions]. The menu closes before an
/// action runs. Every options menu is one of these, so what deletes always
/// looks the same.
class AppMenu extends StatelessWidget {
  const AppMenu({
    super.key,
    required this.tooltip,
    required this.actions,
    this.icon = FLucideIcons.ellipsis,
    this.maxWidth,
    this.onChange,
  });

  final String tooltip;
  final List<MenuAction> actions;
  final IconData icon;

  /// How wide the menu may get, for rows that name an exercise; null for the
  /// theme's.
  final double? maxWidth;

  /// Called when the menu opens (true) or closes.
  final ValueChanged<bool>? onChange;

  /// The theme's width.
  static const double _width = 250;

  @override
  Widget build(BuildContext context) {
    // As wide as its text asks, up to the screen: large text cut a row short.
    final width = math.min(
      MediaQuery.textScalerOf(context).scale(maxWidth ?? _width),
      math.max(_width, MediaQuery.sizeOf(context).width - 32),
    );
    return FPopoverMenu.tiles(
      control: .managed(onChange: onChange),
      style: width == _width ? const .context() : .delta(maxWidth: width),
      menuAnchor: .topRight,
      childAnchor: .bottomRight,
      // Over the tab bar: the menu finds its room on the whole screen, so in the
      // tab's own overlay one opened low on a page would run under the bar.
      overlayLocation: .rootOverlay,
      menuBuilder: (_, controller, _) => [
        .group(
          children: [
            for (final action in actions)
              .tile(
                variant: action.destructive ? .destructive : .primary,
                prefix: AppIcon(action.icon, color: action.iconColor),
                title: Text(action.label, key: action.labelKey),
                onPress: () async {
                  final closed = controller.hide();
                  if (action.afterClose) await closed;
                  action.onPress();
                },
              ),
          ],
        ),
      ],
      builder: (_, controller, _) => AppIconButton(
        icon: icon,
        tooltip: tooltip,
        onPress: controller.toggle,
      ),
    );
  }
}
