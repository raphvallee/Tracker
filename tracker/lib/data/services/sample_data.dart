import 'dart:math' as math;

import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/models/workout_split_templates.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// What [seedSampleData] made, for what is set up around it (test mode's
/// graphs, its current split).
class SampleData {
  const SampleData({
    required this.exerciseIds,
    required this.currentSplitId,
    required this.previousSplitId,
    required this.previousSplitUsedAt,
  });

  /// The library's exercises by title.
  final Map<String, int> exerciseIds;

  /// Push Pull Legs, trained these last months.
  final int currentSplitId;

  /// Upper Lower, trained before it.
  final int previousSplitId;
  final DateTime previousSplitUsedAt;
}

/// One lift of the sample lifter: its 1RM at the start of the history and
/// now, and the step its weights are rounded to.
class _Lift {
  const _Lift(this.from, this.to, {this.step = 2.5});

  final double from;
  final double to;
  final double step;
}

const _lifts = <String, _Lift>{
  'Bench Press': _Lift(80, 104),
  'Incline Bench Press': _Lift(62, 80),
  'Overhead Press': _Lift(47, 60),
  'Triceps Pushdown': _Lift(32, 44),
  'Squat': _Lift(105, 142.5),
  'Romanian Deadlift': _Lift(85, 112.5),
  'Leg Press': _Lift(160, 225, step: 5),
  'Deadlift': _Lift(130, 167.5),
  'Barbell Row': _Lift(70, 90),
  'Lat Pulldown': _Lift(55, 72.5),
  'Pull Up': _Lift(0, 0),
  'Dumbbell Curl': _Lift(14, 20, step: 1),
};

/// A planned exercise: its title, warm-ups, working sets and rep range.
typedef _Planned = (String, int warmups, int sets, int min, int? max);

/// The planned exercises done as a superset with the one after them.
const _supersetWithNext = {'Lat Pulldown'};

/// The exercise the home gym has two machines for.
const _twoMachines = 'Lat Pulldown';

/// The press that ends the push day, done on two variants that share no
/// weights: the 1RM of each, and the one the split asks for.
const _press = 'Machine Chest Press';
const _pressSets = 3;
const _pressLifts = [_Lift(62, 84), _Lift(78, 106)];

const _ppl = <(String, List<_Planned>)>[
  (
    'Push',
    [
      ('Bench Press', 2, 4, 6, 8),
      ('Overhead Press', 1, 3, 8, 10),
      ('Incline Bench Press', 0, 3, 10, null),
      ('Triceps Pushdown', 0, 3, 12, 15),
    ],
  ),
  (
    'Pull',
    [
      ('Deadlift', 2, 3, 5, null),
      ('Barbell Row', 1, 4, 8, null),
      ('Lat Pulldown', 0, 3, 10, 12),
      ('Dumbbell Curl', 0, 3, 12, null),
    ],
  ),
  (
    'Legs',
    [
      ('Squat', 2, 4, 5, null),
      ('Romanian Deadlift', 1, 3, 8, null),
      ('Leg Press', 0, 3, 10, 12),
    ],
  ),
];

const _upperLower = <(String, List<_Planned>)>[
  (
    'Upper',
    [
      ('Bench Press', 2, 3, 5, 8),
      ('Barbell Row', 1, 3, 8, null),
      ('Overhead Press', 0, 3, 8, 10),
      ('Pull Up', 0, 3, 6, 10),
    ],
  ),
  (
    'Lower',
    [
      ('Squat', 2, 3, 5, null),
      ('Romanian Deadlift', 1, 3, 8, null),
      ('Leg Press', 0, 3, 10, 12),
    ],
  ),
];

/// Fills an empty database with fourteen months of training up to [now]:
/// the exercise library, two gyms, two splits and the sessions trained from
/// them, with warm-ups, a superset, ratings, a break, a few free workouts and steady
/// progress, and a third split that plans movements. The same [now] always gives the same data.
Future<SampleData> seedSampleData(
  TrackerRepository repo, {
  DateTime? now,
}) async {
  final today = now ?? DateTime.now();
  await seedExercisesIfNeeded(repo);
  final library = await repo.exercises.getAll();
  final ids = {for (final exercise in library) exercise.title: exercise.id};
  final machines = {
    for (final exercise in library)
      if (convertsAcrossGyms(exercise)) exercise.title,
  };

  final home = Gym(
    name: 'Iron Temple',
    isPrimary: true,
    order: 0,
    machineSetups: [
      GymMachineSetup(exerciseId: ids['Lat Pulldown']!, note: 'Thigh pad 3'),
    ],
  );
  final away = Gym(
    name: 'Hotel gym',
    description:
        'Its machines and cables differ from Iron Temple\'s, '
        'each in its own way',
    order: 1,
    unavailableExercises: [ids['Leg Press']!],
  );
  await repo.gyms.putAll([home, away]);

  // Two pulldowns side by side: which one it is changes with the day.
  final stackId = await repo.exercises.addMachine(
    ids[_twoMachines]!,
    name: 'Life Fitness',
    loading: MachineLoading.stack,
    gymId: home.id,
  );
  final platesId = await repo.exercises.addMachine(
    ids[_twoMachines]!,
    name: 'Hammer Strength',
    loading: MachineLoading.plates,
    gymId: home.id,
  );

  final pressId = ids[_press]!;
  final pressStackId = await repo.exercises.addMachine(
    pressId,
    name: 'Life Fitness',
    loading: MachineLoading.stack,
    gymId: home.id,
  );
  final convergingId = await repo.exercises.addVariant(
    pressId,
    name: 'Variant 2',
  );
  final pressPlatesId = await repo.exercises.addMachine(
    pressId,
    name: 'Hammer Strength',
    loading: MachineLoading.plates,
    gymId: home.id,
    variantId: convergingId,
  );
  final pressAwayId = await repo.exercises.placeVariant(pressId, 1, away.id);

  WorkoutSplit split(
    String title,
    String about,
    int order,
    List<(String, List<_Planned>)> days,
  ) => WorkoutSplit(
    title: title,
    description: about,
    order: order,
    splitDays: [
      for (final (i, (day, plan)) in days.indexed)
        WorkoutSplitDay(
          title: day,
          order: i,
          exercises: [
            for (final (j, (name, warmups, sets, min, max)) in plan.indexed)
              ExerciseItem(
                exerciseId: ids[name]!,
                order: j,
                supersetWithNext: _supersetWithNext.contains(name),
                // The superset rests its own time.
                restSeconds: _supersetWithNext.contains(name) ? 150 : null,
                sets: [
                  for (var k = 0; k < warmups + sets; k++)
                    PlannedSet(
                      order: k,
                      minReps: k < warmups ? (k == 0 ? 10 : 5) : min,
                      maxReps: k < warmups ? null : max,
                      isWarmup: k < warmups,
                      instructions: name == 'Bench Press' && k == warmups
                          ? 'Pause on the chest'
                          : null,
                    ),
                ],
              ),
          ],
        ),
    ],
  );
  final ppl = split('Push Pull Legs', 'Five days a week', 0, _ppl);
  final push = ppl.splitDays.first;
  push.exercises = [
    ...push.exercises,
    ExerciseItem(
      exerciseId: pressId,
      order: push.exercises.length,
      variantId: convergingId,
      sets: [
        for (var k = 0; k < _pressSets; k++)
          PlannedSet(order: k, minReps: 8, maxReps: 10),
      ],
    ),
  ];
  final upperLower = split('Upper Lower', 'Four days a week', 1, _upperLower);
  await repo.splits.put(ppl);
  await repo.splits.put(upperLower);
  final movements = movementSplitTemplates.first;
  await repo.splits.put(
    WorkoutSplit(
      title: '${movements.title} by movement',
      description: 'Exercises chosen at each workout',
      order: 2,
      splitDays: movements.createDays(const SetTarget(8, 12)),
    ),
  );

  final random = math.Random(42);
  const span = 425;
  const switchedAt = 140;
  const breakFrom = 232, breakTo = 218;
  final sessions = <WorkoutSession>[];

  double lift(String name, int daysAgo) {
    final l = _lifts[name]!;
    final t = 1 - daysAgo / span;
    var value = l.from + (l.to - l.from) * math.pow(t, 0.75);
    // A little lighter just back from the break.
    if (daysAgo < breakTo && daysAgo > breakTo - 14) value *= 0.95;
    return value * (0.98 + random.nextDouble() * 0.04);
  }

  double round(double weight, double step) =>
      math.max(0, (weight / step).round() * step).toDouble();

  WorkoutSession train(
    DateTime day,
    int daysAgo,
    String title,
    List<_Planned> plan, {
    int? splitId,
    int? dayId,
  }) {
    final atAway = random.nextDouble() < 0.08;
    final start = DateTime(
      day.year,
      day.month,
      day.day,
      17 + random.nextInt(3),
      random.nextInt(4) * 15,
    );
    final sets = <WorkoutSet>[];
    for (final (name, warmups, count, min, max) in plan) {
      final l = _lifts[name]!;
      final noted = name == plan.first.$1 && daysAgo % 3 != 0;
      final oneRm = lift(name, daysAgo);
      final reps = (min + random.nextInt((max ?? min) - min + 1)).toDouble();
      // At the away gym each machine and cable reads its own way for the
      // same effort (pulleys, cams, stacks differ machine by machine);
      // plates weigh the same anywhere.
      final onPlates = !atAway && name == _twoMachines && daysAgo % 4 == 0;
      final scale = atAway && machines.contains(name)
          ? 1 / _awayFactorOf(name)
          : onPlates
          ? 1.25
          : 1.0;
      final machineId = atAway || name != _twoMachines
          ? null
          : onPlates
          ? platesId
          : stackId;
      final working = round(
        oneRm / (1 + reps / 30) * (0.95 + random.nextDouble() * 0.04) * scale,
        l.step,
      );
      for (var w = 0; w < warmups; w++) {
        sets.add(
          WorkoutSet(
            exerciseId: ids[name]!,
            machineId: machineId,
            weight: round(working * (w == 0 ? 0.5 : 0.7), l.step),
            reps: w == 0 ? 10 : 5,
            type: SetType.warmup,
            order: sets.length,
          ),
        );
      }
      for (var s = 0; s < count; s++) {
        final tired = s > 0 && random.nextDouble() < 0.35 ? 1 : 0;
        sets.add(
          WorkoutSet(
            exerciseId: ids[name]!,
            machineId: machineId,
            weight: working,
            reps: math.max(1, reps - tired - (s == count - 1 ? tired : 0)),
            order: sets.length,
            rpe: math.min(10, 7 + s * 0.5 + (random.nextBool() ? 0.5 : 0)),
            // A note now and then, on the day's first exercise.
            note: noted && s == 1 ? _notes[daysAgo % _notes.length] : null,
            noteNextTime: noted && s == 1 && daysAgo.isEven,
          ),
        );
      }
    }
    // The away gym has no leg press. Dropped after the fact, so the random
    // numbers of everything else stay as they are; it ends its day.
    if (atAway) sets.removeWhere((set) => set.exerciseId == ids['Leg Press']);
    if (title == _ppl.first.$1) {
      // Its own random numbers too. The hotel has the first variant.
      final own = math.Random(daysAgo);
      final second = !atAway && daysAgo < 100 && daysAgo % 3 != 0;
      final l = _pressLifts[second ? 1 : 0];
      final oneRm = l.from + (l.to - l.from) * (1 - daysAgo / switchedAt);
      final reps = 8 + own.nextInt(3);
      final weight = round(
        oneRm /
            (1 + reps / 30) *
            (0.95 + own.nextDouble() * 0.04) *
            (atAway ? 1 / _awayFactorOf(_press) : 1),
        l.step,
      );
      for (var s = 0; s < _pressSets; s++) {
        sets.add(
          WorkoutSet(
            exerciseId: pressId,
            machineId: atAway
                ? pressAwayId
                : second
                ? pressPlatesId
                : pressStackId,
            weight: weight,
            reps: (reps - s ~/ 2).toDouble(),
            order: sets.length,
            rpe: 7 + s * 0.5,
          ),
        );
      }
    }
    final length = Duration(minutes: 50 + random.nextInt(35));
    _spreadOver(sets, start, length);
    return WorkoutSession(
      title: title,
      startTime: start,
      endTime: start.add(length),
      gymId: atAway ? away.id : home.id,
      splitId: splitId,
      splitDayId: dayId,
      sets: sets,
    );
  }

  var rotation = 0;
  var thursdays = 0;
  DateTime? lastUpperLower;
  for (var k = span; k >= 1; k--) {
    final day = DateTime(today.year, today.month, today.day - k);
    if (k <= breakFrom && k >= breakTo) continue;
    // The last days are always trained, so Up next has something recent.
    final skip = k > 3 && random.nextDouble() < 0.12;
    if (k > switchedAt) {
      final index = switch (day.weekday) {
        DateTime.monday || DateTime.thursday => 0,
        DateTime.tuesday || DateTime.friday => 1,
        _ => null,
      };
      if (index == null || skip) continue;
      final (title, plan) = _upperLower[index];
      sessions.add(
        train(
          day,
          k,
          title,
          plan,
          splitId: upperLower.id,
          dayId: upperLower.splitDays[index].id,
        ),
      );
      lastUpperLower = day;
    } else {
      if (day.weekday == DateTime.thursday || day.weekday == DateTime.sunday) {
        // A free workout now and then, planned as it went.
        if (day.weekday == DateTime.thursday && thursdays++ % 3 == 1) {
          sessions.add(
            train(day, k, 'Arms', const [
              ('Dumbbell Curl', 0, 4, 10, 12),
              ('Triceps Pushdown', 0, 4, 12, null),
            ]),
          );
        }
        continue;
      }
      if (skip) continue;
      final index = rotation % _ppl.length;
      final (title, plan) = _ppl[index];
      sessions.add(
        train(
          day,
          k,
          title,
          plan,
          splitId: ppl.id,
          dayId: ppl.splitDays[index].id,
        ),
      );
      rotation++;
    }
  }
  await repo.sessions.putAll(sessions);
  await refreshGymFactors(repo, now: today);

  return SampleData(
    exerciseIds: ids,
    currentSplitId: ppl.id,
    previousSplitId: upperLower.id,
    previousSplitUsedAt: lastUpperLower ?? today,
  );
}

const _notes = [
  'Shoulder hurt, stopped early',
  'Grip gave out',
  'Felt easy, go heavier',
  'Lower back tight',
];

/// Logs [sets] through a workout of [length], each after a somewhat
/// different rest.
void _spreadOver(List<WorkoutSet> sets, DateTime start, Duration length) {
  // Its own random numbers, so the rest of the sample does not depend on it.
  final random = math.Random(sets.length + start.day);
  final slot = length.inSeconds / (sets.length + 1);
  var at = start.add(Duration(seconds: slot.round()));
  for (final (i, set) in sets.indexed) {
    if (i > 0) {
      final rest = (slot * (0.7 + random.nextDouble() * 0.5)).round();
      set.restBeforeSeconds = rest;
      at = at.add(Duration(seconds: rest));
    }
    set.loggedAt = at;
  }
}

/// Home kilograms per kilogram on [machine] at the sample away gym: each
/// machine its own, the same every time for a name.
double _awayFactorOf(String machine) {
  const factors = [0.8, 0.9, 1.15, 0.95, 1.3, 0.85, 1.1];
  final code = machine.codeUnits.fold(0, (sum, unit) => sum + unit);
  return factors[code % factors.length];
}
