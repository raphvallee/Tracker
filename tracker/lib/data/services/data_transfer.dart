import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/split_share.dart';

/// The files inside an exported backup.
const backupJsonName = 'backup.json';
const backupCsvName = 'sets.csv';
const backupSchemaName = 'backup.schema.json';

/// The biggest `backup.json` a restore reads, so a damaged or hostile zip
/// cannot claim the phone's memory.
const _maxBackupBytes = 256 * 1024 * 1024;

/// Everything in [repo] as a [Backup], with [settings] (the settings'
/// saved JSON) alongside.
Future<Backup> readBackup(
  TrackerRepository repo, {
  Map<String, dynamic>? settings,
  DateTime? now,
}) async {
  final (exercises, gyms, splits, sessions) = await (
    repo.exercises.getAll(),
    repo.gyms.getAll(),
    repo.splits.getAll(),
    repo.sessions.getAll(),
  ).wait;
  return Backup(
    exportedAt: now ?? DateTime.now(),
    exercises: exercises,
    gyms: gyms,
    splits: splits,
    sessions: sessions,
    settings: settings,
  );
}

/// The exported file: a zip of `backup.json` (everything, what a restore
/// reads), `sets.csv` (every set, for spreadsheets) and
/// `backup.schema.json` (the JSON's types, for any language).
Uint8List backupArchive(Backup backup) {
  final archive = Archive()
    ..addFile(ArchiveFile.string(backupJsonName, backup.toJsonText()))
    ..addFile(ArchiveFile.string(backupCsvName, backupSetsCsv(backup)))
    ..addFile(ArchiveFile.string(backupSchemaName, backupJsonSchema));
  return ZipEncoder().encodeBytes(archive);
}

/// What the backup file is called, by the day it was made.
String backupFileName(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'tracker-backup-${at.year}-${two(at.month)}-${two(at.day)}.zip';
}

/// Reads a backup from a file's [bytes]: the exported zip, or its
/// `backup.json` on its own. Throws [BackupException] otherwise.
Backup readBackupFile(List<int> bytes) {
  final isZip = bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  if (!isZip) {
    if (bytes.length > _maxBackupBytes) throw _tooBig;
    return Backup.parse(_text(bytes));
  }
  final Archive archive;
  try {
    // Verified, so a damaged file is refused and not read as other numbers.
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw const BackupException('This zip cannot be opened.');
  }
  final file =
      archive.findFile(backupJsonName) ??
      archive.files
          .where((f) => f.isFile && f.name.endsWith('/$backupJsonName'))
          .firstOrNull;
  if (file == null) {
    throw const BackupException(
      "This zip has no backup.json, so it isn't a Tracker backup.",
    );
  }
  if (file.size > _maxBackupBytes) throw _tooBig;
  final Uint8List content;
  try {
    content = file.content;
  } catch (_) {
    throw const BackupException(
      'This backup cannot be read: part of it is damaged.',
    );
  }
  return Backup.parse(_text(content));
}

const _tooBig = BackupException('This backup is too big to restore.');

String _text(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } catch (_) {
    throw const BackupException("This file isn't a Tracker backup.");
  }
}

/// Replaces everything in [repo] with [backup]'s records, ids kept, in one
/// transaction. Settings are the caller's to restore.
Future<void> restoreByReplacing(TrackerRepository repo, Backup backup) =>
    repo.putEverything(
      exercises: backup.exercises,
      gyms: backup.gyms,
      splits: backup.splits,
      sessions: backup.sessions,
      clearFirst: true,
    );

/// Adds what [backup] has that [repo] does not (see [planBackupMerge]), in
/// one transaction, and says what was added.
Future<BackupMerge> restoreByAdding(
  TrackerRepository repo,
  Backup backup,
) async {
  final merge = planBackupMerge(
    backup,
    await readBackup(repo),
    free: await repo.freeIds(),
  );
  if (!merge.isEmpty) {
    await repo.putEverything(
      exercises: merge.exercises,
      changedExercises: merge.changedExercises,
      gyms: merge.gyms,
      updatedGyms: merge.updatedGyms,
      splits: merge.splits,
      sessions: merge.sessions,
    );
  }
  return merge;
}

/// The library and split names a shared split is planned against.
Future<SplitImportPlan> planImport(
  TrackerRepository repo,
  SplitBundle bundle,
) async {
  final (library, splits) = await (
    repo.exercises.getAll(),
    repo.splits.getAll(),
  ).wait;
  return planSplitImport(
    bundle,
    library: library,
    splitTitles: splits.map((s) => s.title),
  );
}

/// Saves [plan]'s splits after the existing ones, adding the exercises the
/// library is missing, all in one transaction. Returns the new splits' ids
/// in the bundle's order.
Future<List<int>> importSplits(
  TrackerRepository repo,
  SplitImportPlan plan,
) async {
  final (library, splits) = await (
    repo.exercises.getAll(),
    repo.splits.getAll(),
  ).wait;
  var (exercise: exerciseId, gym: _, split: splitId) = await repo.freeIds();
  final created = <int, int>{};
  final exercises = [
    for (final index in plan.newExercises)
      plan.bundle.exercises[index].toExercise()
        ..title = plan.titleOf(index)
        ..id = created[index] = exerciseId++,
  ];
  var order = splits.isEmpty
      ? 0
      : splits.map((s) => s.order).reduce(math.max) + 1;
  final saved = [
    for (final (i, split) in plan.bundle.splits.indexed)
      WorkoutSplit(
        title: plan.titles[i],
        description: split.description,
        splitDays: plan.daysOf(split, created),
        order: order++,
      )..id = splitId++,
  ];
  await repo.putEverything(exercises: exercises, splits: saved);
  return [for (final split in saved) split.id];
}
