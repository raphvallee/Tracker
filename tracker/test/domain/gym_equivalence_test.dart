import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/movement_weights.dart';

const _home = 1;
const _hotel = 2;
const _legPress = 10;

final _start = DateTime(2026, 1, 1);

WorkoutSession _session(
  int day,
  int gymId,
  double weight, {
  double reps = 10,
  double? rpe,
  int exerciseId = _legPress,
  int? machineId,
  SetType type = SetType.working,
}) => WorkoutSession(
  startTime: _start.add(Duration(days: day)),
  gymId: gymId,
  sets: [
    WorkoutSet(
      exerciseId: exerciseId,
      machineId: machineId,
      weight: weight,
      reps: reps,
      type: type,
      rpe: rpe,
    ),
  ],
);

/// A lifter getting stronger by [perDay] kg a day at home, training at the
/// hotel gym (where machines read 10% heavy) on [hotelDays].
List<WorkoutSession> _progressing({
  required List<int> homeDays,
  required List<int> hotelDays,
  double from = 150,
  double perDay = 0.5,
  double hotelFactor = 0.9,
}) => [
  for (final day in homeDays) _session(day, _home, from + perDay * day),
  for (final day in hotelDays)
    _session(day, _hotel, (from + perDay * day) / hotelFactor),
];

Gym _gym(
  int id, {
  bool primary = false,
  List<GymExerciseMultiplier> rows = const [],
}) =>
    Gym(name: 'Gym $id', isPrimary: primary, perExerciseMultipliers: rows)
      ..id = id;

Exercise _press({
  int id = _legPress,
  Equipment equipment = Equipment.machine,
  List<ExerciseMachine> machines = const [],
}) => Exercise(
  title: 'Press $id',
  primaryMuscle: const [],
  equipment: [equipment],
  movementPatterns: const [MovementPattern.chestPress],
  machines: machines,
)..id = id;

MachineSlot _at(int? gymId) => (machineId: null, gymId: gymId);
MachineSlot _on(int machineId) => (machineId: machineId, gymId: null);

void main() {
  group('convertsAcrossGyms', () {
    test('machines and cables convert, plates and dumbbells do not', () {
      bool converts(List<Equipment> equipment, {bool timed = false}) =>
          convertsAcrossGyms(
            Exercise(
              title: 'x',
              primaryMuscle: const [],
              equipment: equipment,
              timed: timed,
            ),
          );
      expect(converts([Equipment.machine]), isTrue);
      expect(converts([Equipment.cable]), isTrue);
      expect(converts([Equipment.barbell]), isFalse);
      expect(converts([Equipment.dumbbell]), isFalse);
      expect(converts([Equipment.bodyweight]), isFalse);
      expect(converts([Equipment.barbell, Equipment.machine]), isTrue);
    });
  });

  group('measureMachines', () {
    FactorEstimate? estimate(List<WorkoutSession> sessions, {DateTime? now}) =>
        measureMachines(
          _press(),
          sessions,
          homeGymId: _home,
          now: now,
        ).estimates[_at(_hotel)];

    test('measures the gym against the trend, so progress is no bias', () {
      // Hotel visits early on, when weaker, and late, when stronger: a mean
      // of weights would mix both; the trend sets each against its day.
      final result = estimate(
        _progressing(
          homeDays: [for (var d = 0; d <= 120; d += 3) d],
          hotelDays: [10, 20, 100, 115],
        ),
      );
      expect(result, isNotNull);
      expect(result!.factor, closeTo(0.9, 0.01));
      expect(result.samples, 4);
      expect(result.spread, lessThan(0.01));
    });

    test('takes a 2:1 pulley against a 1:1 one, noise either side', () {
      final result = estimate([
        for (var d = 0; d <= 60; d += 3) _session(d, _home, 100),
        _session(20, _hotel, 196),
        _session(40, _hotel, 204),
      ]);
      expect(result!.samples, 2);
      expect(result.factor, closeTo(0.5, 0.02));
    });

    test('leaves out warm-ups, and a weight off by ten', () {
      final result = estimate([
        _session(0, _home, 100),
        _session(1, _hotel, 500, type: SetType.warmup),
        _session(2, _hotel, 1100),
        _session(3, _hotel, 110),
        _session(6, _home, 100),
      ]);
      expect(result!.factor, closeTo(100 / 110, 0.001));
      expect(result.samples, 1);
    });

    test('is null without a workout at both gyms near each other', () {
      expect(estimate([_session(0, _home, 100)]), isNull);
      // After the last home workout: it waits for the next one rather than
      // carry the home trend forward.
      expect(
        estimate([_session(0, _home, 100), _session(3, _hotel, 110)]),
        isNull,
      );
      expect(estimate([_session(0, _hotel, 100)]), isNull);
      expect(
        estimate([_session(0, _home, 100), _session(400, _hotel, 110)]),
        isNull,
      );
    });
  });

  group('machineFactorOf', () {
    test('home is 1; else the estimate, or unknown', () {
      expect(
        machineFactorOf(_press(), [
          _gym(_home, primary: true),
        ], _at(_home)).source,
        FactorSource.home,
      );
      final hotel = _gym(
        _hotel,
        rows: [
          GymExerciseMultiplier(
            exerciseId: _legPress,
            multiplier: 0.9,
            samples: 6,
            spread: 0.02,
          ),
        ],
      );
      final estimated = machineFactorOf(_press(), [hotel], _at(_hotel));
      expect(estimated.value, 0.9);
      expect(estimated.source, FactorSource.estimated);
      expect(estimated.samples, 6);
      // Another machine's factor says nothing about this one: no gym-wide
      // fallback.
      expect(
        machineFactorOf(_press(id: 12), [hotel], _at(_hotel)).isKnown,
        isFalse,
      );
    });
  });

  group('GymConversion', () {
    final home = _gym(_home, primary: true);
    final hotel = _gym(
      _hotel,
      rows: [
        GymExerciseMultiplier(
          exerciseId: _legPress,
          multiplier: 0.9,
          samples: 6,
          spread: 0.02,
        ),
      ],
    );
    final coast = _gym(
      3,
      rows: [GymExerciseMultiplier(exerciseId: _legPress, multiplier: 1.1)],
    );
    final unmeasured = _gym(4);
    final gyms = [home, hotel, coast, unmeasured];

    GymConversion? conversion(int from, int to, {bool converts = true}) =>
        gymConversionOf(
          exercise: _press(
            equipment: converts ? Equipment.machine : Equipment.barbell,
          ),
          gyms: gyms,
          from: _at(from),
          to: _at(to),
        );

    test('carries weights between gyms by their factors', () {
      expect(conversion(_home, _hotel)!.convert(180), closeTo(200, 0.001));
      expect(conversion(_hotel, _home)!.convert(200), closeTo(180, 0.001));
      expect(conversion(_hotel, 3)!.convert(110), closeTo(90, 0.001));
    });

    test('does not convert to or from a machine not measured', () {
      for (final (from, to) in [(_home, 4), (4, _home), (_hotel, 4)]) {
        final unknown = conversion(from, to)!;
        expect(unknown.isKnown, isFalse);
        expect(unknown.convert(100), 100);
      }
    });

    test('is null for plates, the same gym, or an unknown one', () {
      expect(conversion(_home, _hotel, converts: false), isNull);
      expect(conversion(_hotel, _hotel), isNull);
      expect(conversion(_home, 99), isNull);
      expect(
        gymConversionOf(
          exercise: _press(),
          gyms: gyms,
          from: _at(null),
          to: _at(_hotel),
        ),
        isNull,
      );
    });
  });

  group('two machines at one gym', () {
    // The stack was used without a name before the plates came.
    final press = _press(
      machines: [
        ExerciseMachine(id: 1, name: 'Stack', gymId: _home, earlier: true),
        ExerciseMachine(id: 2, name: 'Plates', gymId: _home),
      ],
    );
    final sessions = [
      for (var day = 0; day <= 60; day += 3) _session(day, _home, 100),
      _session(20, _home, 80, machineId: 2),
      _session(41, _home, 80, machineId: 2),
    ];

    test('are measured against each other', () {
      final measured = measureMachines(press, sessions, homeGymId: _home);
      expect(measured.baselines, {_on(1)});
      expect(measured.estimates.keys, [_on(2)]);
      expect(measured.estimates[_on(2)]!.factor, closeTo(1.25, 0.001));
    });

    test('count only the first when one workout used both', () {
      final both = _session(20, _home, 80, machineId: 2);
      both.sets = [
        ...both.sets,
        WorkoutSet(
          exerciseId: _legPress,
          machineId: 1,
          weight: 40,
          reps: 10,
          order: 1,
        ),
      ];
      final measured = measureMachines(press, [
        ...sessions.take(21),
        both,
      ], homeGymId: _home);
      expect(measured.estimates[_on(2)]!.samples, 1);
      expect(measured.estimates[_on(2)]!.factor, closeTo(1.25, 0.001));
    });

    test('convert to another exercise only when both are measured', () {
      final weights = MovementWeights.of(
        MovementPattern.chestPress,
        exercises: [press, _press(id: 11), _press(id: 12)],
        gyms: [_gym(_home, primary: true)],
        sessions: [
          ...sessions,
          _session(30, _home, 50, exerciseId: 11),
          // Nothing on the stack after it, so it says nothing yet.
          _session(200, _home, 70, exerciseId: 12),
        ],
      );
      final stack = (exerciseId: _legPress, slot: _on(1));
      expect(weights.machines.first, stack);
      expect(
        weights.convert(
          100,
          from: stack,
          to: (exerciseId: 11, slot: _at(_home)),
        ),
        closeTo(50, 0.001),
      );
      expect(
        weights.convert(
          100,
          from: stack,
          to: (exerciseId: 12, slot: _at(_home)),
        ),
        isNull,
      );
    });
  });

  test('a first machine gives the sets from before one of their own', () {
    final added = withMachine(
      const [],
      name: 'Plates',
      loading: MachineLoading.plates,
      gymId: _home,
      earlierSets: true,
    );
    final press = _press(machines: added.machines);
    expect(added.machines.map((machine) => machine.name), [
      firstMachineName,
      'Plates',
    ]);
    expect(
      machineSlotOf(press, machineId: null, gymId: _home),
      isNot(_on(added.id)),
    );
    // Another gym's sets are still its own.
    expect(machineSlotOf(press, machineId: null, gymId: _hotel), _at(_hotel));
  });

  test('withHomeGym drops factors measured against the old home', () {
    final home = _gym(_home, primary: true);
    final hotel = _gym(
      _hotel,
      rows: [GymExerciseMultiplier(exerciseId: _legPress, multiplier: 0.8)],
    );
    final coast = _gym(
      3,
      rows: [GymExerciseMultiplier(exerciseId: _legPress, multiplier: 1.1)],
    );
    withHomeGym([home, hotel, coast], 3);
    expect(coast.isPrimary, isTrue);
    expect(home.isPrimary, isFalse);
    expect(hotel.perExerciseMultipliers, isEmpty);
    expect(coast.perExerciseMultipliers, isEmpty);
  });

  test('the likely range takes both estimates into account', () {
    GymFactor estimated(double value, double spread) =>
        GymFactor(value, FactorSource.estimated, samples: 9, spread: spread);
    final range = GymConversion(
      from: const MachinePlace('Hotel', named: false),
      to: const MachinePlace('Coast', named: false),
      fromFactor: estimated(0.5, 0.2),
      toFactor: estimated(1, 0.1),
    ).rangeOf(100);
    expect(range.low, closeTo(100 * 0.3 / 1.1, 0.0001));
    expect(range.high, closeTo(100 * 0.7 / 0.9, 0.0001));
  });

  test('the likely range of an assisted weight runs low to high', () {
    final range = GymConversion(
      from: const MachinePlace('Hotel', named: false),
      to: const MachinePlace('Home', named: false),
      fromFactor: const GymFactor(
        0.9,
        FactorSource.estimated,
        samples: 9,
        spread: 0.1,
      ),
      toFactor: GymFactor.home,
    ).rangeOf(-40);
    expect(range.low, closeTo(-40, 0.0001));
    expect(range.high, closeTo(-32, 0.0001));
  });

  test('the limit on a factor is the same both ways round', () {
    expect(isPlausibleFactor(5), isTrue);
    expect(isPlausibleFactor(1 / 5), isTrue);
    expect(isPlausibleFactor(5.1), isFalse);
    expect(isPlausibleFactor(1 / 5.1), isFalse);
  });

  group('Variants', () {
    // Variant 1 stands at both gyms, variant 2 only at home.
    Exercise press() => Exercise(
      title: 'Chest press',
      primaryMuscle: const [],
      equipment: const [Equipment.machine],
      variants: [
        ExerciseVariant(id: 1, name: 'Variant 1'),
        ExerciseVariant(id: 2, name: 'Variant 2'),
      ],
      machines: [
        ExerciseMachine(id: 1, gymId: _home, variantId: 1, earlier: true),
        ExerciseMachine(id: 2, gymId: _home, variantId: 2),
        ExerciseMachine(id: 3, gymId: _hotel, variantId: 1),
      ],
    )..id = _legPress;
    final gyms = [_gym(_home, primary: true), _gym(_hotel)];
    final sessions = [
      for (var day = 0; day <= 60; day += 3) ...[
        _session(day, _home, 100),
        _session(day + 1, _home, 140, machineId: 2),
      ],
      _session(20, _hotel, 80, machineId: 3),
      _session(41, _hotel, 80, machineId: 3),
    ];

    Exercise measured() {
      final exercise = press();
      final factors = measureMachines(exercise, sessions, homeGymId: _home);
      for (final machine in exercise.machines) {
        machine
          ..isBaseline = factors.baselines.contains(_on(machine.id))
          ..factor = factors.estimates[_on(machine.id)]?.factor ?? 1
          ..samples = factors.estimates[_on(machine.id)]?.samples ?? 0;
      }
      return exercise;
    }

    test('convert between gyms, never between each other', () {
      final exercise = measured();
      double? weight(int from, int to) =>
          machineWeight(gyms, exercise, 100, from: _on(from), to: _on(to));
      expect(weight(1, 3), closeTo(80, 0.5));
      expect(weight(3, 1), closeTo(125, 0.5));
      expect(weight(1, 2), isNull);
      expect(weight(2, 1), isNull);
      expect(weight(2, 3), isNull);
      // Nobody said which variant this gym has.
      expect(
        machineWeight(
          gyms,
          exercise,
          100,
          from: _on(1),
          to: (machineId: null, gymId: 3),
        ),
        isNull,
      );
    });

    test('each reads only its own sets', () {
      final exercise = measured();
      expect(mainVariantOf(exercise, sessions), 1);
      expect(sessionsOfVariant(sessions, exercise, 2), hasLength(21));
      expect(
        sessionsOfVariant(
          sessions,
          exercise,
          2,
        ).every((session) => session.sets.single.machineId == 2),
        isTrue,
      );
    });

    test('a workout opens on the one asked for, else the one done there', () {
      final exercise = press();
      int? open(int gymId, {int? picked, int? planned, int? last}) =>
          machineToUse(
            exercise,
            machinesAt(exercise, gymId),
            picked: picked,
            planned: planned,
            last: last,
          )?.id;
      expect(open(_home, planned: 2, last: 1), 2);
      expect(open(_home, picked: 1, planned: 2), 1);
      expect(open(_home, last: 2), 2);
      // The one picked at home is asked for at the hotel too.
      expect(open(_hotel, picked: 1, planned: 2), 3);
      // Not there yet, and not guessed.
      expect(open(_hotel, planned: 2, last: 3), isNull);
      expect(open(3), isNull);
    });
  });
}
