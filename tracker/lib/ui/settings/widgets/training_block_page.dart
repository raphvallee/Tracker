import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/new_block_sheet.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// How many workouts [count] words: "1 workout", "12 workouts".
String _workouts(int count) => '$count ${count == 1 ? 'workout' : 'workouts'}';

/// The training blocks as a timeline, newest first: the one in view, with
/// its name and its undo, then the ones before it; starting another is
/// docked under it. A block only filters what is shown, so this page never
/// deletes anything.
class TrainingBlockPage extends StatefulWidget {
  const TrainingBlockPage({super.key});

  @override
  State<TrainingBlockPage> createState() => _TrainingBlockPageState();
}

class _TrainingBlockPageState extends State<TrainingBlockPage> with NewDay {
  /// The current block's week counts up to today.
  @override
  void onNewDay() => setState(() {});

  Future<void> _rename(BuildContext context, TrainingBlock block) async {
    final cubit = context.read<SettingsCubit>();
    final name = await showEditSheet<String>(
      context,
      builder: (_) => _RenameBlockSheet(initial: block.name ?? ''),
    );
    if (name == null) return;
    cubit.renameTrainingBlock(name);
  }

  Future<void> _undo(BuildContext context) async {
    final cubit = context.read<SettingsCubit>();
    final confirmed = await showConfirmSheet(
      context,
      title: 'Undo new block?',
      message:
          'You go back to your previous block. Your graphs and suggested '
          'weights include those workouts again.',
      confirmLabel: 'Undo new block',
      cancelLabel: 'Keep new block',
    );
    if (confirmed) cubit.undoTrainingBlock();
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepositoryScope.maybeOf(context);
    // Counted again when its tab is shown: workouts are logged in others.
    TabVisibilityScope.isActiveOf(context);
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) {
        final now = DateTime.now();
        final format = dateFormatOf(context);
        final blocks = state.trainingBlocks;
        final current = state.currentBlockAt(now);
        final currentIndex = current == null ? -1 : blocks.indexOf(current);

        // Workout counts are start-time property queries, cheap enough to
        // run here: sessions since a block start, minus sessions since the
        // next block's. Without a repository (tests) the counts stay hidden.
        int? sinceCount(DateTime? start) =>
            repo?.sessions.since(start).getStartTimesSync().length;
        int? betweenCount(int index) {
          if (repo == null) return null;
          final from = sinceCount(blocks[index].start)!;
          final to = index + 1 < blocks.length
              ? sinceCount(blocks[index + 1].start)!
              : 0;
          return from - to;
        }

        final earlier = <int>[for (var i = currentIndex - 1; i >= 0; i--) i];
        final beforeFirst = blocks.isEmpty || repo == null
            ? null
            : sinceCount(null)! - sinceCount(blocks.first.start)!;

        String? workouts(int? count) => count == null ? null : _workouts(count);
        final entries = <_TimelineEntry>[
          if (current == null)
            _TimelineEntry(
              current: true,
              title: 'All workouts are in view',
              lines: ['No block started', ?workouts(sinceCount(null))],
            )
          else
            _TimelineEntry(
              current: true,
              title: current.name ?? 'Current block',
              lines: [
                'Started ${shortDateLabel(current.start, format, now: now)}, '
                    'week ${weeksIntoBlock(current.start, now)}',
                ?workouts(sinceCount(current.start)),
              ],
              actions: [
                ('Rename', () => unawaited(_rename(context, current))),
                ('Undo new block', () => unawaited(_undo(context))),
              ],
            ),
          for (final index in earlier)
            _TimelineEntry(
              title: blocks[index].name ?? 'Block ${index + 1}',
              lines: [
                '${shortDateLabel(blocks[index].start, format, now: now)} to '
                    '${shortDateLabel(_dayBefore(blocks[index + 1].start), format, now: now)}',
                ?workouts(betweenCount(index)),
              ],
            ),
          if (beforeFirst != null && beforeFirst > 0)
            _TimelineEntry(
              title: 'Before your first block',
              lines: [_workouts(beforeFirst)],
            ),
        ];

        final what = Text(
          "Graphs, PRs and suggested weights count from a block's "
          'start. Nothing is deleted.',
          style: context.theme.typography.body.xs.copyWith(
            color: context.theme.colors.mutedForeground,
            height: 1.35,
          ),
        );
        // In large text the sentence ends the page: pinned with the button
        // it covers the blocks it is about.
        final tight = isTightOf(context);
        return SettingsScaffold(
          title: 'Training block',
          sections: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (i, entry) in entries.indexed)
                  _TimelineRow(entry: entry, last: i == entries.length - 1),
                if (tight)
                  Padding(padding: const EdgeInsets.only(top: 16), child: what),
              ],
            ),
          ],
          dock: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (!tight) ...[what, const SizedBox(height: 10)],
              AppButton(
                label: 'Start new block',
                onPress: () => unawaited(showNewBlockSheet(context)),
              ),
            ],
          ),
        );
      },
    );
  }
}

DateTime _dayBefore(DateTime day) => DateTime(day.year, day.month, day.day - 1);

/// A block on the timeline: its name, its dates and workouts, and what can
/// be done to it.
class _TimelineEntry {
  const _TimelineEntry({
    required this.title,
    required this.lines,
    this.current = false,
    this.actions = const [],
  });

  final String title;
  final List<String> lines;

  /// The block in view: its dot is filled and its name bigger.
  final bool current;
  final List<(String, VoidCallback)> actions;
}

/// [entry] beside its dot, a line running down to the next one.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.last});

  final _TimelineEntry entry;
  final bool last;

  static const double _dot = 11;
  static const double _gutter = 32;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final title = entry.current
        ? theme.typography.body.lg.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.3,
          )
        : theme.typography.body.md.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.3,
          );
    // The dot sits on the middle of the name's first line.
    final top =
        (MediaQuery.textScalerOf(context).scale(title.fontSize!) * 1.3 - _dot) /
        2;
    return Stack(
      children: <Widget>[
        if (!last)
          Positioned(
            top: top + _dot / 2,
            // To the next dot, whose own fill covers the end.
            bottom: 0,
            left: 4 + _dot / 2,
            width: 1,
            child: ColoredBox(color: colors.border),
          ),
        Positioned(
          top: top,
          left: 4,
          child: Container(
            width: _dot,
            height: _dot,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: entry.current ? colors.foreground : colors.background,
              border: Border.all(
                width: 2,
                color: entry.current
                    ? colors.foreground
                    : colors.mutedForeground,
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: _gutter, bottom: last ? 0 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(entry.title, style: title),
              for (final line in entry.lines)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    line,
                    style: theme.typography.body.sm.copyWith(
                      color: colors.mutedForeground,
                      height: 1.35,
                    ),
                  ),
                ),
              if (entry.actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final (label, onPress) in entry.actions)
                        AppButton.secondary(
                          wide: false,
                          label: label,
                          onPress: onPress,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Renames the current block: one field, Save keeps it, blank clears it.
class _RenameBlockSheet extends StatefulWidget {
  const _RenameBlockSheet({required this.initial});

  final String initial;

  @override
  State<_RenameBlockSheet> createState() => _RenameBlockSheetState();
}

class _RenameBlockSheetState extends State<_RenameBlockSheet> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text);

  @override
  Widget build(BuildContext context) => EditSheet(
    title: 'Rename block',
    onAction: _save,
    child: FTextField(
      control: FTextFieldControl.managed(controller: _name),
      inputFormatters: [TextLimitFormatter(maxNameLength)],
      label: const Text('Name'),
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      onSubmit: (_) => _save(),
    ),
  );
}
