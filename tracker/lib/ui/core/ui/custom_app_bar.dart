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
    final style = context.theme.headerStyles.nested;
    final topInset = MediaQuery.paddingOf(context).top;
    return SliverPersistentHeader(
      pinned: true,
      delegate: _PinnedHeaderDelegate(
        extent: style.constraints.minHeight + topInset,
        background: context.theme.colors.background,
        child: FHeader.nested(
          titleAlignment: .centerLeft,
          title: scrollTitle
              ? SwipeableText(title, key: ValueKey(title))
              : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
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
    );
  }
}

class _PinnedHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _PinnedHeaderDelegate({
    required this.extent,
    required this.background,
    required this.child,
  });

  final double extent;
  final Color background;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) =>
      // The page under it often paints without it.
      RepaintBoundary(
        child: ColoredBox(color: background, child: child),
      );

  @override
  bool shouldRebuild(_PinnedHeaderDelegate old) =>
      extent != old.extent ||
      background != old.background ||
      child != old.child;
}
