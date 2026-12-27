import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/settings_version.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';

Exercise _exercise(int id, String title, {bool timed = false}) => Exercise(
  title: title,
  primaryMuscle: [Muscle.chest],
  equipment: [Equipment.machine],
  timed: timed,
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
          supersetWithNext: true,
          sets: [
            PlannedSet(minReps: 8, maxReps: 10, instructions: 'Elbows in'),
          ],
        ),
        ExerciseItem(
          pattern: MovementPattern.chestFly,
          order: 1,
          sets: [PlannedSet(minReps: 12)],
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
    WorkoutSet(
      exerciseId: exerciseId,
      weight: 82.5,
      reps: 8,
      order: 1,
      rpe: 8,
      loggedAt: start.add(const Duration(minutes: 5)),
      restBeforeSeconds: 150,
      note: 'Shoulder hurt, stopped at 5',
      noteNextTime: true,
    ),
  ],
)..id = id;

Backup _backup() => Backup(
  exportedAt: DateTime.utc(2026, 11, 14, 21, 10),
  exercises: [
    _exercise(1, 'Chest press'),
    _exercise(2, 'Pec deck', timed: true),
  ],
  gyms: [
    Gym(
      name: 'Home gym',
      isPrimary: true,
      order: 0,
      machineSetups: [GymMachineSetup(exerciseId: 1, note: 'Seat 4')],
      unavailableExercises: [2],
    )..id = 1,
    Gym(
      name: 'Hotel',
      order: 1,
      perExerciseMultipliers: [
        GymExerciseMultiplier(
          exerciseId: 1,
          multiplier: 0.88,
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
    expect(read.gyms.first.unavailableExercises, [2]);
    // Its sets' reps are seconds: lost, they would read as reps.
    expect(read.exercises.last.timed, isTrue);
    expect(read.sessions.first.sets.last.rpe, 8);
    expect(read.sessions.first.sets.last.restBeforeSeconds, 150);
    expect(read.sessions.first.sets.last.setNote, (
      text: 'Shoulder hurt, stopped at 5',
      nextTime: true,
    ));
    expect(
      read.sessions.first.sets.last.loggedAt,
      DateTime.utc(2026, 11, 2, 17, 5).toLocal(),
    );
    expect(read.sessions.first.sets.first.type, SetType.warmup);
    expect(read.gyms.last.perExerciseMultipliers.single.multiplier, 0.88);
    expect(
      read.splits.single.splitDays.single.exercises.first.sets.single.maxReps,
      10,
    );
    expect(
      read
          .splits
          .single
          .splitDays
          .single
          .exercises
          .first
          .sets
          .single
          .instructions,
      'Elbows in',
    );
    expect(
      read.splits.single.splitDays.single.exercises.map(
        (e) => e.supersetWithNext,
      ),
      [true, false],
    );
    expect(read.settings, {'v': 5, 'unit': 'kilograms'});
    expect(read.toJson()['exportedAt'], '2026-11-14T21:10:00.000Z');
  });

  test('a plan past the limits is cut to them, its workouts kept', () {
    final backup = _backup();
    backup.splits.single
      ..title = 'a' * 250
      ..splitDays = [
        for (var i = 0; i <= maxPlanDays; i++)
          WorkoutSplitDay(
            title: 'Day',
            exercises: [
              ExerciseItem(
                exerciseId: 1,
                sets: [
                  PlannedSet(minReps: 0),
                  PlannedSet(minReps: 8, maxReps: 99999),
                ],
              ),
            ],
          ),
      ];
    final read = Backup.parse(backup.toJsonText());
    final split = read.splits.single;
    expect(split.title, hasLength(maxNameLength));
    expect(split.splitDays, hasLength(maxPlanDays));
    final sets = split.splitDays.first.exercises.single.sets;
    expect((sets.first.minReps, sets.last.maxReps), (1, maxHoldTarget));
    expect(read.sessions, hasLength(backup.sessions.length));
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
        '{"format":"tracker.backup","version":2,"exportedAt":"x"}',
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

  test('a value no editor takes is brought in range, its set kept', () {
    final backup = _backup();
    backup.sessions.first.sets.last
      ..weight = 999999
      ..reps = -3
      ..rpe = 42;
    backup.sessions.last.sets.last.reps = 5000;
    backup.gyms.last.isPrimary = true;
    final read = Backup.parse(backup.toJsonText());
    final set = read.sessions.first.sets.last;
    expect((set.weight, set.reps, set.rpe), (maximumWeight, minimumReps, null));
    // It may have been held for a time when logged: the longer limit.
    expect(read.sessions.last.sets.last.reps, 5000);
    expect(read.gyms.map((g) => g.isPrimary), [true, false]);
  });

  test('a backup is refused for what cannot be understood', () {
    void refused(void Function(Map<String, dynamic> json) damage) {
      final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
      damage(json);
      expect(() => Backup.fromJson(json), throwsA(isA<BackupException>()));
    }

    refused((json) => json['version'] = 1);
    refused((json) => json.remove('workouts'));
    refused((json) => json['settings'] = {'v': settingsVersion + 1});
    refused((json) => json['settings'] = {'v': '13'});
    refused((json) => json['settings'] = {'v': 14.0});
    refused((json) => json['settings'] = {'v': 0});
    refused((json) => json['workouts'][0]['sets'][0]['type'] = 'drop');
    refused((json) => json['exercises'][1]['id'] = 1);
  });

  test('a factor with fields since removed still restores', () {
    final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
    final factors = (json['gyms'] as List).last['machineFactors'] as List;
    (factors.single as Map<String, dynamic>).addAll({
      'manual': true,
      'estimate': 0.9,
    });
    final read = Backup.fromJson(json);
    expect(read.gyms.last.perExerciseMultipliers.single.multiplier, 0.88);
  });

  test('a split row of an unknown movement is left out', () {
    final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
    json['splits'][0]['days'][0]['exercises'][1]['movement'] = 'levitation';
    final rows = Backup.fromJson(json).splits.single.splitDays.single.exercises;
    expect((rows.single.exerciseId, rows.single.supersetWithNext), (1, false));
  });

  test('sets.csv has a row per set, quoted where needed', () {
    final lines = backupSetsCsv(_backup()).split('\r\n');
    expect(lines.first, startsWith('workout_id,started_at,ended_at,workout'));
    // Two sessions of two sets, the header and the trailing line break.
    expect(lines, hasLength(6));
    expect(lines[1], contains('"Push, ""heavy"""'));
    expect(
      lines[1],
      contains(',Hotel,Push day,Push,Chest press,W,warmup,20,10,'),
    );
    expect(lines[2], contains(',Chest press,1,working,82.5,8,,8,'));
    expect(lines[2], endsWith(':05:00,150,"Shoulder hurt, stopped at 5",true'));
    expect(lines[3], contains(',Home gym,,,Pec deck,W,'));
    // A timed exercise's sets hold seconds, in their own column.
    expect(lines[4], contains(',Pec deck,1,working,82.5,,8,8,'));
  });

  group('planBackupMerge', () {
    test('adding a backup to itself adds nothing', () {
      final merge = planBackupMerge(
        _backup(),
        _backup(),
        free: (exercise: 1, gym: 1, split: 1),
      );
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
        final merge = planBackupMerge(
          _backup(),
          current,
          free: (exercise: 6, gym: 4, split: 5),
        );

        // Chest press matches by name, Pec deck is new after the highest id.
        expect(merge.exercises.map((e) => (e.id, e.title)), [(6, 'Pec deck')]);

        // Both gyms are new; neither takes over as primary.
        expect(merge.gyms.map((g) => (g.id, g.name, g.isPrimary)), [
          (4, 'Home gym', false),
          (5, 'Hotel', false),
        ]);
        expect(merge.gyms.first.machineSetups.single.exerciseId, 5);
        expect(merge.gyms.first.unavailableExercises, [6]);
        // An estimate against another home gym is worked out again instead.
        expect(merge.gyms.last.perExerciseMultipliers, isEmpty);

        // Same name, other plan (exercise 1 is Squat here): added, renamed.
        expect(merge.splits.single.title, 'Push day 2');
        expect(merge.splits.single.id, 5);
        expect(
          merge.splits.single.splitDays.single.exercises.map(
            (e) => (e.exerciseId, e.pattern),
          ),
          [(5, null), (null, MovementPattern.chestFly)],
        );

        // The 4 Nov workout starts in the same minute as one here: skipped.
        expect(merge.skippedSessions, 1);
        final added = merge.sessions.single;
        expect(added.id, 10);
        expect(added.gymId, 5);
        expect(added.splitId, 5);
        expect(added.splitDayIndex, 0);
        expect(added.sets.map((s) => s.exerciseId), [5, 5]);
        expect(added.sets.map((s) => s.restBeforeSeconds), [null, 150]);
        expect(added.sets.last.loggedAt, isNotNull);
      },
    );

    test('keeps the sets of an exercise the backup does not hold', () {
      final backup = _backup();
      backup.sessions.first.sets.last.exerciseId = 99;
      final merge = planBackupMerge(
        backup,
        Backup(
          exportedAt: DateTime.utc(2026),
          exercises: const [],
          gyms: const [],
          splits: const [],
          sessions: const [],
        ),
        free: (exercise: 1, gym: 1, split: 1),
      );
      final sets = merge.sessions.first.sets;
      expect(sets, hasLength(2));
      expect(
        merge.exercises.map((e) => e.id),
        isNot(contains(sets.last.exerciseId)),
      );
    });

    test('keeps gyms apart unless the records say they are one', () {
      Backup phone({
        required List<Gym> gyms,
        List<WorkoutSession> sessions = const [],
      }) => Backup(
        exportedAt: DateTime.utc(2026, 11, 17),
        exercises: [_exercise(1, 'Chest press')],
        gyms: gyms,
        splits: const [],
        sessions: sessions,
      );
      Gym gym(int id, {bool isPrimary = false, String? seat}) => Gym(
        name: 'Gym',
        isPrimary: isPrimary,
        machineSetups: [
          if (seat != null) GymMachineSetup(exerciseId: 1, note: seat),
        ],
      )..id = id;
      final monday = DateTime.utc(2026, 11, 2, 17);
      final friday = DateTime.utc(2026, 11, 6, 17);

      // Two of one name here: the workouts say which one.
      final same = planBackupMerge(
        phone(
          gyms: [gym(1)],
          sessions: [
            _session(1, monday, 1, gymId: 1),
            _session(2, friday, 1, gymId: 1),
          ],
        ),
        phone(
          gyms: [gym(1), gym(2)],
          sessions: [_session(1, monday, 1, gymId: 1)],
        ),
        free: (exercise: 2, gym: 3, split: 1),
      );
      expect(same.gyms, isEmpty);
      expect(same.sessions.single.gymId, 1);

      // Nothing says so: apart, and only once.
      final theirs = phone(
        gyms: [
          gym(1, isPrimary: true),
          gym(2, seat: '4'),
        ],
        sessions: [_session(1, friday, 1, gymId: 1)],
      );
      final ours = phone(
        gyms: [gym(1, isPrimary: true)],
        sessions: [_session(1, monday, 1, gymId: 1)],
      );
      final merge = planBackupMerge(
        theirs,
        ours,
        free: (exercise: 2, gym: 2, split: 1),
      );
      expect(merge.gyms.map((g) => g.name), ['Gym 2', 'Gym 3']);
      expect(merge.sessions.single.gymId, 2);
      final again = planBackupMerge(
        theirs,
        phone(
          gyms: [...ours.gyms, ...merge.gyms],
          sessions: [...ours.sessions, ...merge.sessions],
        ),
        free: (exercise: 2, gym: 4, split: 1),
      );
      expect(again.isEmpty, isTrue);
    });

    test('adds a split that differs, and no plan twice', () {
      Backup phone(List<WorkoutSplit> splits) => Backup(
        exportedAt: DateTime.utc(2026, 11, 17),
        exercises: [_exercise(1, 'Chest press')],
        gyms: const [],
        splits: splits,
        sessions: const [],
      );
      WorkoutSplit rested(int id, String title) {
        final split = _split(id, title, 1);
        split.splitDays.single.exercises.first.restSeconds = 180;
        return split;
      }

      List<String> added(Backup from, List<WorkoutSplit> here) => [
        for (final s in planBackupMerge(
          from,
          phone(here),
          free: (exercise: 2, gym: 1, split: 9),
        ).splits)
          s.title,
      ];
      final theirs = phone([rested(1, 'Push day'), rested(2, 'Push day')]);
      expect(added(theirs, [_split(1, 'Push day', 1)]), ['Push day 2']);
      expect(
        added(theirs, [_split(1, 'Push day', 1), rested(2, 'Upper')]),
        isEmpty,
      );
    });

    test('takes the only gym of a name for the same, and adds it once', () {
      Backup phone({
        required List<Gym> gyms,
        List<WorkoutSession> sessions = const [],
      }) => Backup(
        exportedAt: DateTime.utc(2026, 11, 17),
        exercises: [_exercise(1, 'Chest press'), _exercise(2, 'Pec deck')],
        gyms: gyms,
        splits: const [],
        sessions: sessions,
      );
      Gym gym(
        int id,
        String name, {
        bool isPrimary = false,
        String? description,
        List<int> seats = const [],
      }) => Gym(
        name: name,
        description: description,
        isPrimary: isPrimary,
        machineSetups: [
          for (final exercise in seats)
            GymMachineSetup(exerciseId: exercise, note: 'Seat 4'),
        ],
      )..id = id;
      BackupMerge add(Backup from, Backup to) =>
          planBackupMerge(from, to, free: (exercise: 3, gym: 9, split: 1));

      // Both trained at their home gym, never on the same day.
      final home = add(
        phone(
          gyms: [gym(1, 'Gym', isPrimary: true)],
          sessions: [_session(1, DateTime.utc(2026, 11, 2), 1, gymId: 1)],
        ),
        phone(
          gyms: [gym(4, 'Gym', isPrimary: true)],
          sessions: [_session(1, DateTime.utc(2026, 11, 6), 1, gymId: 4)],
        ),
      );
      expect(home.gyms, isEmpty);
      expect(home.sessions.single.gymId, 4);

      // Another "Hotel", described differently.
      final theirs = phone(
        gyms: [
          gym(1, 'A', isPrimary: true),
          gym(2, 'Bee', seats: [1]),
          gym(3, 'Hotel', description: 'Paris', seats: [1, 2]),
        ],
      );
      final ours = phone(
        gyms: [
          gym(1, 'Bee', isPrimary: true),
          gym(2, 'Hotel', description: 'Berlin'),
        ],
      );
      final first = add(theirs, ours);
      expect(first.numberedGyms, ['Hotel 2']);
      final again = add(
        theirs,
        phone(
          gyms: [
            for (final g in ours.gyms)
              first.updatedGyms.where((u) => u.id == g.id).firstOrNull ?? g,
            ...first.gyms,
          ],
        ),
      );
      expect(again.isEmpty, isTrue);

      // The description still says which one, though trained at since.
      final later = add(
        phone(
          gyms: [gym(1, 'Hotel', description: 'Paris')],
          sessions: [_session(1, DateTime.utc(2026, 11, 2), 1, gymId: 1)],
        ),
        phone(
          gyms: [
            gym(1, 'Hotel'),
            gym(2, 'Hotel 2', description: 'Paris', seats: [1]),
          ],
          sessions: [_session(1, DateTime.utc(2026, 11, 6), 1, gymId: 2)],
        ),
      );
      expect(later.gyms, isEmpty);
      expect(later.sessions.single.gymId, 2);

      // Two of the backup's own are numbered alike: nothing the second time.
      final numbered = phone(
        gyms: [
          gym(1, 'Gym', description: 'P'),
          gym(2, 'Gym 2'),
        ],
      );
      final there = [gym(1, 'Gym', description: 'Q')];
      final added = add(numbered, phone(gyms: there));
      expect(
        add(numbered, phone(gyms: [...there, ...added.gyms])).isEmpty,
        isTrue,
      );

      // Most of its workouts were moved since: the name still finds it.
      final sessions = [
        for (var day = 1; day <= 3; day++)
          _session(day, DateTime.utc(2026, 11, day), 1, gymId: 1),
      ];
      final older = add(
        phone(
          gyms: [gym(1, 'Gym', description: 'Old')],
          sessions: sessions,
        ),
        phone(
          gyms: [
            gym(1, 'Gym', description: 'New'),
            gym(2, 'Hotel'),
          ],
          sessions: [
            sessions.first,
            for (final s in sessions.skip(1))
              _session(s.id, s.startTime, 1, gymId: 2),
          ],
        ),
      );
      expect(older.gyms, isEmpty);

      // "Fitness 24" is not a numbered "Fitness" with no "Fitness" here.
      final other = add(
        phone(gyms: [gym(1, 'Fitness')]),
        phone(gyms: [gym(1, 'Fitness 24')]),
      );
      expect(other.gyms.single.name, 'Fitness');
    });
  });
}
