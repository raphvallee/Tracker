import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// How many edits are unsaved and, under it, the last one while it can be
/// undone ("Set removed, Bench Press").
class DraftSummary extends StatelessWidget {
  const DraftSummary({
    super.key,
    required this.count,
    required this.last,
    this.idle,
    this.color,
    this.noun = 'unsaved change',
  });

  final int count;

  /// The edit Undo takes back; null while there is none.
  final String? last;

  /// Shown in its place while there is none.
  final String? idle;

  /// The text's color; the page's own by default.
  final Color? color;

  final String noun;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final note = last ?? idle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          plural(noun, count),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.xs.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
        AnimatedSwap(
          child: note == null
              ? const SizedBox(key: ValueKey(null), width: double.infinity)
              : SizedBox(
                  key: ValueKey(note),
                  width: double.infinity,
                  child: Text(
                    note,
                    maxLines: last == null ? null : 1,
                    overflow: last == null ? null : TextOverflow.ellipsis,
                    style: theme.typography.body.xs3.copyWith(
                      color: color ?? theme.colors.mutedForeground,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// The Undo [button] of a bar of unsaved edits, opening its room while
/// there is an edit to undo.
class UndoReveal extends StatelessWidget {
  const UndoReveal({super.key, required this.shown, required this.button});

  final bool shown;
  final Widget button;

  @override
  Widget build(BuildContext context) => AnimatedReveal(
    axis: Axis.horizontal,
    child: shown
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: button,
          )
        : null,
  );
}

/// Whether a bar has to shorten its buttons to fit Undo: the smallest
/// phones, or large text.
bool isNarrowForUndo(BuildContext context) =>
    MediaQuery.sizeOf(context).width <
    MediaQuery.textScalerOf(context).scale(360);
