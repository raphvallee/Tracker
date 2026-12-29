import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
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
                : ShrinkingText(title),
            prefixes: [
              if (ModalRoute.isFirstOf(context) == false)
                FButton(
                  variant: .ghost,
                  semanticsLabel: 'Back',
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
