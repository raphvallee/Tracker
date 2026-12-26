import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_diff.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';

/// Every unsaved change of [split], grouped by day with old and new values,
/// and the buttons that save or discard them all.
Future<void> showReviewChangesSheet(
  BuildContext context, {
  required WorkoutSplit split,
  required Map<int, String> names,
  required Set<int> timed,
}) {
  return showFSheet<void>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: (sheetContext) => BlocProvider.value(
      value: context.read<SplitDraftsCubit>(),
      child: _ReviewChanges(split: split, names: names, timed: timed),
    ),
  );
}

/// Why [draft] cannot be saved yet, or null when it can.
String? draftProblem(SplitDraft draft) {
  if (draft.title.trim().isEmpty) return 'Give the split a name to save it.';
  if (draft.days.any((day) => day.title.trim().isEmpty)) {
    return 'Name every day to save the split.';
  }
  return null;
}

/// Whether deleting day [index] of [draft] loses it for good: a day that was
/// never saved, and the only unsaved change. The draft goes with it, and Undo
/// too. A day with nothing in it is no loss.
bool losesDay(SplitDraft base, SplitDraft draft, int index) {
  final day = draft.days[index];
  return (day.exercises.isNotEmpty || day.description.trim().isNotEmpty) &&
      draft.removeDay(index) == base;
}

/// Asks before a day that [losesDay] goes.
Future<bool> confirmLoseDay(BuildContext context, DayDraft day) =>
    showConfirmSheet(
      context,
      title: 'Delete ${day.title.trim().isEmpty ? 'this day' : day.title}?',
      message: 'This day was never saved, so it cannot be restored.',
      confirmLabel: 'Delete day',
      cancelLabel: 'Keep day',
      tone: ConfirmTone.destructive,
    );

String _discardLabel(int count) =>
    count == 1 ? 'Discard change' : 'Discard changes';

/// Asks before the draft of the split called [title] goes, listing what each
/// change goes back to. A page that shows one day gives its [dayIndex]: the
/// question then names what else of the split goes with it.
Future<bool> confirmDiscardDraft(
  BuildContext context, {
  required String title,
  required SplitDraftEntry entry,
  required String Function(int exerciseId) nameOf,
  required Set<int> timed,
  int? dayIndex,
}) {
  final SplitDraftEntry(:base, :draft) = entry;
  final diff = diffSplit(base, draft, nameOf: nameOf, timed: timed);
  final elsewhere = dayIndex == null
      ? const <String>[]
      : [
          for (final day in diff.changedDays)
            if (day != dayIndex) _dayName(draft.days[day].title),
          for (final day in diff.removedDays) _dayName(base.days[day].title),
          if (base.title != draft.title) "the split's name",
          if (base.description != draft.description) "the split's description",
        ];
  return showConfirmSheet(
    context,
    title: 'Discard ${plural('change', diff.count)}?',
    message: dayIndex == null || elsewhere.isEmpty
        ? '$title goes back to how it was last saved:'
        : 'This covers the whole split, not only '
              '${_dayName(draft.days[dayIndex].title)}. It also discards your '
              'changes to ${_listed(elsewhere)}:',
    confirmLabel: _discardLabel(diff.count),
    cancelLabel: 'Keep editing',
    tone: ConfirmTone.destructive,
    child: ConfirmRows([for (final change in diff.changes) _undoneRow(change)]),
  );
}

String _dayName(String title) =>
    title.trim().isEmpty ? 'an untitled day' : title;

/// "A and B", "A, B and C".
String _listed(List<String> names) => names.length < 2
    ? names.join()
    : '${names.take(names.length - 1).join(', ')} and ${names.last}';

/// [change] taken back: the draft's value goes, the saved one stays.
ConfirmRow _undoneRow(SplitChange change) {
  final replaced = change.before != null && change.after != null;
  final where = [?change.group, ?change.detail].join('. ');
  return ConfirmRow(
    change.title,
    detail: where.isEmpty ? null : where,
    before: replaced ? change.after : null,
    after: replaced
        ? change.before
        : switch (change.kind) {
            SplitChangeKind.added => 'Removed',
            SplitChangeKind.removed || SplitChangeKind.changed => 'Restored',
            SplitChangeKind.moved => 'Moved back',
          },
  );
}

class _ReviewChanges extends StatefulWidget {
  const _ReviewChanges({
    required this.split,
    required this.names,
    required this.timed,
  });

  final WorkoutSplit split;
  final Map<int, String> names;

  /// The exercises held for a time.
  final Set<int> timed;

  @override
  State<_ReviewChanges> createState() => _ReviewChangesState();
}

class _ReviewChangesState extends State<_ReviewChanges> {
  bool _saving = false;

  String _nameOf(int id) => widget.names[id] ?? 'Exercise $id';

  Future<void> _save(SplitDraftsCubit drafts) async {
    setState(() => _saving = true);
    try {
      await drafts.save(widget.split.id);
      if (mounted) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      AppLog.error('split-save', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showFToast(
        context: context,
        title: const Text('Could not save the changes. They are still here.'),
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _discard(SplitDraftsCubit drafts, SplitDraftEntry entry) async {
    final confirmed = await confirmDiscardDraft(
      context,
      title: widget.split.title,
      entry: entry,
      nameOf: _nameOf,
      timed: widget.timed,
    );
    if (!confirmed || !mounted) return;
    drafts.discard(widget.split.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return BlocBuilder<SplitDraftsCubit, SplitDraftsState>(
      builder: (context, state) {
        final drafts = context.read<SplitDraftsCubit>();
        final entry = state.entries[widget.split.id];
        if (entry == null) {
          return SheetSurface(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No unsaved changes.',
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
          );
        }
        final diff = diffSplit(
          entry.base,
          entry.draft,
          nameOf: _nameOf,
          timed: widget.timed,
        );
        final problem = draftProblem(entry.draft);
        final groups = <String?, List<SplitChange>>{};
        for (final change in diff.changes) {
          (groups[change.group] ??= []).add(change);
        }
        return SheetSurface(
          scrollable: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Review changes',
                style: theme.typography.body.lg.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${entry.draft.title.isEmpty ? widget.split.title : entry.draft.title}, '
                '${plural('change', diff.count)}',
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
              for (final MapEntry(key: group, value: changes)
                  in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 6),
                  child: Text(
                    group ?? 'Split',
                    style: theme.typography.body.xs.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
                ItemCard(
                  children: <FItem>[
                    for (final change in changes) _changeItem(context, change),
                  ],
                ),
              ],
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    problem,
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FButton(
                onPress: _saving || problem != null
                    ? null
                    : () => _save(drafts),
                child: const Text('Save'),
              ),
              const SizedBox(height: 8),
              DestructiveButton(
                label: _discardLabel(diff.count),
                onPress: _saving ? null : () => _discard(drafts, entry),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One change: what changed, old struck through and new in bold.
FItem _changeItem(BuildContext context, SplitChange change) {
  final theme = context.theme;
  final accents = TrackerAccents.of(context);
  final colors = theme.colors;
  // Marks what a change took out; nothing here is pressed.
  // ignore: tracker_lints/raw_destructive_style
  final removed = colors.destructive;
  final (icon, background, foreground) = switch (change.kind) {
    SplitChangeKind.added => (
      FLucideIcons.plus,
      colors.muted,
      colors.foreground,
    ),
    SplitChangeKind.removed => (
      FLucideIcons.minus,
      removed.withValues(alpha: 0.12),
      removed,
    ),
    SplitChangeKind.changed => (
      FLucideIcons.pencil,
      accents.draftSoft,
      accents.draftInk,
    ),
    SplitChangeKind.moved => (
      FLucideIcons.arrowUpDown,
      colors.muted,
      colors.foreground,
    ),
  };
  final small = theme.typography.body.xs.copyWith(
    color: colors.mutedForeground,
  );
  return FItem(
    prefix: Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(shape: BoxShape.circle, color: background),
      child: Icon(icon, size: 14, color: foreground),
    ),
    title: _wrapping(change.title),
    subtitle: change.before != null && change.after != null
        ? Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: <Widget>[
              _wrapping(
                change.before!,
                style: small.copyWith(decoration: TextDecoration.lineThrough),
              ),
              Icon(
                FLucideIcons.arrowRight,
                size: 14,
                color: colors.mutedForeground,
              ),
              _wrapping(
                change.after!,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (change.detail != null)
                _wrapping(change.detail!, style: small),
            ],
          )
        : change.detail == null
        ? null
        : _wrapping(change.detail!),
  );
}

/// FItem cuts its text at one line; a change shows in full.
Widget _wrapping(String text, {TextStyle? style}) =>
    Text(text, softWrap: true, overflow: TextOverflow.visible, style: style);
