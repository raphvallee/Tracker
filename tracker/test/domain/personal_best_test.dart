import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/personal_best.dart';

WorkoutSet _set(double weight, double reps, {bool warmup = false}) =>
    WorkoutSet(
      exerciseId: 1,
      weight: weight,
      reps: reps,
      type: warmup ? SetType.warmup : SetType.working,
    );

Exercise _exercise({
  Equipment equipment = Equipment.barbell,
  bool timed = false,
}) => Exercise(
  title: 'Exercise',
  primaryMuscle: [Muscle.quadriceps],
  equipment: [equipment],
  timed: timed,
)..id = 1;

WorkoutSession _session(List<WorkoutSet> sets, {int? gymId}) => WorkoutSession(
  title: 'Workout',
  startTime: DateTime(2026),
  gymId: gymId,
  sets: sets,
);

ExerciseBests? _best(
  Exercise exercise,
  List<WorkoutSession> sessions, {
  List<Gym> gyms = const [],
  int? gymId,
}) => personalBestsOf(
  exercise,
  sessions,
  gyms: gyms,
  gymId: gymId,
  unit: WeightUnit.kilograms,
);

void main() {
  test('a PR is heavier than every working set before, held by one set', () {
    final best = _best(_exercise(), [
      _session([_set(120, 1, warmup: true), _set(100, 3)]),
      _session([_set(90, 10)]),
    ])!;
    expect(best.on(null)!.value, 100);

    expect(best.recordIn([_set(100, 12)]), isNull);
    expect(best.recordIn([_set(110, 5, warmup: true)]), isNull);
    // The heaviest holds it, then the one with more reps, then the first.
    expect(best.recordIn([_set(102.5, 5), _set(95, 5)]), 0);
    expect(best.recordIn([_set(102.5, 5), _set(105, 2), _set(105, 2)]), 1);
    expect(best.recordIn([_set(102.5, 5), _set(102.5, 6)]), 1);
  });

  test('a first time is no PR', () {
    expect(_best(_exercise(), const []), isNull);
  });

  test('a timed exercise counts its longest hold', () {
    final best = _best(_exercise(timed: true), [
      _session([_set(20, 60), _set(0, 90)]),
    ])!;
    expect(best.recordIn([_set(40, 90), _set(0, 95)]), 1);
  });

  test('a machine only compares with gyms it is measured at', () {
    final gyms = [
      Gym(name: 'Home', isPrimary: true)..id = 1,
      Gym(
        name: 'Hotel',
        perExerciseMultipliers: [
          GymExerciseMultiplier(
            exerciseId: 1,
            multiplier: 0.9,
            samples: 6,
            spread: 0.01,
          ),
        ],
      )..id = 2,
      Gym(name: 'Unmeasured')..id = 3,
    ];
    final leg = _exercise(equipment: Equipment.machine);
    final sessions = [
      _session([_set(180, 10)], gymId: 1),
      _session([_set(300, 10)], gymId: 3),
    ];
    final hotel = _best(leg, sessions, gyms: gyms, gymId: 2)!;
    expect(hotel.on(null)!.value, 200);
    expect(hotel.on(null)!.converted, isTrue);
    expect(_best(leg, sessions, gyms: gyms, gymId: 3)!.on(null)!.value, 300);
    // A deleted gym and no gym are as unknown as an unmeasured one.
    final elsewhere = [
      _session([_set(400, 10)], gymId: 9),
      _session([_set(500, 10)]),
    ];
    expect(_best(leg, elsewhere, gyms: gyms, gymId: 1), isNull);
    expect(_best(leg, elsewhere, gymId: null)!.on(null)!.value, 500);
    // Plates weigh the same everywhere.
    expect(
      _best(_exercise(), sessions, gyms: gyms, gymId: 2)!.on(null)!.value,
      300,
    );
  });

  test('a workout keeps its PR once a later one beats it', () {
    WorkoutSession day(int id, List<WorkoutSet> sets) => WorkoutSession(
      title: 'Workout',
      startTime: DateTime(2026, 1, id),
      sets: sets,
    )..id = id;

    final records = PersonalRecords.of(
      // In no particular order.
      [
        day(4, [_set(110, 1)]),
        day(1, [_set(100, 5)]),
        day(3, [_set(102.5, 8), _set(95, 5)]),
        day(2, [_set(60, 5), _set(105, 2), _set(102.5, 5)]),
      ],
      exercises: [_exercise()],
      gyms: const [],
      unit: WeightUnit.kilograms,
    );

    expect(records.inSession(1), isEmpty);
    expect(records.inSession(2)[1]!.set.weight, 105);
    expect(records.inSession(2)[1]!.beaten.value, 100);
    expect(records.inSession(3), isEmpty);
    expect(records.ofExercise(1).map((r) => (r.sessionId, r.gain)), [
      (4, 5),
      (2, 5),
    ]);
  });

  test('a set only beats what its own machine has to beat', () {
    final press = _exercise(equipment: Equipment.machine)
      ..machines = [
        ExerciseMachine(id: 1, name: 'Stack', gymId: 1, isBaseline: true),
        ExerciseMachine(id: 2, name: 'Plates', gymId: 1, factor: 0.8),
        ExerciseMachine(id: 3, name: 'Cable', gymId: 1),
      ];
    final gyms = [Gym(name: 'Home', isPrimary: true)..id = 1];
    WorkoutSet on(int machine, double weight) =>
        _set(weight, 10)..machineId = machine;
    final bests = _best(
      press,
      [
        _session([on(1, 80)], gymId: 1),
      ],
      gyms: gyms,
      gymId: 1,
    )!;
    expect(bests.on(1)!.value, 80);
    expect(bests.on(2)!.value, 100);
    // Not measured, so whatever goes on it proves nothing.
    expect(bests.on(3), isNull);
    expect(bests.recordIn([on(2, 97.5), on(3, 300)]), isNull);
    // Both beat theirs: the bigger step holds the PR, not the bigger number.
    expect(bests.recordIn([on(2, 102.5), on(1, 90)]), 1);
  });
}
