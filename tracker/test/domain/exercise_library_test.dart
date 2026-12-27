import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/exercise_library.dart';

Exercise _exercise(
  int id,
  String title,
  List<Muscle> muscles, {
  List<Equipment> equipment = const [Equipment.barbell],
  required MovementPattern movement,
}) => Exercise(
  title: title,
  primaryMuscle: muscles,
  equipment: equipment,
  movementPatterns: [movement],
)..id = id;

WorkoutSession _session(
  DateTime start,
  List<WorkoutSet> sets, {
  int? splitId,
  int? dayId,
}) => WorkoutSession(
  startTime: start,
  sets: sets,
  splitId: splitId,
  splitDayId: dayId,
);

WorkoutSet _set(
  int exerciseId,
  double weight,
  double reps, {
  bool warmup = false,
}) => WorkoutSet(
  exerciseId: exerciseId,
  weight: weight,
  reps: reps,
  type: warmup ? SetType.warmup : SetType.working,
);

void main() {
  final now = DateTime(2026, 11, 14, 12);
  final bench = _exercise(1, 'Bench Press', [
    Muscle.chest,
  ], movement: MovementPattern.chestPress);
  final row = _exercise(2, 'Barbell Row', [
    Muscle.lats,
    Muscle.traps,
  ], movement: MovementPattern.row);
  final pullUp = _exercise(
    3,
    'Pull Up',
    [Muscle.lats],
    equipment: [Equipment.bodyweight],
    movement: MovementPattern.verticalPull,
  );
  final deadlift = _exercise(4, 'Deadlift', [
    Muscle.lowerBack,
    Muscle.hamstrings,
  ], movement: MovementPattern.hipHinge);
  final crunch = _exercise(
    5,
    'cable crunch',
    [Muscle.abdominals, Muscle.obliques],
    equipment: [Equipment.cable],
    movement: MovementPattern.coreFlexion,
  );

  WorkoutSplit split(int id, String title, Map<String, List<int>> days) =>
      WorkoutSplit(
        title: title,
        splitDays: [
          for (final (i, MapEntry(key: day, value: ids))
              in days.entries.indexed)
            WorkoutSplitDay(
              id: i + 1,
              title: day,
              exercises: [for (final id in ids) ExerciseItem(exerciseId: id)],
            ),
        ],
      )..id = id;

  // 99 was deleted from the library; Pull plans the row twice.
  final ppl = split(10, 'Push Pull Legs', {
    'Push': [1],
    'Pull': [2, 2],
    '  ': [4, 99],
  });
  final upperLower = split(11, 'Upper Lower', {
    'Upper': [1, 2],
    'Lower': [4],
  });

  ExerciseLibrary library({
    List<WorkoutSplit>? splits,
    int? currentSplitId = 10,
  }) => ExerciseLibrary.read(
    exercises: [pullUp, deadlift, bench, crunch, row],
    sessions: [
      _session(now.subtract(const Duration(days: 40)), [
        _set(4, 180, 2),
        _set(1, 90, 5),
      ]),
      _session(
        now.subtract(const Duration(days: 1)),
        [
          _set(1, 60, 10, warmup: true),
          _set(1, 100, 5),
          _set(1, 100, 6),
          _set(1, 95, 8),
        ],
        splitId: 11,
        dayId: 1,
      ),
      _session(now.subtract(const Duration(days: 3)), [
        _set(2, 80, 8),
        _set(3, 0, 10),
      ]),
    ],
    splits: splits ?? [ppl, upperLower],
    currentSplitId: currentSplitId,
    now: now,
  );

  group('ExerciseLibrary', () {
    test("keeps each exercise's latest workout and its top set", () {
      final lib = library();
      final benchDay = lib.activityOf(bench)!;
      expect(benchDay.lastTrained, now.subtract(const Duration(days: 1)));
      expect(benchDay.topSet.weight, 100);
      expect(benchDay.topSet.reps, 6);
      expect(lib.activityOf(deadlift)!.topSet.weight, 180);
      expect(lib.activityOf(crunch), isNull);
    });

    test('search finds names first, then muscles and equipment', () {
      final lib = library();
      expect(lib.search('  '), lib.exercises);
      expect(lib.search('pull'), [pullUp]);
      expect(lib.search('hinge'), [deadlift]);
      expect(lib.search('bech'), [bench]);
      expect(lib.search('lats'), [row, pullUp]);
      expect(lib.search('cable abs'), [crunch]);
      expect(lib.search('zzz'), isEmpty);
    });

    test('search puts names holding the text as typed first', () {
      Exercise named(int id, String title) => _exercise(id, title, [
        Muscle.adductors,
      ], movement: MovementPattern.hipHinge);
      final abduction = named(1, 'Hip Abduction');
      final adduction = named(2, 'Hip Adduction');
      final pulldown = named(3, 'Lat Pulldown');
      final cyrillic = named(4, 'Жим лёжа');
      final lib = ExerciseLibrary(
        exercises: [abduction, adduction, pulldown, cyrillic],
        now: now,
      );

      expect(lib.search('adduction').take(2), [adduction, abduction]);
      expect(lib.search('down'), [pulldown]);
      expect(lib.search('жим'), [cyrillic]);
      expect(lib.search('жим  лёжа'), [cyrillic]);

      // A machine's name counts as typed too, and says why it was found.
      pulldown.machines = [ExerciseMachine(id: 1, name: 'Тяга Pullover')];
      expect(lib.search('тяга'), [pulldown]);
      expect(ExerciseLibrary.machineFoundBy('тяга', pulldown), 'Тяга Pullover');
      expect(ExerciseLibrary.machineFoundBy('down', pulldown), isNull);
    });

    test('search reads gym shorthand', () {
      final lib = ExerciseLibrary(
        exercises: [
          _exercise(11, 'Bench Press', [
            Muscle.chest,
          ], movement: MovementPattern.chestPress),
          _exercise(
            12,
            'Dumbbell Bench Press',
            [Muscle.chest],
            equipment: [Equipment.dumbbell],
            movement: MovementPattern.chestPress,
          ),
          _exercise(
            13,
            'Push Up',
            [Muscle.chest],
            equipment: [Equipment.bodyweight],
            movement: MovementPattern.chestPress,
          ),
          _exercise(
            14,
            'Cable Fly',
            [Muscle.chest],
            equipment: [Equipment.cable],
            movement: MovementPattern.chestFly,
          ),
          _exercise(
            15,
            'Dumbbell Curl',
            [Muscle.biceps],
            equipment: [Equipment.dumbbell],
            movement: MovementPattern.bicepsCurl,
          ),
          _exercise(16, 'Romanian Deadlift', [
            Muscle.hamstrings,
          ], movement: MovementPattern.hipHinge),
          _exercise(17, 'Deadlift', [
            Muscle.lowerBack,
          ], movement: MovementPattern.hipHinge),
          _exercise(18, 'Overhead Press', [
            Muscle.frontDelts,
          ], movement: MovementPattern.shoulderPress),
          _exercise(
            19,
            'Smith Squat',
            [Muscle.quadriceps],
            equipment: [Equipment.machine],
            movement: MovementPattern.squat,
          ),
          _exercise(
            20,
            'Lat Pulldown',
            [Muscle.lats],
            equipment: [Equipment.cable],
            movement: MovementPattern.verticalPull,
          ),
        ],
        now: now,
      );
      List<String> titles(String query) => [
        for (final exercise in lib.search(query)) exercise.title,
      ];
      expect(titles('bb bench'), ['Bench Press']);
      expect(titles('db bench'), ['Dumbbell Bench Press']);
      expect(titles('bw push'), ['Push Up']);
      expect(titles('dumbell curl'), ['Dumbbell Curl']);
      // The barbell ones, none for the "bb" inside "dumbbell".
      expect(titles('bb'), [
        'Bench Press',
        'Deadlift',
        'Overhead Press',
        'Romanian Deadlift',
      ]);
      expect(titles('pulley'), ['Cable Fly', 'Lat Pulldown']);
      expect(titles('dl'), ['Deadlift', 'Romanian Deadlift']);
      expect(titles('rdl'), ['Romanian Deadlift']);
      expect(titles('ohp'), ['Overhead Press']);
      expect(titles('smith'), ['Smith Squat']);
    });
  });
}
