import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';

Exercise _exercise(int id, String title) => Exercise(
  title: title,
  primaryMuscle: [Muscle.chest],
  equipment: [Equipment.machine],
)..id = id;

WorkoutSplit _split(int id, String title, int exerciseId) => WorkoutSplit(
  title: title,
  order: 0,
  splitDays: [
    WorkoutSplitDay(
      title: 'Push',
      order: 0,
      exercises: [
        ExerciseItem(
          exerciseId: exerciseId,
          sets: [PlannedSet(minReps: 8, maxReps: 10)],
        ),
      ],
    ),
  ],
)..id = id;

WorkoutSession _session(
  int id,
  DateTime start,
  int exerciseId, {
  int? gymId,
  int? splitId,
}) => WorkoutSession(
  title: 'Push, "heavy"',
  startTime: start,
  endTime: start.add(const Duration(hours: 1)),
  gymId: gymId,
  splitId: splitId,
  splitDayIndex: splitId == null ? null : 0,
  sets: [
    WorkoutSet(
      exerciseId: exerciseId,
      weight: 20,
      reps: 10,
      type: SetType.warmup,
      order: 0,
    ),
    WorkoutSet(exerciseId: exerciseId, weight: 82.5, reps: 8, order: 1, rpe: 8),
  ],
)..id = id;

Backup _backup() => Backup(
  exportedAt: DateTime.utc(2026, 11, 14, 21, 10),
  exercises: [_exercise(1, 'Chest press'), _exercise(2, 'Pec deck')],
  gyms: [
    Gym(
      name: 'Home gym',
      isPrimary: true,
      order: 0,
      machineSetups: [GymMachineSetup(exerciseId: 1, note: 'Seat 4')],
    )..id = 1,
    Gym(
      name: 'Hotel',
      order: 1,
      multiplier: 0.9,
      perExerciseMultipliers: [
        GymExerciseMultiplier(
          exerciseId: 1,
          multiplier: 0.88,
          estimate: 0.88,
          samples: 3,
          spread: 0.02,
        ),
      ],
    )..id = 2,
  ],
  splits: [_split(1, 'Push day', 1)],
  sessions: [
    _session(1, DateTime.utc(2026, 11, 2, 17), 1, gymId: 2, splitId: 1),
    _session(2, DateTime.utc(2026, 11, 4, 17), 2, gymId: 1),
  ],
  settings: {'v': 5, 'unit': 'kilograms'},
);

void main() {
  test('backup.json round trips every record and reference', () {
    final backup = _backup();
    final read = Backup.parse(backup.toJsonText());
    expect(jsonEncode(read.toJson()), jsonEncode(backup.toJson()));
    expect(read.sessions.first.sets.last.rpe, 8);
    expect(read.sessions.first.sets.first.type, SetType.warmup);
    expect(read.gyms.last.perExerciseMultipliers.single.multiplier, 0.88);
    expect(
      read.splits.single.splitDays.single.exercises.single.sets.single.maxReps,
      10,
    );
    expect(read.settings, {'v': 5, 'unit': 'kilograms'});
    expect(read.toJson()['exportedAt'], '2026-11-14T21:10:00.000Z');
  });

  test('a backup refuses what is not one', () {
    expect(() => Backup.parse('nope'), throwsA(isA<BackupException>()));
    expect(
      () => Backup.parse('{"format":"tracker.backup","version":9}'),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('newer version'),
        ),
      ),
    );
    expect(
      () => Backup.parse(
        '{"format":"tracker.backup","version":1,"exportedAt":"x"}',
      ),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('damaged'),
        ),
      ),
    );
  });

  test('sets.csv has a row per set, quoted where needed', () {
    final lines = backupSetsCsv(_backup()).split('\r\n');
    expect(lines.first, startsWith('workout_id,started_at,ended_at,workout'));
    // Two sessions of two sets, the header and the trailing line break.
    expect(lines, hasLength(6));
    expect(lines[1], contains('"Push, ""heavy"""'));
    expect(
      lines[1],
      contains(',Hotel,Push day,Push,Chest press,1,warmup,20,10,'),
    );
    expect(lines[2], endsWith(',Chest press,2,working,82.5,8,8'));
    expect(lines[3], contains(',Home gym,,,Pec deck,1,'));
  });

  test('the schema is JSON and describes every top-level field', () {
    final schema = jsonDecode(backupJsonSchema) as Map<String, dynamic>;
    final properties = schema['properties'] as Map<String, dynamic>;
    expect(properties.keys, containsAll(_backup().toJson().keys));
    final defs = schema[r'$defs'] as Map<String, dynamic>;
    expect(defs.keys, containsAll(['Exercise', 'Gym', 'Split', 'Workout']));
  });

  group('planBackupMerge', () {
    test('adding a backup to itself adds nothing', () {
      final merge = planBackupMerge(_backup(), _backup());
      expect(merge.isEmpty, isTrue);
      expect(merge.skippedSessions, 2);
      expect(merge.skippedSplits, 1);
    });

    test(
      'brings in what is missing with fresh ids and remapped references',
      () {
        final current = Backup(
          exportedAt: DateTime.utc(2026, 11, 17),
          exercises: [_exercise(1, 'Squat'), _exercise(5, 'chest PRESS')],
          gyms: [Gym(name: 'My gym', isPrimary: true, order: 0)..id = 3],
          splits: [_split(4, 'Push day', 1)],
          sessions: [_session(9, DateTime.utc(2026, 11, 4, 17, 0, 30), 1)],
        );
        final merge = planBackupMerge(_backup(), current);

        // Chest press matches by name, Pec deck is new after the highest id.
        expect(merge.exercises.map((e) => (e.id, e.title)), [(6, 'Pec deck')]);

        // Both gyms are new; neither takes over as primary.
        expect(merge.gyms.map((g) => (g.id, g.name, g.isPrimary)), [
          (4, 'Home gym', false),
          (5, 'Hotel', false),
        ]);
        expect(merge.gyms.first.machineSetups.single.exerciseId, 5);
        expect(merge.gyms.last.perExerciseMultipliers.single.exerciseId, 5);

        // Same name, other plan (exercise 1 is Squat here): added, renamed.
        expect(merge.splits.single.title, 'Push day 2');
        expect(merge.splits.single.id, 5);
        expect(
          merge.splits.single.splitDays.single.exercises.single.exerciseId,
          5,
        );

        // The 4 Nov workout starts in the same minute as one here: skipped.
        expect(merge.skippedSessions, 1);
        final added = merge.sessions.single;
        expect(added.id, 10);
        expect(added.gymId, 5);
        expect(added.splitId, 5);
        expect(added.splitDayIndex, 0);
        expect(added.sets.map((s) => s.exerciseId), [5, 5]);
      },
    );
  });
}
