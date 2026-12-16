import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/new_block_sheet.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';

/// One line on the Settings page saying which block is in view.
String trainingBlockSummary(SettingsState state) {
  final block = state.currentBlock;
  if (block == null) return 'All workouts';
  return 'Since ${shortDateLabel(block.start)}, '
      'week ${weeksIntoBlock(block.start, DateTime.now())}';
}

/// How many workouts [count] words: "1 workout", "12 workouts".
String _workouts(int count) => '$count ${count == 1 ? 'workout' : 'workouts'}';

/// The training blocks: the one in view, starting another and undoing it,
/// and the blocks before it. A block only filters what is shown, so this
/// page never deletes anything.
class TrainingBlockPage extends StatelessWidget {
  const TrainingBlockPage({super.key});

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
          'You go back to your previous block. Your graphs and suggestions '
          'include those workouts again.',
      confirmLabel: 'Undo new block',
      cancelLabel: 'Keep new block',
    );
    if (confirmed) cubit.undoTrainingBlock();
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepositoryScope.maybeOf(context);
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) {
        final now = DateTime.now();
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

        return SettingsScaffold(
          title: 'Training block',
          sections: <Widget>[
            SettingsSection(
              title: 'Current block',
              children: [
                if (current == null)
                  FItem(
                    title: const Text('All workouts are in view'),
                    subtitle: wrappingText(
                      'There is no current block, so graphs, records and '
                      'suggested weights include every workout.',
                    ),
                  )
                else
                  FItem(
                    title: Text(current.name ?? 'Current block'),
                    subtitle: wrappingText(
                      'Started ${shortDateLabel(current.start, now: now)}, '
                      'week ${weeksIntoBlock(current.start, now)}'
                      '${currentIndex >= 0 && repo != null ? ' · ${_workouts(sinceCount(current.start)!)}' : ''}',
                    ),
                    suffix: const Icon(FLucideIcons.chevronRight),
                    onPress: () => unawaited(_rename(context, current)),
                  ),
              ],
            ),
            SettingsSection(
              children: [
                SettingsLinkItem(
                  icon: FLucideIcons.flag,
                  title: 'Start a new block',
                  summary: 'Today, or backdated to when you came back',
                  onPress: () => unawaited(showNewBlockSheet(context)),
                ),
                if (current != null)
                  FItem(
                    prefix: const Icon(FLucideIcons.rotateCcw),
                    title: const Text('Undo new block'),
                    subtitle: wrappingText(
                      'Your graphs and suggestions include those workouts '
                      'again.',
                    ),
                    onPress: () => unawaited(_undo(context)),
                  ),
              ],
            ),
            if (earlier.isNotEmpty || (beforeFirst != null && beforeFirst > 0))
              SettingsSection(
                title: 'Earlier blocks',
                children: [
                  for (final index in earlier)
                    FItem(
                      title: Text(blocks[index].name ?? 'Block ${index + 1}'),
                      subtitle: wrappingText(
                        '${shortDateLabel(blocks[index].start, now: now)} to '
                        '${shortDateLabel(DateTime(blocks[index + 1].start.year, blocks[index + 1].start.month, blocks[index + 1].start.day - 1), now: now)}'
                        '${repo != null ? ' · ${_workouts(betweenCount(index)!)}' : ''}',
                      ),
                    ),
                  if (beforeFirst != null && beforeFirst > 0)
                    FItem(
                      title: const Text('Before your first block'),
                      subtitle: wrappingText(
                        'Before '
                        '${shortDateLabel(blocks.first.start, now: now)}'
                        '${repo != null ? ' · ${_workouts(beforeFirst)}' : ''}',
                      ),
                    ),
                ],
              ),
          ],
        );
      },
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
      label: const Text('Name'),
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      onSubmit: (_) => _save(),
    ),
  );
}
