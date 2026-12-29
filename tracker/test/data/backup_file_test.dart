import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/backup.dart';

Backup _backup() => Backup(
  exportedAt: DateTime.utc(2026, 11, 17, 9),
  exercises: [
    Exercise(
      title: 'Squat',
      primaryMuscle: [Muscle.quadriceps],
      equipment: [Equipment.barbell],
    )..id = 1,
  ],
  gyms: const [],
  splits: const [],
  sessions: const [],
);

void main() {
  test('the zip holds the backup, the CSV and the schema', () {
    final archive = ZipDecoder().decodeBytes(backupArchive(_backup()));
    expect(archive.files.map((f) => f.name), [
      backupJsonName,
      backupCsvName,
      backupSchemaName,
    ]);
    final read = readBackupFile(backupArchive(_backup()));
    expect(read.exercises.single.title, 'Squat');
  });

  test('backup.json on its own restores too', () {
    final read = readBackupFile(utf8.encode(_backup().toJsonText()));
    expect(read.exercises.single.title, 'Squat');
  });

  test('a zip with a changed byte is refused', () {
    final text = utf8.encode(_backup().toJsonText());
    final zip = ZipEncoder().encodeBytes(
      Archive()..addFile(
        ArchiveFile.bytes(backupJsonName, text)
          ..compression = CompressionType.none,
      ),
    );
    final at = latin1.decode(zip).indexOf('Squat');
    zip[at] = 'Z'.codeUnitAt(0);
    expect(() => readBackupFile(zip), throwsA(isA<BackupException>()));
  });

  test('a link in a zip is refused: it unpacks before its size is known', () {
    final zip = ZipEncoder().encodeBytes(
      Archive()
        ..addFile(ArchiveFile.string(backupJsonName, _backup().toJsonText()))
        ..addFile(ArchiveFile.symlink('other.bin', backupJsonName)),
    );
    expect(() => readBackupFile(zip), throwsA(isA<BackupException>()));
  });

  test('a zip without backup.json is refused', () {
    final zip = ZipEncoder().encodeBytes(
      Archive()..addFile(ArchiveFile.string('notes.txt', 'hi')),
    );
    expect(
      () => readBackupFile(zip),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('no backup.json'),
        ),
      ),
    );
  });
}
