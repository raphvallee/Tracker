import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/draft_tag.dart';
import 'package:tracker/ui/core/ui/draft_undo.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

export 'package:tracker/ui/core/ui/draft_tag.dart';

/// "5 unsaved changes" with a Review button, in the unsaved accent, and
/// Undo for the last one.
class DraftStrip extends StatelessWidget {
  const DraftStrip({
    super.key,
    required this.count,
    required this.last,
    required this.onUndo,
    required this.onReview,
  });

  final int count;

  /// The edit [onUndo] takes back; null while there is none.
  final String? last;
  final VoidCallback onUndo;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final accents = TrackerAccents.of(context);
    final text = context.theme.typography.body.xs.copyWith(
      color: accents.draftInk,
      fontWeight: FontWeight.w600,
    );
    Widget button(Widget child, VoidCallback onPress, {String? tooltip}) =>
        FTappable(
          semanticsLabel: tooltip,
          onPress: onPress,
          child: Container(
            height: 40,
            constraints: const BoxConstraints(minWidth: 40),
            padding: EdgeInsets.symmetric(horizontal: tooltip == null ? 12 : 0),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: accents.draftLine),
            ),
            child: child,
          ),
        );
    final words = <Widget>[
      const DraftDot(),
      const SizedBox(width: 8),
      Expanded(
        child: DraftSummary(
          count: count,
          last: last,
          color: accents.draftInk,
          noun: last != null && isNarrowForUndo(context) && !isTightOf(context)
              ? 'change'
              : 'unsaved change',
        ),
      ),
    ];
    final actions = <Widget>[
      UndoReveal(
        shown: last != null,
        button: SizedBox(
          width: 40,
          child: FTooltip(
            tipBuilder: (_, _) => const Text('Undo'),
            child: button(
              AppIcon(FLucideIcons.undo2, size: 18, color: accents.draftInk),
              onUndo,
              tooltip: 'Undo',
            ),
          ),
        ),
      ),
      button(Text('Review', style: text), onReview),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: accents.draftSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      // In large text the buttons go under the words, as in every bar of
      // unsaved edits: beside them the count is cut short.
      child: isTightOf(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(children: words),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ],
            )
          : Row(children: [...words, ...actions]),
    );
  }
}

/// A day or exercise removed in the draft, struck through until the draft
/// is saved, with a way back.
class RemovedRow extends StatelessWidget {
  const RemovedRow({
    super.key,
    required this.label,
    required this.what,
    required this.onRestore,
    this.boxed = false,
  });

  final String label;

  /// What happened to it: "deleted", or "removed" for what stays in the
  /// library.
  final String what;
  final VoidCallback onRestore;

  /// Its own outlined box, instead of a divided row inside a list.
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        borderRadius: boxed ? BorderRadius.circular(12) : null,
        border: boxed
            ? Border.all(color: theme.colors.border)
            : Border(bottom: BorderSide(color: theme.colors.border)),
      ),
      child: Row(
        children: <Widget>[
          AppIcon(FLucideIcons.minus, size: 16, color: muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: label,
                    style: const TextStyle(
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  TextSpan(text: '  $what'),
                ],
              ),
              style: theme.typography.body.xs.copyWith(color: muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          AppButton.quiet(small: true, label: 'Restore', onPress: onRestore),
        ],
      ),
    );
  }
}
