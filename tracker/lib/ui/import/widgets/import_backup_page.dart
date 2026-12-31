import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';
import 'package:tracker/ui/import/widgets/import_flow.dart';
import 'package:tracker/ui/import/widgets/import_items.dart';
import 'package:tracker/ui/import/widgets/import_question.dart';
import 'package:tracker/ui/import/widgets/import_words.dart';

/// Adds a backup to what is here: first what to bring at all, then a
/// question for each thing that looks like one here, then all of it to look
/// over.
class ImportBackupPage extends StatelessWidget {
  const ImportBackupPage({super.key, required this.backup});

  final Backup backup;

  @override
  Widget build(BuildContext context) => ImportFlow(
    incoming: backup,
    title: 'Import backup',
    importLabel: 'Import',
    overview: (context, cubit, state) => [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: state.step.type == ImportStepType.what
              ? _what(context, cubit, state)
              : _ready(context, cubit, state),
        ),
      ),
    ],
    onImported: (context, state, merge) => showToast(
      context,
      'Backup imported',
      description: importSentence(state, done: true),
    ),
  );

  List<Widget> _what(
    BuildContext context,
    ImportCubit cubit,
    ImportState state,
  ) {
    final merge = state.merge;
    final nothingNew =
        merge.fresh.isEmpty && merge.alike.isEmpty && merge.isEmpty;
    final already = [
      for (final kind in ImportKind.values.reversed)
        if (merge.already[kind] case final n? when n > 0) (kind, n),
    ];
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final made =
        'Made ${dateTimeLabel(backup.exportedAt, dateFormatOf(context))}.';
    return [
      ImportLead(
        title: nothingNew
            ? 'Everything in it is already here'
            : 'What do you want to import?',
        subtitle: nothingNew ? made : '$made Only what is new is listed.',
      ),
      const SizedBox(height: 16),
      ImportRange(cubit: cubit, state: state),
      if (ImportKinds.shows(state) || merge.alike.isNotEmpty)
        ImportKinds(cubit: cubit, state: state, withAlike: true),
      if (already.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: <Widget>[
              AppIcon(FLucideIcons.check, size: 16, color: muted),
              Expanded(
                child: Text(
                  '${listed([for (final (kind, n) in already) countOf(kind, n)])} '
                  '${already.length == 1 && already.single.$2 == 1 ? 'is' : 'are'} '
                  'already here.',
                  style: theme.typography.body.xs.copyWith(
                    color: muted,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _ready(
    BuildContext context,
    ImportCubit cubit,
    ImportState state,
  ) => [
    ImportAnswers(cubit: cubit, state: state),
    if (ImportKinds.shows(state)) ...[
      const SizedBox(height: 20),
      Semantics(
        header: true,
        child: Text(
          'Everything else',
          style: context.theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const SizedBox(height: 8),
      ImportKinds(cubit: cubit, state: state),
    ],
  ];
}
