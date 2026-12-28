import 'dart:async';
import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/splits/widgets/share_split_sheet.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

/// The app's data as files: a full backup to keep on a computer and restore
/// on any device, every set as a spreadsheet, every split to share.
class DataSettingsPage extends StatefulWidget {
  const DataSettingsPage({super.key});

  @override
  State<DataSettingsPage> createState() => _DataSettingsPageState();
}

enum _RestoreMode { add, replace }

class _DataSettingsPageState extends State<DataSettingsPage> {
  bool _busy = false;

  void _toast(String title, [String? description]) {
    if (!mounted) return;
    showToast(context, title, description: description);
  }

  void _failed(String title, [String? description]) {
    if (!mounted) return;
    showFailureToast(context, title, description: description);
  }

  /// Runs [work] with the rows disabled, logging and saying what failed.
  Future<void> _run(String what, Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on BackupException catch (error) {
      _failed('Could not restore.', error.message);
    } catch (error, stackTrace) {
      AppLog.error('data-$what', error, stackTrace);
      _failed('Could not $what.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Backup?> _backup() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return null;
    final settings = SettingsCubit.maybeOf(context)?.state.toJson();
    return readBackup(repo, settings: settings);
  }

  Future<void> _export() => _run('export', () async {
    final backup = await _backup();
    if (backup == null) return;
    final saved = await saveFile(
      name: backupFileName(backup.exportedAt),
      bytes: backupArchive(backup),
      mimeType: 'application/zip',
    );
    if (saved) {
      _toast(
        'Backup saved',
        '${_count(backup.sessions.length, 'workout')}, '
            '${_count(backup.splits.length, 'split')} and '
            '${_count(backup.exercises.length, 'exercise')}.',
      );
    }
  });

  Future<void> _exportCsv() => _run('export', () async {
    final backup = await _backup();
    if (backup == null) return;
    final day = backupFileName(backup.exportedAt)
        .replaceFirst('tracker-backup-', '')
        .replaceFirst('.zip', '');
    final saved = await saveFile(
      name: 'tracker-sets-$day.csv',
      bytes: utf8.encode(backupSetsCsv(backup)),
      mimeType: 'text/csv',
    );
    if (saved) _toast('Sets saved as CSV');
  });

  Future<void> _shareSplits() => _run('share the splits', () async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final saved = await repo.splits.getAll();
    if (!mounted) return;
    if (saved.isEmpty) {
      _failed('No splits yet', 'Make one in the Splits tab first.');
      return;
    }
    // What the Splits tab shows: drafts included, every exercise with sets.
    final drafts = context.read<SplitDraftsCubit>();
    final fallback = defaultSetTargetOf(context);
    final splits = [
      for (final split in saved..sort((a, b) => a.order.compareTo(b.order)))
        WorkoutSplit()..id = split.id,
    ];
    for (final (i, split) in saved.indexed) {
      drafts.draftOf(split, fallback: fallback).writeTo(splits[i]);
    }
    await showShareSplitSheet(context, splits: splits);
  });

  Future<void> _restore() => _run('restore', () async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final bytes = await pickFileBytes();
    if (bytes == null || !mounted) return;
    final backup = readBackupFile(bytes);
    final mode = await _askMode(backup);
    if (mode == null || !mounted) return;
    final settings = SettingsCubit.maybeOf(context);
    // The running workout is not stored yet: neither mode can see it.
    if (context.read<WorkoutCubit>().state.isInProgress) {
      _failed(
        'A workout is running',
        'Finish or discard it first, then restore.',
      );
      return;
    }
    switch (mode) {
      case _RestoreMode.add:
        final merge = await restoreByAdding(repo, backup);
        _refreshFactors(repo);
        _toast(
          merge.isEmpty ? 'Nothing new to add' : 'Backup added',
          _mergeSummary(merge),
        );
      case _RestoreMode.replace:
        final confirmed = await showConfirmSheet(
          context,
          title: 'Replace everything?',
          message:
              'Every workout, split, exercise and gym on this device is '
              'deleted and replaced by the backup. This cannot be undone.',
          confirmLabel: 'Replace everything',
          cancelLabel: 'Keep my data',
          tone: ConfirmTone.destructive,
        );
        if (!confirmed || !mounted) return;
        final drafts = context.read<SplitDraftsCubit>();
        final workout = context.read<WorkoutCubit>();
        final here = Navigator.of(context);
        await restoreByReplacing(repo, backup);
        // What was kept from before names records that are gone.
        drafts.discardAll();
        workout.forgetRestorable();
        if (here.mounted) HomePageSingleton().closeOtherPages(here);
        if (backup.settings case final saved?) settings?.restore(saved);
        _refreshFactors(repo);
        _toast(
          'Backup restored',
          '${_count(backup.sessions.length, 'workout')}, '
              '${_count(backup.splits.length, 'split')} and '
              '${_count(backup.exercises.length, 'exercise')}.',
        );
    }
  });

  /// The factors a restored file carries may be older than its workouts.
  void _refreshFactors(TrackerRepository repo) => unawaited(
    refreshGymFactors(repo).catchError(
      (Object error, StackTrace stack) =>
          AppLog.error('gym-factors', error, stack),
    ),
  );

  Future<_RestoreMode?> _askMode(Backup backup) => showFSheet<_RestoreMode>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (sheetContext) {
      final theme = sheetContext.theme;
      final muted = theme.colors.mutedForeground;
      return SheetSurface(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Restore backup',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Made ${dateTimeLabel(backup.exportedAt, dateFormatOf(sheetContext))}: '
              '${_count(backup.sessions.length, 'workout')}, '
              '${_count(backup.splits.length, 'split')}, '
              '${_count(backup.exercises.length, 'exercise')} and '
              '${_count(backup.gyms.length, 'gym')}.',
              style: theme.typography.body.xs.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            ItemCard(
              divider: .full,
              children: <FItemMixin>[
                FItem(
                  prefix: const Icon(FLucideIcons.listPlus),
                  title: const Text('Add to what is here'),
                  subtitle: wrappingText(
                    'Keeps everything on this device and adds the workouts, '
                    'splits, exercises and gyms it does not have yet. '
                    'Settings stay as they are.',
                  ),
                  onPress: () =>
                      Navigator.of(sheetContext).pop(_RestoreMode.add),
                ),
                DestructiveItem(
                  icon: FLucideIcons.replace,
                  title: 'Replace everything',
                  subtitle:
                      'This device becomes exactly the backup, settings '
                      'included. What is here now is deleted.',
                  onPress: () =>
                      Navigator.of(sheetContext).pop(_RestoreMode.replace),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: 'Backup and export',
      sections: <Widget>[
        SettingsSection(
          title: 'Backup',
          footer:
              'One zip file: backup.json with everything, sets.csv for '
              'spreadsheets and backup.schema.json, the types of '
              'backup.json to read it from any language. Nothing leaves '
              'this device unless you send the file somewhere.',
          children: [
            FItem(
              prefix: const Icon(FLucideIcons.download),
              title: const Text('Export all data'),
              subtitle: wrappingText(
                'Workouts, splits, exercises, gyms and settings',
              ),
              enabled: !_busy,
              onPress: _export,
            ),
            FItem(
              prefix: const Icon(FLucideIcons.upload),
              title: const Text('Restore from backup'),
              subtitle: wrappingText(
                'Add it to what is here, or replace everything',
              ),
              enabled: !_busy,
              onPress: _restore,
            ),
          ],
        ),
        SettingsSection(
          title: 'Use it elsewhere',
          children: [
            FItem(
              prefix: const Icon(FLucideIcons.sheet),
              title: const Text('Export sets as CSV'),
              subtitle: wrappingText(
                'One row per set: date, exercise, weight, reps, RPE',
              ),
              enabled: !_busy,
              onPress: _exportCsv,
            ),
            FItem(
              prefix: const Icon(FLucideIcons.share),
              title: const Text('Share all splits'),
              subtitle: wrappingText(
                'Every split in one file, QR code or text',
              ),
              enabled: !_busy,
              onPress: _shareSplits,
            ),
          ],
        ),
      ],
    );
  }
}

String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

String _mergeSummary(BackupMerge merge) {
  final added = <String>[
    if (merge.sessions.isNotEmpty) _count(merge.sessions.length, 'workout'),
    if (merge.splits.isNotEmpty) _count(merge.splits.length, 'split'),
    if (merge.exercises.isNotEmpty) _count(merge.exercises.length, 'exercise'),
    if (merge.gyms.isNotEmpty) _count(merge.gyms.length, 'gym'),
    if (merge.updatedGyms.isNotEmpty)
      'details to ${_count(merge.updatedGyms.length, 'gym')}',
  ];
  final numbered = merge.numberedGyms;
  final addedAs = numbered.isEmpty ? '' : ' Added as ${_and(numbered)}.';
  final skipped = merge.skippedSessions + merge.skippedSplits;
  final already = skipped == 0
      ? ''
      : '${added.isEmpty ? '' : ' '}${_count(skipped, 'item')} already here '
            'left as is.';
  if (added.isEmpty) return 'Everything in it is already here.';
  return 'Added ${_and(added)}.$addedAs$already';
}

String _and(List<String> items) => items.length == 1
    ? items.single
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
