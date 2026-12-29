import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// The name of something being made, typed where its title will stand: large
/// and without a box, [hint] in its place until there is one.
class NameField extends StatelessWidget {
  const NameField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.autofocus,
    this.label = 'Name',
    this.hint = 'Name',
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;

  /// What it is, for screen readers.
  final String label;
  final String hint;

  /// The keyboard's Done, which only hides the keyboard without it.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final style = theme.typography.body.xl.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      height: 1.25,
    );
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        label: label,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          inputFormatters: [
            FilteringTextInputFormatter.singleLineFormatter,
            TextLimitFormatter(maxNameLength),
          ],
          style: style,
          // A long name goes on under itself.
          maxLines: null,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.words,
          cursorColor: theme.colors.primary,
          onSubmitted: (_) => (onSubmitted ?? focusNode.unfocus)(),
          onTapOutside: (_) {},
          decoration: InputDecoration.collapsed(
            hintText: hint,
            hintStyle: style.copyWith(color: theme.colors.mutedForeground),
          ),
        ),
      ),
    );
  }
}
