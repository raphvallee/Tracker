import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

class SweepFixtures {
  SweepFixtures({
    required this.exercises,
    required this.bench,
    required this.benchId,
    required this.inclineId,
    required this.allGyms,
    required this.secondaryGym,
    required this.split,
    required this.session,
    required this.allSessions,
    required this.gymNames,
  });

  final List<Exercise> exercises;
  final Exercise bench;
  final int benchId;
  final int inclineId;
  final List<Gym> allGyms;
  final Gym secondaryGym;
  final WorkoutSplit split;
  final WorkoutSession session;
  final List<WorkoutSession> allSessions;
  final Map<int, String> gymNames;
}

// Single captured 'now': all seeded session times are fixed offsets from it so
// timestamps don't drift between capture sizes (pixel-diff determinism).
final _fixtureNow = DateTime.now();

/// Three machines at [gymId] for Machine Chest Press: two that were logged
/// on and compare, and one not used yet. An incline one compares roughly.
Future<List<WorkoutSession>> _machineSessions(
  TrackerRepository repo,
  int gymId,
  DateTime now,
) async {
  final library = await repo.exercises.getAll();
  int idOf(String title) => library.firstWhere((e) => e.title == title).id;
  final press = idOf('Machine Chest Press');
  final machines = [
    for (final (name, loading) in const [
      ('Life Fitness', MachineLoading.stack),
      ('Hammer Strength', MachineLoading.plates),
      ('Technogym', MachineLoading.cable),
    ])
      (await repo.exercises.addMachine(
        press,
        name: name,
        loading: loading,
        gymId: gymId,
      ))!,
  ];
  return [
    for (final (i, (id, machineId, weight)) in [
      (press, machines[0], 60.0),
      (press, machines[1], 72.5),
      (press, machines[0], 62.5),
      (idOf('Incline Machine Chest Press'), null, 45.0),
      (press, machines[1], 77.5),
      (press, machines[0], 65.0),
    ].indexed)
      WorkoutSession(
        title: 'Chest',
        startTime: now.subtract(Duration(days: 110 - 10 * i, hours: 1)),
        endTime: now.subtract(Duration(days: 110 - 10 * i)),
        gymId: gymId,
        sets: [
          for (var k = 0; k < 3; k++)
            WorkoutSet(
              exerciseId: id,
              machineId: machineId,
              weight: weight,
              reps: 10,
              order: k,
            ),
        ],
      ),
  ];
}

Future<SweepFixtures> seedSweepFixtures(TrackerRepository repo) async {
  final exercises = await repo.exercises.getAll();
  final bench = exercises.firstWhere((e) => e.title == 'Bench Press');
  final incline = exercises.firstWhere((e) => e.title == 'Incline Bench Press');

  final primaryGym = Gym(name: 'Iron Temple', isPrimary: true, order: 0);
  final secondaryGym = Gym(
    name: 'Very Long Gym Name - Westfield Century City',
    order: 1,
  );
  await repo.gyms.put(primaryGym);
  await repo.gyms.put(secondaryGym);

  final split = WorkoutSplit(
    title: 'Push Pull Legs - Complete Program',
    description: 'A three-day split for the weekday warrior',
    order: 0,
    splitDays: [
      WorkoutSplitDay(
        title: 'Push Day',
        description: 'Chest, shoulders, triceps',
        order: 0,
        exercises: [
          ExerciseItem(
            exerciseId: bench.id,
            order: 0,
            sets: [
              for (var i = 0; i < 4; i++)
                PlannedSet(
                  order: i,
                  minReps: 8,
                  maxReps: 12,
                  instructions: i == 0
                      ? null
                      : 'Lower for 3 seconds, pause on your chest, then press.',
                ),
            ],
          ),
          ExerciseItem(
            exerciseId: incline.id,
            order: 1,
            sets: [
              for (var i = 0; i < 3; i++)
                PlannedSet(order: i, minReps: 8, maxReps: 12),
            ],
          ),
          ExerciseItem(
            pattern: MovementPattern.straightLegCalfRaise,
            order: 2,
            sets: [
              for (var i = 0; i < 3; i++)
                PlannedSet(order: i, minReps: 12, maxReps: 15),
            ],
          ),
        ],
      ),
      WorkoutSplitDay(
        title: 'Pull Day - a rather long day title for overflow checks',
        description: 'Back and biceps',
        order: 1,
        exercises: [ExerciseItem(exerciseId: incline.id, order: 0)],
      ),
    ],
  );
  await repo.splits.put(split);

  final now = _fixtureNow;
  final sessions = <WorkoutSession>[
    WorkoutSession(
      title: 'Push Day',
      startTime: now.subtract(const Duration(days: 1, hours: 2)),
      endTime: now.subtract(const Duration(days: 1)),
      gymId: primaryGym.id,
      // Started from the split's first day: Up next is its second.
      splitId: split.id,
      splitDayId: split.splitDays.first.id,
      sets: [
        WorkoutSet(
          exerciseId: bench.id,
          weight: 60,
          reps: 10,
          type: SetType.warmup,
          order: 0,
        ),
        WorkoutSet(
          exerciseId: bench.id,
          weight: 82.5,
          reps: 8,
          order: 1,
          rpe: 8,
          note: 'Shoulder hurt, stopped at 8 to keep it from getting worse',
          noteNextTime: true,
        ),
        WorkoutSet(exerciseId: incline.id, weight: 60, reps: 10, order: 2),
      ],
    ),
    WorkoutSession(
      title: 'Pull Day - Long Session Title Meant To Stress Tight Card Rows',
      startTime: now.subtract(const Duration(days: 3, hours: 1)),
      endTime: now.subtract(const Duration(days: 3)),
      gymId: secondaryGym.id,
      sets: [
        WorkoutSet(exerciseId: incline.id, weight: 40, reps: 12, order: 0),
      ],
    ),
    WorkoutSession(
      title: 'Legs',
      startTime: now.subtract(const Duration(days: 8)),
      endTime: now
          .subtract(const Duration(days: 8))
          .add(const Duration(minutes: 45)),
      gymId: primaryGym.id,
      sets: [],
    ),
    // Last month: History lists it under a second month heading.
    WorkoutSession(
      title: 'Upper Body',
      startTime: now.subtract(const Duration(days: 40)),
      endTime: now
          .subtract(const Duration(days: 40))
          .add(const Duration(hours: 1, minutes: 12)),
      gymId: primaryGym.id,
      sets: [
        WorkoutSet(
          exerciseId: bench.id,
          weight: 50,
          reps: 10,
          type: SetType.warmup,
          order: 0,
        ),
        WorkoutSet(exerciseId: bench.id, weight: 80, reps: 8, order: 1, rpe: 8),
        WorkoutSet(exerciseId: bench.id, weight: 80, reps: 7, order: 2, rpe: 9),
        WorkoutSet(exerciseId: incline.id, weight: 50, reps: 10, order: 3),
        WorkoutSet(
          exerciseId: incline.id,
          weight: 50,
          reps: 9,
          order: 4,
          rpe: 9.5,
        ),
      ],
    ),
    ...(await _machineSessions(repo, primaryGym.id, now)).reversed,
  ];
  for (final s in sessions) {
    await repo.sessions.put(s);
  }
  await refreshGymFactors(repo, now: now);

  return SweepFixtures(
    exercises: await repo.exercises.getAll(),
    bench: bench,
    benchId: bench.id,
    inclineId: incline.id,
    allGyms: [primaryGym, secondaryGym],
    secondaryGym: secondaryGym,
    split: split,
    session: sessions.first,
    allSessions: sessions,
    gymNames: {
      primaryGym.id: primaryGym.name,
      secondaryGym.id: secondaryGym.name,
    },
  );
}

/// Starts the fixture split's first day with a warm-up and a working set
/// logged on Bench Press, as the sweeps capture it.
void startSweepWorkout(WorkoutCubit cubit, SweepFixtures fixtures) {
  final split = fixtures.split;
  cubit.startPlanWorkout(
    title: split.splitDays.first.title,
    splitTitle: split.title,
    splitId: split.id,
    splitDayId: split.splitDays.first.id,
    exercises: planOf(split, 0, {
      fixtures.benchId: 'Bench Press',
      fixtures.inclineId: 'Incline Bench Press',
    }),
    gym: fixtures.secondaryGym,
  );
  cubit.logSet(
    exerciseId: fixtures.benchId,
    exerciseName: 'Bench Press',
    weight: 60,
    reps: 10,
    type: SetType.warmup,
  );
  cubit.logSet(
    exerciseId: fixtures.benchId,
    exerciseName: 'Bench Press',
    weight: 80,
    reps: 8,
  );
}

/// A friend's split as it arrives: two days, one exercise the sweep's
/// library has (Bench Press) and one it does not, for the Import page.
const sharedSplitFixture = SplitBundle(
  splits: [
    SharedSplit(
      title: 'Push Pull Legs',
      description: 'Six days a week, each day twice.',
      days: [
        SharedDay(
          title: 'Push',
          items: [
            SharedItem(
              exercise: 0,
              sets: [
                SharedSet(reps: 10, warmup: true),
                SharedSet(reps: 6, maxReps: 8),
                SharedSet(reps: 6, maxReps: 8),
                SharedSet(reps: 6, maxReps: 8),
              ],
            ),
            SharedItem(
              exercise: 1,
              sets: [
                SharedSet(reps: 12, maxReps: 15),
                SharedSet(reps: 12, maxReps: 15),
                SharedSet(reps: 12, maxReps: 15),
              ],
            ),
          ],
        ),
        SharedDay(
          title: 'Pull',
          items: [
            SharedItem(
              exercise: 2,
              sets: [
                SharedSet(reps: 8),
                SharedSet(reps: 8),
                SharedSet(reps: 8),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
  exercises: [
    SharedExercise(
      title: 'Bench Press',
      primaryMuscles: [Muscle.chest],
      equipment: [Equipment.barbell],
    ),
    SharedExercise(
      title: 'Cable Y raise',
      primaryMuscles: [Muscle.sideDelts],
      equipment: [Equipment.cable],
    ),
    SharedExercise(
      title: 'Chest-supported row with a very long name',
      primaryMuscles: [Muscle.lats],
      equipment: [Equipment.machine],
    ),
  ],
);

/// A backup of the sweep's data from another phone, where it went on: a gym,
/// an exercise, a split and two workouts are not quite the ones here, and
/// there are more of each. With [many], a dozen exercises are named otherwise.
Future<Backup> importBackupFixture(
  TrackerRepository repo, {
  bool many = false,
}) async {
  final now = _fixtureNow;
  // Read from JSON, so that changing it changes nothing stored.
  final Backup(:exercises, :gyms, :splits, :sessions) = Backup.fromJson(
    (await readBackup(repo)).toJson(),
  );
  int idOf(String title) => exercises.firstWhere((e) => e.title == title).id;
  final bench = idOf('Bench Press');
  final overhead = idOf('Overhead Press');
  final incline = idOf('Incline Bench Press');
  final names = {
    'Overhead Press': 'OHP',
    if (many) ...{
      'Romanian Deadlift': 'RDL',
      'Barbell Row': 'BB Row',
      'Dumbbell Curl': 'DB Curl',
      'Face Pull': 'Face Pulls',
      'Triceps Pushdown': 'Tricep Push-down',
      'Hammer Curl': 'Dumbbell Hammer Curls',
      'Dumbbell Row': 'DB Row',
      'Lat Pulldown': 'Lat Pull Down',
      'Hack Squat': 'Hack Squats',
      'Leg Extension': 'Leg Extensions',
      'Skull Crusher': 'Skullcrushers',
    },
  };
  for (final exercise in exercises) {
    exercise.title = names[exercise.title] ?? exercise.title;
  }
  const newExercises = ['Cable Y Raise', 'Meadows Row', 'Zercher Squat'];
  for (final (i, title) in newExercises.indexed) {
    exercises.add(
      Exercise(
        title: title,
        primaryMuscle: [Muscle.sideDelts],
        equipment: [Equipment.cable],
      )..id = 9001 + i,
    );
  }

  final otherGym = gyms.last
    ..id = 901
    ..description = 'Second floor, by the cinema';
  gyms.add(Gym(name: 'Garage', order: 2)..id = 902);

  List<PlannedSet> plan(int sets, int min, [int? max]) => [
    for (var i = 0; i < sets; i++)
      PlannedSet(order: i, minReps: min, maxReps: max),
  ];
  final split = splits.first;
  split.splitDays.first.exercises = [
    ExerciseItem(exerciseId: bench, sets: plan(3, 5)),
    ...split.splitDays.first.exercises.skip(1),
    ExerciseItem(exerciseId: overhead, order: 3, sets: plan(3, 8, 10)),
  ];
  splits.add(
    WorkoutSplit(
      title: 'Arms Focus',
      order: 1,
      splitDays: [
        WorkoutSplitDay(
          id: 1,
          title: 'Arms',
          order: 0,
          exercises: [
            ExerciseItem(exerciseId: idOf('EZ Bar Curl'), sets: plan(3, 10)),
          ],
        ),
      ],
      lastDayId: 1,
    )..id = 901,
  );

  // The ones at the other gym are gone, so that only its name says which
  // gym it is.
  sessions.removeWhere((s) => s.gymId != null && s.gymId != gyms.first.id);
  sessions.firstWhere((s) => s.title == 'Push Day').sets[1].weight = 85;
  final upper = sessions.firstWhere((s) => s.title == 'Upper Body');
  upper.sets = [
    ...upper.sets,
    for (final reps in const [8.0, 7.0])
      WorkoutSet(exerciseId: bench, weight: 82.5, reps: reps, order: 9),
  ];
  for (var i = 0; i < 32; i++) {
    final start = now.subtract(Duration(days: 12 + i * 12, hours: 5));
    sessions.add(
      WorkoutSession(
        title: const ['Push', 'Pull', 'Legs'][i % 3],
        startTime: start,
        endTime: start.add(const Duration(minutes: 55)),
        gymId: i.isEven ? otherGym.id : gyms.first.id,
        sets: [
          for (var k = 0; k < 6; k++)
            WorkoutSet(
              exerciseId: [overhead, 9001 + i % 2, incline][k ~/ 2],
              weight: 40 + 2.5 * (i % 4),
              reps: 10,
              order: k,
            ),
        ],
      )..id = 9001 + i,
    );
  }
  return Backup(
    exportedAt: now.subtract(const Duration(days: 2)),
    exercises: exercises,
    gyms: gyms,
    splits: splits,
    sessions: sessions,
    settings: const {'v': 13},
  );
}

/// A friend's version of the split here: other sets, an exercise more, and
/// another whose name is close to one here.
const sharedChangesFixture = SplitBundle(
  splits: [
    SharedSplit(
      title: 'Push Pull Legs - Complete Program',
      description: 'A three-day split for the weekday warrior',
      days: [
        SharedDay(
          title: 'Push Day',
          description: 'Chest, shoulders, triceps',
          items: [
            SharedItem(
              exercise: 0,
              sets: [
                SharedSet(reps: 5),
                SharedSet(reps: 5),
                SharedSet(reps: 5),
              ],
            ),
            SharedItem(
              exercise: 1,
              sets: [
                SharedSet(reps: 8, maxReps: 12),
                SharedSet(reps: 8, maxReps: 12),
                SharedSet(reps: 8, maxReps: 12),
              ],
            ),
            SharedItem(
              exercise: 2,
              sets: [
                SharedSet(reps: 12, maxReps: 15),
                SharedSet(reps: 12, maxReps: 15),
              ],
            ),
            SharedItem(
              exercise: 3,
              sets: [SharedSet(reps: 15), SharedSet(reps: 15)],
            ),
          ],
        ),
        SharedDay(
          title: 'Pull Day - a rather long day title for overflow checks',
          description: 'Back and biceps',
          items: [SharedItem(exercise: 1, sets: [])],
        ),
      ],
    ),
  ],
  exercises: [
    SharedExercise(
      title: 'Bench Press',
      primaryMuscles: [Muscle.chest],
      equipment: [Equipment.barbell],
    ),
    SharedExercise(
      title: 'Incline Bench Press',
      primaryMuscles: [Muscle.upperChest],
      equipment: [Equipment.barbell],
    ),
    SharedExercise(
      title: 'Tricep Push-down',
      primaryMuscles: [Muscle.triceps],
      equipment: [Equipment.cable],
    ),
    SharedExercise(
      title: 'Cable Y Raise',
      primaryMuscles: [Muscle.sideDelts],
      equipment: [Equipment.cable],
    ),
  ],
);
