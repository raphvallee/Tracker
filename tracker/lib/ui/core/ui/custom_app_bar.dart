import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/swipeable_text.dart';

class CustomAppBar extends StatelessWidget {
  const CustomAppBar(
    BuildContext context, {
    super.key,
    required this.title,
    this.scrollTitle = false,
    this.actionButton,
    this.trailing,
  });

  final String title;

  /// Whether a [title] too long for the bar scrolls sideways instead of being
  /// cut short.
  final bool scrollTitle;
  final ({String title, VoidCallback onPressed})? actionButton;

  /// Shown after [actionButton], e.g. an icon button or a menu.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // As tall as its text makes it: the theme's height is only the least.
    return PinnedHeaderSliver(
      // The page under it often paints without it.
      child: RepaintBoundary(
        child: ColoredBox(
          color: context.theme.colors.background,
          child: FHeader.nested(
            titleAlignment: .centerLeft,
            title: scrollTitle
                ? SwipeableText(title, key: ValueKey(title))
                : _ShrinkingTitle(title),
            prefixes: [
              if (ModalRoute.isFirstOf(context) == false)
                FButton(
                  variant: .ghost,
                  onPress: () => Navigator.maybePop(context),
                  child: const Icon(FLucideIcons.chevronLeft),
                ),
            ],
            suffixes: [
              if (actionButton != null)
                FButton(
                  variant: .ghost,
                  onPress: actionButton!.onPressed,
                  child: Text(actionButton!.title),
                ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A title that gives back what large text added before it is cut short.
class _ShrinkingTitle extends StatelessWidget {
  const _ShrinkingTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(100) / 100,
    );
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * scale),
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
