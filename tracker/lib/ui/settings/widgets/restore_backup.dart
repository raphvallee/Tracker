import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// Asks for a backup file and reads it; null when the person backed out.
/// Throws a [BackupException] for a file that is none.
Future<Backup?> pickBackup() async {
  final bytes = await pickFileBytes(maxBytes: maxBackupBytes);
  return bytes == null ? null : compute(readBackupFile, bytes);
}

/// Deletes everything here and puts [backup] in its place, settings included,
/// then says what came back. Pages open elsewhere close: they hold records
/// that are gone.
Future<void> replaceWithBackup(BuildContext context, Backup backup) async {
  final repo = RepositoryScope.maybeOf(context);
  if (repo == null) return;
  final settings = SettingsCubit.maybeOf(context);
  final drafts = context.read<SplitDraftsCubit>();
  final workout = context.read<WorkoutCubit>();
  final here = Navigator.of(context);
  await restoreByReplacing(repo, backup);
  // What was kept from before names records that are gone.
  drafts.discardAll();
  workout.forgetRestorable();
  if (here.mounted) HomePageSingleton().closeOtherPages(here);
  if (backup.settings case final saved?) settings?.restore(saved);
  // The factors the file carries may be older than its workouts.
  unawaited(
    refreshGymFactors(repo).catchError(
      (Object error, StackTrace stack) =>
          AppLog.error('gym-factors', error, stack),
    ),
  );
  if (!context.mounted) return;
  showToast(
    context,
    'Backup restored',
    description:
        '${plural('workout', backup.sessions.length)}, '
        '${plural('split', backup.splits.length)} and '
        '${plural('exercise', backup.exercises.length)}.',
  );
}
