import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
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
  ];
  for (final s in sessions) {
    await repo.sessions.put(s);
  }

  return SweepFixtures(
    exercises: exercises,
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
