import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/draft_tag.dart';
import 'package:tracker/ui/core/ui/draft_undo.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/max_width.dart';

/// The unsaved edits: how many, Undo for the last one, and Discard or Save,
/// in the unsaved accent.
class DraftSaveBar extends StatelessWidget {
  const DraftSaveBar({
    super.key,
    required this.count,
    required this.last,
    this.idle,
    this.busy = false,
    required this.onUndo,
    required this.onDiscard,
    required this.onSave,
  });

  final int count;

  /// The edit [onUndo] takes back; null while there is none.
  final String? last;

  /// Shown in its place while there is none.
  final String? idle;
  final bool busy;
  final VoidCallback onUndo;
  final VoidCallback onDiscard;
  final VoidCallback onSave;

  /// The room a page leaves under its last row to scroll clear of the bar.
  static double roomOf(BuildContext context) =>
      _stacks(context) ? 64 + MediaQuery.textScalerOf(context).scale(44) : 76;

  /// Whether the buttons go under the words: with large text, one row holds
  /// no more than the buttons.
  static bool _stacks(BuildContext context) =>
      MediaQuery.sizeOf(context).width <
      MediaQuery.textScalerOf(context).scale(265);

  @override
  Widget build(BuildContext context) {
    final accents = TrackerAccents.of(context);
    final narrow = isNarrowForUndo(context);
    final stacks = _stacks(context);
    final summary = Row(
      children: <Widget>[
        const DraftDot(),
        const SizedBox(width: 10),
        Expanded(
          child: DraftSummary(
            count: count,
            last: last,
            idle: idle,
            color: accents.draftInk,
            noun: narrow && !stacks && last != null
                ? 'change'
                : 'unsaved change',
          ),
        ),
      ],
    );
    final buttons = <Widget>[
      UndoReveal(
        shown: last != null,
        button: narrow
            ? AppIconButton(
                icon: FLucideIcons.undo2,
                tooltip: 'Undo',
                size: .sm,
                onPress: busy ? null : onUndo,
              )
            : FButton(
                variant: .outline,
                size: .sm,
                mainAxisSize: .min,
                onPress: busy ? null : onUndo,
                child: const Text('Undo'),
              ),
      ),
      DestructiveButton.quiet(
        label: 'Discard',
        size: .sm,
        mainAxisSize: .min,
        onPress: busy ? null : onDiscard,
      ),
      const SizedBox(width: 6),
      FButton(
        size: .sm,
        mainAxisSize: .min,
        onPress: busy ? null : onSave,
        child: const Text('Save'),
      ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accents.draftSoft,
        border: Border(top: BorderSide(color: accents.draftLine)),
      ),
      child: MaxWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: stacks
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    summary,
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: buttons,
                    ),
                  ],
                )
              : Row(
                  children: <Widget>[
                    Expanded(child: summary),
                    ...buttons,
                  ],
                ),
        ),
      ),
    );
  }
}
