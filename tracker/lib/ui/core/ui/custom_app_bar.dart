import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/swipeable_text.dart';

/// Something to do in a page's title bar. A page says what it is and the bar
/// draws it, so no page can have a button there that looks its own way.
sealed class TitleBarAction {
  const TitleBarAction();

  /// The page's action in words, like "Edit" or "New".
  const factory TitleBarAction.text(
    String label, {
    required VoidCallback onPress,
  }) = _TextAction;

  const factory TitleBarAction.icon(
    IconData icon, {
    required String tooltip,
    required VoidCallback onPress,
  }) = _IconAction;

  /// An options menu, drawn as an [AppMenu].
  const factory TitleBarAction.menu({
    required String tooltip,
    required List<MenuAction> actions,
    IconData icon,
    double? maxWidth,
  }) = _MenuAction;

  Widget _build();
}

class _TextAction extends TitleBarAction {
  const _TextAction(this.label, {required this.onPress});

  final String label;
  final VoidCallback onPress;

  @override
  Widget _build() =>
      FButton(variant: .ghost, onPress: onPress, child: Text(label));
}

class _IconAction extends TitleBarAction {
  const _IconAction(this.icon, {required this.tooltip, required this.onPress});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPress;

  @override
  Widget _build() =>
      AppIconButton(icon: icon, tooltip: tooltip, onPress: onPress);
}

class _MenuAction extends TitleBarAction {
  const _MenuAction({
    required this.tooltip,
    required this.actions,
    this.icon = FLucideIcons.ellipsis,
    this.maxWidth,
  });

  final String tooltip;
  final List<MenuAction> actions;
  final IconData icon;
  final double? maxWidth;

  @override
  Widget _build() => AppMenu(
    tooltip: tooltip,
    actions: actions,
    icon: icon,
    maxWidth: maxWidth,
  );
}

class CustomAppBar extends StatelessWidget {
  const CustomAppBar(
    BuildContext context, {
    super.key,
    required this.title,
    this.scrollTitle = false,
    this.actions = const [],
  });

  final String title;

  /// Whether a [title] too long for the bar scrolls sideways instead of being
  /// cut short.
  final bool scrollTitle;

  final List<TitleBarAction> actions;

  @override
  Widget build(BuildContext context) {
    // As tall as its text makes it: the theme's height is only the least.
    return PinnedHeaderSliver(
      // The page under it often paints without it.
      child: RepaintBoundary(
        child: ColoredBox(
          color: context.theme.colors.background,
          child: PinnedTextScale(
            child: FHeader.nested(
              titleAlignment: .centerLeft,
              // Large text: a long title takes more lines at its size. Shrunk
              // to one line it is the smallest words on the page.
              title: _WholePixels(
                child: isTightOf(context)
                    ? Text(
                        title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(height: 1.15),
                      )
                    : scrollTitle
                    ? SwipeableText(title, key: ValueKey(title))
                    : ShrinkingText(title),
              ),
              prefixes: [
                if (ModalRoute.isFirstOf(context) == false)
                  FButton(
                    variant: .ghost,
                    semanticsLabel: 'Back',
                    onPress: () => Navigator.maybePop(context),
                    child: const AppIcon(FLucideIcons.chevronLeft),
                  ),
              ],
              suffixes: [for (final action in actions) action._build()],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] in a whole number of pixels across.
///
/// The header places its title between the buttons by subtracting their
/// widths from its own. Icons grow with the text, so those widths are
/// fractions, and a title that fills its room exactly then lands a rounding
/// error past it, which the header's layout throws on.
class _WholePixels extends StatelessWidget {
  const _WholePixels({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: constraints.maxWidth.floorToDouble(),
      ),
      child: child,
    ),
  );
}
