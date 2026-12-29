import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';

/// The files inside an exported backup.
const backupJsonName = 'backup.json';
const backupCsvName = 'sets.csv';
const backupSchemaName = 'backup.schema.json';

/// The biggest file, and the biggest `backup.json` in one, that a restore
/// reads: a damaged or hostile one cannot claim the phone's memory.
const maxBackupBytes = 256 * 1024 * 1024;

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
  if (bytes.length > maxBackupBytes) throw _tooBig;
  final isZip = bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  if (!isZip) return Backup.parse(_text(bytes));
  final Archive archive;
  try {
    // A link is unpacked while the list is read, before the size check below.
    final entries = ZipDirectory().headers(
      InputMemoryStream(bytes),
      files: false,
    );
    if (entries.any((entry) => entry.externalFileAttributes >> 28 == 0xA)) {
      throw const FormatException('A backup has no links.');
    }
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
  if (file.size > maxBackupBytes) throw _tooBig;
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

/// What [backup] is compared with before it is added. A shared split brings
/// only plans, so nobody's workouts are read for one.
Future<Backup> readForAdding(TrackerRepository repo, Backup backup) async {
  if (!backup.shared) return readBackup(repo);
  final (exercises, splits) = await (
    repo.exercises.getAll(),
    repo.splits.getAll(),
  ).wait;
  return Backup(
    exportedAt: DateTime.now(),
    exercises: exercises,
    gyms: const [],
    splits: splits,
    sessions: const [],
  );
}

/// Adds what [backup] has that [repo] does not, and merges what [choices]
/// say (see [planBackupMerge]), in one transaction. Returns what was written.
Future<BackupMerge> restoreByAdding(
  TrackerRepository repo,
  Backup backup, {
  ImportChoices choices = const ImportChoices(),
}) async {
  // Planned on what is stored now, not on what was shown.
  final merge = planBackupMerge(
    backup,
    await readForAdding(repo, backup),
    free: await repo.freeIds(),
    choices: choices,
  );
  if (!merge.isEmpty) {
    await repo.putEverything(
      exercises: merge.exercises,
      changedExercises: merge.changedExercises,
      gyms: merge.gyms,
      updatedGyms: merge.updatedGyms,
      splits: merge.splits,
      changedSplits: merge.changedSplits,
      sessions: merge.sessions,
      changedSessions: merge.changedSessions,
    );
  }
  return merge;
}
