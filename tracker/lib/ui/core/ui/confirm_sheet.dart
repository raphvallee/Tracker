import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';

// Every question the app asks before it goes on ("Delete Push Day?") is a
// bottom sheet: what happens on top, the action,
// and the way out under it. Closing it without an answer changes nothing.

/// How the action of a [ConfirmSheet] is drawn.
enum ConfirmTone {
  /// Ink: nothing is lost.
  plain,

  /// Red: saved data, logged sets or unsaved edits are gone afterwards.
  destructive,

  /// Blue: it logs into the running workout.
  live,
}

/// Asks in a [ConfirmSheet]. True for the action, false for [cancelLabel],
/// null when the sheet was closed without an answer.
Future<bool?> askInSheet(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  required String cancelLabel,
  ConfirmTone tone = ConfirmTone.plain,
  Widget? child,
}) => showFSheet<bool>(
  context: context,
  side: .btt,
  useRootNavigator: true,
  mainAxisMaxRatio: 0.9,
  builder: builtOnce(
    (_) => ConfirmSheet(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      tone: tone,
      child: child,
    ),
  ),
);

/// [askInSheet] for callers that only go on with a yes.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  ConfirmTone tone = ConfirmTone.plain,
  Widget? child,
}) async =>
    await askInSheet(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      tone: tone,
      child: child,
    ) ??
    false;

class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel,
    required this.cancelLabel,
    this.tone = ConfirmTone.plain,
    this.child,
  });

  final String title;
  final String message;

  /// What the action does ("Delete workout"); null when there is nothing to
  /// do but close the sheet.
  final String? confirmLabel;

  /// What stays as it is ("Keep workout").
  final String cancelLabel;
  final ConfirmTone tone;

  /// What the action does, shown: [ConfirmRows] or a [ConfirmComparison].
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    void close(bool answer) => closeOwnRoute(context, answer);
    return SheetSurface(
      scrollable: true,
      // Docked: a long list scrolls, the two answers stay in view.
      footerLine: false,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (confirmLabel case final label?) ...[
            if (tone == ConfirmTone.live)
              AccentButton(
                large: true,
                label: label,
                onPress: () => close(true),
              )
            else
              FButton(
                variant: tone == ConfirmTone.destructive
                    ? .destructive
                    : .primary,
                onPress: () => close(true),
                child: Text(label),
              ),
            const SizedBox(height: 12),
          ],
          FButton(
            variant: confirmLabel == null ? .outline : .ghost,
            onPress: () => close(false),
            child: Text(cancelLabel),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
              height: 1.35,
            ),
          ),
          if (child case final child?) ...[const SizedBox(height: 14), child],
        ],
      ),
    );
  }
}

/// One line of [ConfirmRows]: what it is about, and under it either a
/// [detail] or the value that goes ([before]) and the one that stays
/// ([after]).
class ConfirmRow {
  const ConfirmRow(this.title, {this.detail, this.before, this.after});

  final String title;
  final String? detail;
  final String? before;
  final String? after;
}

/// What goes or changes, a row each in an outlined card. The values sit under
/// the name, never beside it: a long name takes the full width and no value
/// breaks in two. Past [shown] rows it counts the rest, so the buttons stay
/// in view.
class ConfirmRows extends StatelessWidget {
  const ConfirmRows(this.rows, {super.key});

  static const shown = 4;

  final List<ConfirmRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final small = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
      height: 1.35,
    );
    final more = rows.length - shown;
    Widget line(ConfirmRow row) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(row.title, style: theme.typography.body.sm.copyWith(height: 1.3)),
        if (row.detail case final detail?) Text(detail, style: small),
        if (row.before != null || row.after != null)
          Wrap(
            spacing: 8,
            children: <Widget>[
              if (row.before case final before?)
                Text(
                  before,
                  style: small.copyWith(decoration: TextDecoration.lineThrough),
                ),
              if (row.after case final after?)
                Text(
                  after,
                  style: small.copyWith(
                    color: colors.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
      ],
    );
    final lines = <Widget>[
      for (final row in rows.take(shown)) line(row),
      if (more > 0) Text('and $more more', style: small),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (i, line) in lines.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : Border(top: BorderSide(color: colors.border)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 9,
                ),
                child: line,
              ),
            ),
        ],
      ),
    );
  }
}

/// A value and what it is: "80 kg × 8", "last time".
typedef ConfirmValue = ({String value, String label});

/// The value asked about beside the one to hold it against.
class ConfirmComparison extends StatelessWidget {
  const ConfirmComparison({
    super.key,
    required this.reference,
    required this.value,
  });

  final ConfirmValue reference;
  final ConfirmValue value;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget tile(ConfirmValue shown, {required bool asked}) => Expanded(
      child: Container(
        // The thicker outline takes its extra pixel from the padding.
        padding: EdgeInsets.symmetric(
          horizontal: asked ? 11 : 12,
          vertical: asked ? 9 : 10,
        ),
        decoration: BoxDecoration(
          color: theme.colors.card,
          border: Border.all(
            color: asked ? theme.colors.foreground : theme.colors.border,
            width: asked ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // A long value shrinks to fit a narrow tile.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                shown.value,
                maxLines: 1,
                style: theme.typography.body.lg.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              shown.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: <Widget>[
        tile(reference, asked: false),
        const SizedBox(width: 8),
        tile(value, asked: true),
      ],
    );
  }
}
