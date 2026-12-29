import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/settings_version.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/domain/services/rest_timer.dart';

Exercise _exercise(int id, String title, {bool timed = false}) => Exercise(
  title: title,
  primaryMuscle: [Muscle.chest],
  equipment: [Equipment.machine],
  timed: timed,
)..id = id;

WorkoutSplit _split(int id, String title, int exerciseId) => WorkoutSplit(
  title: title,
  order: 0,
  lastDayId: 1,
  splitDays: [
    WorkoutSplitDay(
      id: 1,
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
  splitDayId: splitId == null ? null : 1,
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

    // Without an end it would be missing from some screens: it ends when
    // its last set was logged.
    final json = backup.toJson();
    ((json['workouts']! as List).first as Map).remove('endTime');
    final ended = Backup.parse(jsonEncode(json)).sessions.first;
    expect(ended.endTime, ended.sets.last.loggedAt);
  });

  test('a plan past the limits is cut to them, its workouts kept', () {
    final backup = _backup();
    backup.splits.single
      ..title = 'a' * 250
      ..splitDays = [
        for (var i = 0; i <= maxPlanDays; i++)
          WorkoutSplitDay(
            // One character to a text field, and minutes to lay out.
            title: 'Day a${'\u0301' * 1000}',
            exercises: [
              ExerciseItem(
                exerciseId: 1,
                // More seconds than a timer can count.
                restSeconds: 9000000000000000,
                sets: [
                  PlannedSet(minReps: 0),
                  PlannedSet(minReps: 8, maxReps: 99999),
                ],
              ),
            ],
          ),
      ];
    backup.sessions.first
      ..title = 'a' * 250
      ..sets.last.note = 'a' * (maxDescriptionLength + 1);
    final read = Backup.parse(backup.toJsonText());
    final workout = read.sessions.first;
    expect(workout.title, hasLength(maxNameLength));
    expect(workout.sets.last.note, hasLength(maxDescriptionLength));
    final split = read.splits.single;
    expect(split.title, hasLength(maxNameLength));
    expect(split.splitDays, hasLength(maxPlanDays));
    expect(split.splitDays.first.title, 'Day');
    final row = split.splitDays.first.exercises.single;
    expect(row.restSeconds, maxRestSeconds);
    final sets = row.sets;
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
    // Not the limit: it would be the heaviest set there is.
    expect((set.weight, set.reps, set.rpe), (0, minimumReps, null));
    // It may have been held for a time when logged: the longer limit.
    expect(read.sessions.last.sets.last.reps, 5000);
    expect(read.gyms.map((g) => g.isPrimary), [true, false]);
  });

  test('ids that leave no room, or stand for something else, are moved', () {
    Backup read(int workoutId, int exerciseId) {
      final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
      json['workouts'][0]['id'] = workoutId;
      json['exercises'][0]['id'] = exerciseId;
      json['workouts'][0]['sets'][0]['exerciseId'] = exerciseId;
      json['splits'][0]['days'][0]['exercises'][0]['exerciseId'] = exerciseId;
      json['settings'] = {
        'graphs': [
          {'exerciseId': exerciseId},
        ],
      };
      return Backup.fromJson(json);
    }

    // The next id is the highest one plus one, and one below 1 is a movement.
    for (final id in [0x7fffffffffffffff, -5]) {
      final backup = read(0x7fffffffffffffff, id);
      final exercise = backup.exercises.first.id;
      expect(exercise, inInclusiveRange(1, 1 << 53));
      expect(backup.sessions.first.id, lessThan(1 << 53));
      expect(backup.sessions.first.sets.first.exerciseId, exercise);
      expect(
        backup.splits.single.splitDays.single.exercises.first.exerciseId,
        exercise,
      );
      expect(backup.settings!['graphs'], [
        {'exerciseId': exercise},
      ]);
      // The app's next backup, with what was added since, stays as it is.
      final next = read(backup.sessions.first.id + 1, exercise + 1);
      expect(next.sessions.first.id, backup.sessions.first.id + 1);
      expect(next.exercises.first.id, exercise + 1);
    }
  });

  test('a time no phone shows and an endless number are brought in range', () {
    final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
    json['workouts'][0]['startTime'] = '0001-01-01T00:00:00.000Z';
    json['workouts'][0]['endTime'] = '9999-12-31T00:00:00.000Z';
    json['gyms'][1]['machineFactors'][0]['spread'] = double.infinity;
    json['workouts'][0]['sets'][1]['weightKg'] = double.infinity;
    final read = Backup.fromJson(json);
    final workout = read.sessions.first;
    expect(workout.startTime.toUtc(), firstPhoneTime);
    expect(workout.endTime!.toUtc(), lastPhoneTime);
    expect(workout.sets.last.weight, 0);
    expect(read.gyms.last.perExerciseMultipliers.single.spread, 0);
    // It can be written again.
    expect(read.toJsonText(), isNotEmpty);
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
    expect(
      lines[2],
      endsWith(':05:00,150,"Shoulder hurt, stopped at 5",true,,'),
    );
    expect(lines[3], contains(',Home gym,,,Pec deck,W,'));
    // A timed exercise's sets hold seconds, in their own column.
    expect(lines[4], contains(',Pec deck,1,working,82.5,,8,8,'));

    // A name from a shared split is never a formula to a spreadsheet, in a
    // country where a semicolon starts a cell too, behind a quote or not.
    final hostile = _backup();
    hostile.exercises.first.title = '=HYPERLINK(A1); =A1;-1;up-down;"=A1';
    expect(
      backupSetsCsv(hostile),
      contains(""","'=HYPERLINK(A1); '=A1;'-1;up-down;""'=A1","""),
    );
  });

  test('half a character is replaced: Isar could never read it again', () {
    final json = jsonDecode(_backup().toJsonText()) as Map<String, dynamic>;
    json['exercises'][0]['title'] = 'Bench\udfff';
    expect(Backup.fromJson(json).exercises.first.title, 'Bench\uFFFD');
  });

  group('planBackupMerge', () {
    test('never matches a timed exercise with a counted one', () {
      Backup of(List<Exercise> exercises) => Backup(
        exportedAt: DateTime.utc(2026, 11, 17),
        exercises: exercises,
        gyms: const [],
        splits: const [],
        sessions: const [],
      );
      List<(int, String, bool)> added(Backup current) => [
        for (final e in planBackupMerge(
          of([_exercise(1, 'Plank', timed: true), _exercise(2, 'plank')]),
          current,
          free: (exercise: 10, gym: 1, split: 1),
        ).exercises)
          (e.id, e.title, e.timed),
      ];

      expect(added(of([])), [(10, 'Plank', true), (11, 'plank 2', false)]);
      expect(added(of([_exercise(3, 'Plank', timed: true)])), [
        (10, 'plank 2', false),
      ]);
      // Added a second time, the numbered copy is found.
      expect(
        added(
          of([_exercise(10, 'Plank', timed: true), _exercise(11, 'plank 2')]),
        ),
        isEmpty,
      );
      expect(
        added(of([_exercise(3, 'PLANK'), _exercise(4, 'plank', timed: true)])),
        isEmpty,
      );
    });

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
        expect(added.splitDayId, 1);
        expect(added.sets.map((s) => s.exerciseId), [5, 5]);
        expect(added.sets.map((s) => s.restBeforeSeconds), [null, 150]);
        expect(added.sets.last.loggedAt, isNotNull);
      },
    );

    test('keeps the sets of an exercise the backup does not hold', () {
      final backup = _backup();
      backup.sessions.first.sets.last.exerciseId = 99;
      backup.gyms.first.machineSetups = [
        ...backup.gyms.first.machineSetups,
        GymMachineSetup(exerciseId: 99, note: 'Seat 4'),
      ];
      BackupMerge add(Backup backup, Backup current, int free) =>
          planBackupMerge(
            backup,
            current,
            free: (exercise: free, gym: 10, split: 10),
          );
      final merge = add(
        backup,
        Backup(
          exportedAt: DateTime.utc(2026),
          exercises: const [],
          gyms: const [],
          splits: const [],
          sessions: const [],
        ),
        1,
      );
      final sets = merge.sessions.first.sets;
      expect(sets, hasLength(2));
      expect(
        merge.exercises.map((e) => e.id),
        isNot(contains(sets.last.exerciseId)),
      );

      // A later backup has them once more, and one workout more.
      final more = _session(7, DateTime.utc(2026, 11, 12, 17), 1);
      more.sets.last.exerciseId = 99;
      backup.sessions.add(more);
      final again = add(
        backup,
        Backup(
          exportedAt: DateTime.utc(2026),
          exercises: merge.exercises,
          gyms: merge.gyms,
          splits: merge.splits,
          sessions: merge.sessions,
        ),
        50,
      );
      expect(again.questions, isEmpty);
      expect(again.sessions.single.sets.last.exerciseId, sets.last.exerciseId);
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

    test('machines are matched by name at their gym, and sets follow', () {
      ExerciseMachine machine(int id, String name, {bool earlier = false}) =>
          ExerciseMachine(id: id, name: name, gymId: 1, earlier: earlier);
      Backup side(
        DateTime start,
        List<ExerciseMachine> machines,
        List<int?> setsOn,
      ) {
        final session = _session(1, start, 1, gymId: 1);
        for (final (i, set) in session.sets.indexed) {
          set.machineId = setsOn[i];
        }
        return Backup(
          exportedAt: start,
          exercises: [_exercise(1, 'Chest press')..machines = machines],
          gyms: [Gym(name: 'Home gym', isPrimary: true, order: 0)..id = 1],
          splits: const [],
          sessions: [session],
        );
      }

      final incoming = side(
        DateTime.utc(2026, 11, 2, 17),
        [
          machine(1, 'Stack', earlier: true),
          machine(2, 'Plates')..loading = MachineLoading.plates,
        ],
        [null, 2],
      );
      final read = Backup.parse(incoming.toJsonText());
      expect(jsonEncode(read.toJson()), jsonEncode(incoming.toJson()));

      final merge = planBackupMerge(
        read,
        side(
          DateTime.utc(2026, 11, 4, 17),
          [machine(1, 'Cable', earlier: true), machine(2, 'stack')],
          [null, 2],
        ),
        free: (exercise: 2, gym: 2, split: 1),
      );
      final press = merge.changedExercises.single;
      expect(press.machines.map((m) => (m.id, m.name, m.earlier)), [
        (1, 'Cable', true),
        (2, 'stack', false),
        (3, 'Plates', false),
      ]);
      expect(press.machines.last.loading, MachineLoading.plates);
      // The set with no machine was on their stack, not on the cable here.
      expect(merge.sessions.single.sets.map((s) => s.machineId), [2, 3]);
    });

    test('variants are matched by name, and sets and splits follow', () {
      Backup side(DateTime start, List<String> variants) {
        final session = _session(1, start, 1, gymId: 1);
        for (final set in session.sets) {
          set.machineId = 1;
        }
        final split = _split(1, 'Push day', 1);
        split.splitDays.single.exercises.first.variantId = 1;
        return Backup(
          exportedAt: start,
          exercises: [
            _exercise(1, 'Chest press')
              ..variants = [
                for (final (i, name) in variants.indexed)
                  ExerciseVariant(id: i + 1, name: name),
              ]
              ..machines = [ExerciseMachine(id: 1, gymId: 1, variantId: 1)],
          ],
          gyms: [Gym(name: 'Home gym', isPrimary: true, order: 0)..id = 1],
          splits: [split],
          sessions: [session],
        );
      }

      final incoming = side(DateTime.utc(2026, 11, 2, 17), [
        'Converging',
        'Variant 1',
      ]);
      final read = Backup.parse(incoming.toJsonText());
      expect(jsonEncode(read.toJson()), jsonEncode(incoming.toJson()));
      expect(
        backupSetsCsv(read).split('\r\n').elementAt(1),
        endsWith(',Converging'),
      );

      final merge = planBackupMerge(
        read,
        side(DateTime.utc(2026, 11, 4, 17), ['Variant 1', 'converging']),
        free: (exercise: 2, gym: 2, split: 2),
      );
      final press = merge.changedExercises.single;
      expect(press.variants.map((v) => v.name), ['Variant 1', 'converging']);
      final machine = press.machines.last;
      expect((machine.id, machine.variantId), (2, 2));
      expect(merge.sessions.single.sets.map((s) => s.machineId), [2, 2]);
      expect(merge.splits.single.splitDays.single.exercises.first.variantId, 2);
    });
  });

  group('planBackupMerge, what only the person can tell', () {
    final then = DateTime.utc(2026, 11, 2, 17);
    Backup side({
      required String gym,
      required String about,
      required String exercise,
      required int reps,
      double weight = 80,
      DateTime? start,
      Map<String, dynamic>? settings,
    }) {
      final split = _split(1, 'Push day', 1);
      split.splitDays.single.exercises.first.sets.single
        ..minReps = reps
        ..maxReps = null;
      final sessions = [
        _session(1, then, 1, gymId: 1, splitId: 1),
        if (start != null) _session(2, start, 1, gymId: 1, splitId: 1),
      ];
      sessions.first.sets.last.weight = weight;
      return Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: [_exercise(1, exercise)],
        gyms: [
          Gym(name: gym, description: about, isPrimary: true, order: 0)..id = 1,
        ],
        splits: [split],
        sessions: sessions,
        settings: settings,
      );
    }

    // Another phone at another gym of the chain: no workout is on both.
    final later = DateTime.utc(2026, 11, 9, 17);
    Backup theirs({double weight = 82.5}) {
      final backup = side(
        gym: 'Basic-Fit',
        about: 'Part-Dieu',
        exercise: 'DB Press',
        reps: 5,
        weight: weight,
        start: later,
      );
      backup.sessions.first.sets.last.reps = 9;
      return backup;
    }

    Backup mine() {
      final backup = side(
        gym: 'Basic-Fit',
        about: 'Lyon 3',
        exercise: 'Dumbbell Press',
        reps: 8,
      );
      // At no gym, so nothing says the two gyms are one.
      backup.sessions.single.gymId = null;
      return backup;
    }

    BackupMerge plan([
      ImportChoices choices = const ImportChoices(),
      Backup? incoming,
      Backup? current,
    ]) => planBackupMerge(
      incoming ?? theirs(),
      current ?? mine(),
      free: (exercise: 2, gym: 2, split: 2),
      choices: choices,
    );

    const gym = (kind: ImportKind.gym, id: 1);
    const press = (kind: ImportKind.exercise, id: 1);
    const push = (kind: ImportKind.split, id: 1);
    const workout = (kind: ImportKind.workout, id: 1);

    test('is asked in order, and unanswered changes nothing here', () {
      final merge = plan();
      expect(merge.questions.map((q) => (q.item, q.pick)), [
        (gym, ImportPick.keepBoth),
        (press, ImportPick.keepBoth),
        (push, ImportPick.keepBoth),
      ]);
      expect(merge.changedSplits, isEmpty);
      expect(merge.changedSessions, isEmpty);
      expect(merge.changedExercises, isEmpty);
      expect(merge.updatedGyms, isEmpty);
      expect(merge.gyms.single.name, 'Basic-Fit 2');
      expect(merge.splits.single.title, 'Push day 2');
      expect(merge.fresh, [(kind: ImportKind.workout, id: 2)]);
    });

    test('merged, everything new goes to what is here', () {
      final merge = plan(
        const ImportChoices().withPick([gym, press, push], ImportPick.merge),
      );
      expect(merge.gyms, isEmpty);
      expect(merge.exercises, isEmpty);
      expect(merge.splits, isEmpty);
      final added = merge.sessions.single;
      expect((added.gymId, added.splitId, added.splitDayId), (1, 1, 1));
      expect(added.sets.map((s) => s.exerciseId), [1, 1]);
      // Now the workout both have can be compared.
      final question = merge.questions.last as WorkoutQuestion;
      expect(question.pick, ImportPick.mine);
      expect(question.lines.single.mine!.weight, 80);
      expect(question.lines.single.theirs.weight, 82.5);
      expect(merge.changedSessions, isEmpty);
      // The split here keeps its own targets until a line says otherwise.
      final split = merge.questions.whereType<SplitQuestion>().single;
      expect(split.comparison.lines.single.takesTheirs, isFalse);
      expect(merge.changedSplits.single.id, 1);
    });

    test('a workout takes the numbers that were chosen', () {
      final merge = plan(
        const ImportChoices().withPick([press], ImportPick.merge).withPick([
          workout,
        ], ImportPick.theirs),
      );
      final changed = merge.changedSessions.single;
      expect(changed.id, 1);
      expect(changed.sets.map((s) => (s.weight, s.reps)), [
        (20, 10),
        (82.5, 9),
      ]);
      expect(changed.sets.last.note, 'Shoulder hurt, stopped at 5');

      // Mine for all of it takes back a set that was chosen on its own.
      final line = (merge.questions.last as WorkoutQuestion).lines.single;
      final one = const ImportChoices()
          .withPick([press], ImportPick.merge)
          .withSide(workout, line.id, pick: ImportPick.mine, theirs: true);
      expect(plan(one).changedSessions, hasLength(1));
      expect(
        plan(one.withPick([workout], ImportPick.mine)).changedSessions,
        isEmpty,
      );
    });

    test('names typed for what is added or merged are kept free', () {
      final merge = plan(
        const ImportChoices()
            .withName(gym, 'Basic-Fit Part-Dieu')
            .withPick([press], ImportPick.merge)
            .withName(press, 'Flat Press')
            .withName(push, 'push DAY'),
      );
      expect(merge.gyms.single.name, 'Basic-Fit Part-Dieu');
      expect(merge.changedExercises.single.title, 'Flat Press');
      expect(merge.splits.single.title, 'push DAY 2');
      // Another answer is another record: the name was for the first.
      expect(
        const ImportChoices().withName(press, 'Flat Press').withPick([
          press,
        ], ImportPick.merge).names,
        isEmpty,
      );
      // Its name in the backup is free: nothing else is called that.
      expect(
        plan(
          const ImportChoices()
              .withPick([press], ImportPick.merge)
              .withName(press, 'DB Press'),
        ).changedExercises.single.title,
        'DB Press',
      );
      // One that another new exercise was numbered to is taken.
      Backup library(List<Exercise> exercises) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: exercises,
        gyms: const [],
        splits: const [],
        sessions: const [],
      );
      final planks = plan(
        const ImportChoices()
            .withPick([press], ImportPick.merge)
            .withName(press, 'Plank'),
        library([_exercise(1, 'DB Press'), _exercise(2, 'Plank')]),
        library([
          _exercise(1, 'Dumbbell Press'),
          _exercise(3, 'Plank', timed: true),
        ]),
      );
      expect(planks.exercises.single.title, 'Plank 2');
      expect(planks.changedExercises.single.title, 'Plank 3');
    });

    test('left out, only what something else needs still comes', () {
      const all = [
        gym,
        press,
        push,
        workout,
        (kind: ImportKind.workout, id: 2),
      ];
      final nothing = plan(
        const ImportChoices().withLeftOut(all, leftOut: true),
      );
      expect(nothing.isEmpty, isTrue);
      expect(nothing.questions, isEmpty);
      // Nor is the one here renamed by an answer from before.
      expect(
        plan(
          const ImportChoices()
              .withPick([press], ImportPick.merge)
              .withName(press, 'Flat Press')
              .withLeftOut(all, leftOut: true),
        ).isEmpty,
        isTrue,
      );

      final workouts = plan(
        const ImportChoices().withLeftOut([gym, press, push], leftOut: true),
      );
      expect(workouts.needed, {gym, press});
      expect(workouts.questions.map((q) => q.item), [gym, press]);
      expect(workouts.splits, isEmpty);
      expect(workouts.sessions.single.splitId, isNull);
      expect(workouts.sessions.single.gymId, workouts.gyms.single.id);
    });

    test('merged once, the same backup asks and adds nothing again', () {
      final merge = plan(
        const ImportChoices().withPick([gym, press], ImportPick.merge).withPick(
          [push, workout],
          ImportPick.theirs,
        ),
      );
      final here = mine();
      final again = plan(
        const ImportChoices(),
        theirs(),
        Backup(
          exportedAt: DateTime.utc(2026, 11, 21),
          exercises: here.exercises,
          gyms: here.gyms,
          splits: merge.changedSplits,
          sessions: [...merge.changedSessions, ...merge.sessions],
        ),
      );
      expect(again.questions, isEmpty);
      expect(again.isEmpty, isTrue);
      expect(again.already.values, [1, 1, 1, 2]);
    });

    test('a split that was merged is not added after all', () {
      WorkoutSplit split(List<int> exercises) => WorkoutSplit(
        title: 'PPL',
        lastDayId: 1,
        splitDays: [
          WorkoutSplitDay(
            id: 1,
            title: 'Push',
            exercises: [
              for (final (i, id) in exercises.indexed)
                ExerciseItem(exerciseId: id, order: i),
            ],
          ),
        ],
      )..id = 1;
      Backup phone(List<WorkoutSplit> splits) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: [_exercise(1, 'Dip'), _exercise(2, 'Fly')],
        gyms: const [],
        splits: splits,
        sessions: const [],
      );
      // Twice in the backup, both go where the first one goes.
      final incoming = phone([
        split([2]),
        split([2])..id = 4,
      ]);
      final merge = plan(
        const ImportChoices().withPick([push], ImportPick.merge),
        incoming,
        phone([
          split([1]),
        ]),
      );
      expect(merge.splits, isEmpty);
      expect(merge.splitIds, {1: 1, 4: 1});
      expect(
        merge.changedSplits.single.splitDays.single.exercises.map(
          (row) => row.exerciseId,
        ),
        unorderedEquals([1, 2]),
      );
      final again = plan(
        const ImportChoices(),
        incoming,
        phone(merge.changedSplits),
      );
      expect(again.questions.single.pick, ImportPick.mine);
      expect(again.isEmpty, isTrue);
      // Left out, the second one does not come in its place. Both are known
      // all the same when the split is here, a machine chosen since.
      final leftOut = const ImportChoices().withLeftOut([push], leftOut: true);
      expect(plan(leftOut, incoming, phone(const [])).splits, isEmpty);
      final here = split([2]);
      here.splitDays.single.exercises.single.variantId = 7;
      expect(plan(leftOut, incoming, phone([here])).splitIds, {1: 1, 4: 1});
    });

    test('left out, an exercise is not merged by a split without it', () {
      Backup phone(List<Exercise> exercises, int inSplit) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: exercises,
        gyms: const [],
        splits: [
          WorkoutSplit(
            title: 'PPL',
            lastDayId: 1,
            splitDays: [
              WorkoutSplitDay(
                id: 1,
                title: 'Push',
                exercises: [ExerciseItem(exerciseId: inSplit)],
              ),
            ],
          )..id = 1,
        ],
        sessions: const [],
      );
      final merge = plan(
        const ImportChoices()
            .withPick([press, push], ImportPick.merge)
            .withName(press, 'Flat Press')
            .withLeftOut([press], leftOut: true),
        phone([_exercise(1, 'DB Press'), _exercise(2, 'Fly')], 2),
        phone([_exercise(1, 'Dumbbell Press')], 1),
      );
      expect(merge.changedSplits, hasLength(1));
      expect(merge.changedExercises, isEmpty);
      expect(merge.needed, {(kind: ImportKind.exercise, id: 2)});
      // Nor does a line of the split show the name typed for it.
      final split = merge.questions.whereType<SplitQuestion>().single;
      expect(split.comparison.lines.map((line) => line.label), [
        'Push, Fly',
        'Push, Dumbbell Press',
      ]);
    });

    test('left out, an exercise takes nothing from the one it is not', () {
      Backup library(List<Exercise> exercises) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: exercises,
        gyms: const [],
        splits: const [],
        sessions: const [],
      );
      final merge = plan(
        const ImportChoices().withPick([press], ImportPick.merge).withLeftOut([
          press,
        ], leftOut: true),
        library([
          _exercise(1, 'Plank-2', timed: true),
          _exercise(2, 'Plank', timed: true)
            ..machines = [ExerciseMachine(id: 1, name: 'Mat')],
        ]),
        library([_exercise(1, 'Plank'), _exercise(2, 'Plank 2', timed: true)]),
      );
      expect(merge.changedExercises.single.machines.single.name, 'Mat');
    });

    test('kept apart, its sets are not missing in the workout here', () {
      final current = mine();
      final first = plan(const ImportChoices(), theirs(), current);
      expect(first.exercises.single.title, 'DB Press');
      final again = plan(
        const ImportChoices(),
        theirs(),
        Backup(
          exportedAt: DateTime.utc(2026, 11, 21),
          exercises: [...current.exercises, ...first.exercises],
          gyms: [...current.gyms, ...first.gyms],
          splits: [...current.splits, ...first.splits],
          sessions: [...current.sessions, ...first.sessions],
        ),
      );
      expect(again.questions, isEmpty);
      expect(again.isEmpty, isTrue);
    });

    test('a set is not offered twice under another exercise', () {
      Backup phone(
        Map<int, String> names,
        List<(int exercise, double weight)> sets,
      ) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: [
          for (final MapEntry(key: id, value: name) in names.entries)
            _exercise(id, name),
        ],
        gyms: const [],
        splits: const [],
        sessions: [
          WorkoutSession(
            title: 'Pull',
            startTime: then,
            endTime: then,
            sets: [
              for (final (i, (id, weight)) in sets.indexed)
                WorkoutSet(exerciseId: id, weight: weight, reps: 8, order: i),
            ],
          )..id = 1,
        ],
      );
      // Kept apart under a typed name, which the backup does not know.
      final file = phone({1: 'DB Row'}, [(1, 60)]);
      final here = phone({1: 'Dumbbell Row', 2: 'Fly'}, [(2, 10)]);
      final answers = const ImportChoices()
          .withPick([press], ImportPick.keepBoth)
          .withName(press, 'Heavy pull')
          .withPick([workout], ImportPick.theirs);
      final first = planBackupMerge(
        file,
        here,
        free: (exercise: 3, gym: 1, split: 1),
        choices: answers,
      );
      expect(first.changedSessions.single.sets.map((s) => s.exerciseId), [
        2,
        3,
      ]);
      expect(
        planBackupMerge(
          file,
          Backup(
            exportedAt: DateTime.utc(2026, 11, 21),
            exercises: [...here.exercises, ...first.exercises],
            gyms: const [],
            splits: const [],
            sessions: first.changedSessions,
          ),
          free: (exercise: 4, gym: 1, split: 1),
          choices: answers,
        ).changedSessions,
        isEmpty,
      );
      // Under an exercise that is gone here, while the others are offered.
      final gone = plan(
        const ImportChoices(),
        phone({1: 'Row', 2: 'Bench'}, [(1, 60), (2, 80)]),
        phone({5: 'Bench'}, [(9, 60)]),
      );
      final lines = gone.questions.whereType<WorkoutQuestion>().single.lines;
      expect(lines.map((line) => line.exercise), ['Bench']);
    });

    test('merged where only the order differs, a split stays', () {
      Backup phone(List<int> days) => Backup(
        exportedAt: DateTime.utc(2026, 11, 20),
        exercises: const [],
        gyms: const [],
        splits: [
          WorkoutSplit(
            title: 'PPL',
            lastDayId: 2,
            splitDays: [
              for (final (i, id) in days.indexed)
                WorkoutSplitDay(id: id, title: 'Day $id', order: i),
            ],
          )..id = 1,
        ],
        sessions: const [],
      );
      final merge = plan(
        const ImportChoices().withPick([push], ImportPick.merge),
        phone([2, 1]),
        phone([1, 2]),
      );
      expect(merge.questions.single.pick, ImportPick.mine);
      expect(merge.isEmpty, isTrue);
    });
  });

  group('split days', () {
    WorkoutSplit split(List<(int, String)> days) => WorkoutSplit(
      title: 'PPL',
      lastDayId: 3,
      splitDays: [
        for (final (i, (id, title)) in days.indexed)
          WorkoutSplitDay(id: id, title: title, order: i),
      ],
    )..id = 1;
    WorkoutSession workout(String title, int dayId, int day) => WorkoutSession(
      title: title,
      startTime: DateTime(2026, 3, day),
      splitId: 1,
      splitDayId: dayId,
    )..id = day;
    Backup backup(WorkoutSplit split, List<WorkoutSession> sessions) => Backup(
      exportedAt: DateTime(2026, 3, 20),
      exercises: const [],
      gyms: const [],
      splits: [split],
      sessions: sessions,
    );

    test('added to the same split, workouts take its day ids', () {
      final merge = planBackupMerge(
        backup(split([(1, 'Push'), (2, 'Pull')]), [
          workout('Pull', 2, 1),
          workout('Legs', 3, 2),
        ]),
        backup(split([(7, 'Push'), (9, 'Pull')]), const []),
        free: (exercise: 1, gym: 1, split: 2),
      );
      expect(merge.splits, isEmpty);
      // The day removed before the export names none here.
      expect(merge.sessions.map((s) => s.splitDayId), [9, null]);
    });
  });
}
