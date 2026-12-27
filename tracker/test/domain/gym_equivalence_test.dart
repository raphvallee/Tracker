import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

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
  SetType type = SetType.working,
}) => WorkoutSession(
  startTime: _start.add(Duration(days: day)),
  gymId: gymId,
  sets: [
    WorkoutSet(
      exerciseId: exerciseId,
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

  group('estimateExerciseFactor', () {
    FactorEstimate? estimate(List<WorkoutSession> sessions, {DateTime? now}) =>
        estimateExerciseFactor(
          sessions,
          exerciseId: _legPress,
          homeGymId: _home,
          gymId: _hotel,
          now: now,
        );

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

  group('gymFactorOf', () {
    test('home is 1; else set by hand, the estimate, or unknown', () {
      expect(
        gymFactorOf(_gym(_home, primary: true), _legPress).source,
        FactorSource.home,
      );
      final hotel = _gym(
        _hotel,
        rows: [
          GymExerciseMultiplier(
            exerciseId: _legPress,
            multiplier: 0.9,
            estimate: 0.9,
            samples: 6,
            spread: 0.02,
          ),
          GymExerciseMultiplier(
            exerciseId: 11,
            multiplier: 1.1,
            manual: true,
            estimate: 1.05,
          ),
        ],
      );
      final estimated = gymFactorOf(hotel, _legPress);
      expect(estimated.value, 0.9);
      expect(estimated.source, FactorSource.estimated);
      expect(estimated.samples, 6);
      final manual = gymFactorOf(hotel, 11);
      expect(manual.value, 1.1);
      expect(manual.source, FactorSource.manual);
      expect(manual.estimate, 1.05);
      // Another machine's factor says nothing about this one: no gym-wide
      // fallback.
      expect(gymFactorOf(hotel, 12).isKnown, isFalse);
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
          estimate: 0.9,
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
          converts: converts,
          gyms: gyms,
          exerciseId: _legPress,
          fromGymId: from,
          toGymId: to,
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
          converts: true,
          gyms: gyms,
          exerciseId: _legPress,
          fromGymId: null,
          toGymId: _hotel,
        ),
        isNull,
      );
    });
  });

  group('refreshedFactors', () {
    final sessions = _progressing(
      homeDays: [for (var d = 0; d <= 60; d += 3) d],
      hotelDays: [20, 40],
    );

    test('keeps a factor set by hand and learns the estimate beside it', () {
      final hotel = _gym(
        _hotel,
        rows: [
          GymExerciseMultiplier(
            exerciseId: _legPress,
            multiplier: 1.2,
            manual: true,
          ),
        ],
      );
      final rows = refreshedFactors(
        hotel,
        sessions,
        homeGymId: _home,
        exerciseIds: [_legPress],
      );
      expect(rows, hasLength(1));
      expect(rows.single.manual, isTrue);
      expect(rows.single.multiplier, 1.2);
      expect(rows.single.estimate, closeTo(0.9, 0.01));
      expect(rows.single.samples, 2);
    });

    test('replaces an estimate and drops one with nothing behind it', () {
      final hotel = _gym(
        _hotel,
        rows: [
          GymExerciseMultiplier(exerciseId: _legPress, multiplier: 0.5),
          GymExerciseMultiplier(exerciseId: 11, multiplier: 0.7),
        ],
      );
      final rows = refreshedFactors(
        hotel,
        sessions,
        homeGymId: _home,
        exerciseIds: [_legPress, 11],
      );
      expect(rows.map((row) => row.exerciseId), [_legPress]);
      expect(rows.single.multiplier, closeTo(0.9, 0.01));
    });
  });

  group('rebasedOn', () {
    test('measures every factor against the new primary gym', () {
      final home = _gym(_home, primary: true);
      final hotel = _gym(
        _hotel,
        rows: [
          GymExerciseMultiplier(
            exerciseId: _legPress,
            multiplier: 0.8,
            manual: true,
          ),
          // Nothing links this one to the new home: it goes.
          GymExerciseMultiplier(exerciseId: 11, multiplier: 1.3, manual: true),
        ],
      );
      final coast = _gym(
        3,
        rows: [
          GymExerciseMultiplier(
            exerciseId: _legPress,
            multiplier: 1.1,
            manual: true,
          ),
        ],
      );
      rebasedOn([home, hotel, coast], 3);
      expect(coast.isPrimary, isTrue);
      expect(coast.perExerciseMultipliers, isEmpty);
      expect(home.isPrimary, isFalse);
      expect(
        home.perExerciseMultipliers.single.multiplier,
        closeTo(1 / 1.1, 0.0001),
      );
      expect(
        hotel.perExerciseMultipliers.single.multiplier,
        closeTo(0.8 / 1.1, 0.0001),
      );
    });

    test('drops a factor set by hand that would leave the limit', () {
      GymExerciseMultiplier manual(double factor) => GymExerciseMultiplier(
        exerciseId: _legPress,
        multiplier: factor,
        manual: true,
      );
      final home = _gym(1, primary: true);
      final hotel = _gym(2, rows: [manual(3)]);
      final coast = _gym(3, rows: [manual(0.5)]);
      rebasedOn([home, hotel, coast], 3);
      expect(hotel.perExerciseMultipliers, isEmpty);
      expect(home.perExerciseMultipliers.single.multiplier, 2);
    });
  });

  test('the likely range takes both estimates into account', () {
    GymFactor estimated(double value, double spread) =>
        GymFactor(value, FactorSource.estimated, samples: 9, spread: spread);
    final range = GymConversion(
      from: _gym(_hotel),
      to: _gym(3),
      fromFactor: estimated(0.5, 0.2),
      toFactor: estimated(1, 0.1),
    ).rangeOf(100);
    expect(range.low, closeTo(100 * 0.3 / 1.1, 0.0001));
    expect(range.high, closeTo(100 * 0.7 / 0.9, 0.0001));
  });

  test('the limit on a factor is the same both ways round', () {
    expect(isPlausibleFactor(5), isTrue);
    expect(isPlausibleFactor(1 / 5), isTrue);
    expect(isPlausibleFactor(5.1), isFalse);
    expect(isPlausibleFactor(1 / 5.1), isFalse);
  });
}
