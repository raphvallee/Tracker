import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';

/// A button in words, picked by what it is for: how it looks follows from
/// that, so the same kind of action looks the same on every page.
///
/// What deletes is a `DestructiveButton`, what starts or advances a workout an
/// `AccentButton`, and an icon alone an `AppIconButton`.
class AppButton extends StatelessWidget {
  /// The main step of a page, a sheet or a bar: Done, Save. One in view.
  const AppButton({
    super.key,
    required this.label,
    required this.onPress,
    this.prefix,
    this.suffix,
    this.small = false,
  }) : _variant = .primary,
       _wide = !small;

  /// Another way on beside the main step, or an action of the row, card or
  /// notice it stands in: Undo, Swap.
  ///
  /// It is as wide as it can be, unless it is [small] or not [wide].
  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPress,
    this.prefix,
    this.suffix,
    this.small = false,
    bool wide = true,
  }) : _variant = .outline,
       _wide = wide && !small;

  /// What nobody has to press: adds one more, clears, resets or unfolds.
  const AppButton.quiet({
    super.key,
    required this.label,
    required this.onPress,
    this.prefix,
    this.suffix,
    this.small = false,
  }) : _variant = .ghost,
       _wide = false;

  /// Shrinks to stay on one line with large text.
  final String label;

  /// Null disables the button.
  final VoidCallback? onPress;
  final IconData? prefix;
  final IconData? suffix;

  /// For a button inside other content, like a row, a header or a bar, rather
  /// than under it.
  final bool small;

  final FButtonVariant _variant;
  final bool _wide;

  @override
  Widget build(BuildContext context) => FButton(
    variant: _variant,
    size: small ? .sm : .md,
    mainAxisSize: _wide ? .max : .min,
    onPress: onPress,
    prefix: prefix == null ? null : AppIcon(prefix),
    suffix: suffix == null ? null : AppIcon(suffix),
    // Not ShrinkingText: some pages measure their content before they lay it
    // out, which its LayoutBuilder cannot answer.
    child: Flexible(
      child: FittedBox(fit: .scaleDown, child: Text(label, maxLines: 1)),
    ),
  );
}
