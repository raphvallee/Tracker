import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

WorkoutSet _set(int exerciseId, double weight, double reps, SetType type) =>
    WorkoutSet(exerciseId: exerciseId, weight: weight, reps: reps, type: type);

WorkoutSession _session(DateTime start, int gymId, List<WorkoutSet> sets) =>
    WorkoutSession(startTime: start, gymId: gymId, sets: sets);

void main() {
  group('effective reps', () {
    test('a rated set counts the reps it had left', () {
      expect(effectiveRepsOf(8, 7), 11);
      expect(effectiveRepsOf(8, 10), 8);
      expect(effectiveRepsOf(8, 9.5), 8.5);
      expect(effectiveRepsOf(8, 5), 12);
    });

    test('oneRmOf uses effective reps and drops sets above the cut-off', () {
      expect(
        oneRmOf(weight: 100, reps: 5),
        closeTo(wathen1rm(weight: 100, reps: 5), 1e-9),
      );
      expect(
        oneRmOf(weight: 100, reps: 10, rpe: 8),
        closeTo(wathen1rm(weight: 100, reps: 12), 1e-9),
      );
      expect(oneRmOf(weight: 100, reps: 1, rpe: 10), 100);
      expect(
        oneRmOf(weight: 100, reps: 12, rpe: 7),
        closeTo(wathen1rm(weight: 100, reps: 15), 1e-9),
      );
      expect(oneRmOf(weight: 100, reps: 12, rpe: 8), isNotNull);
      expect(
        oneRmOf(weight: 100, reps: 15),
        closeTo(wathen1rm(weight: 100, reps: 15), 1e-9),
      );
      expect(oneRmOf(weight: 100, reps: 13, rpe: 7), isNull);
      expect(oneRmOf(weight: 100, reps: 16), isNull);
    });
  });

  group('HomeWeights', () {
    final press = Exercise(
      title: 'Leg press',
      primaryMuscle: [Muscle.quadriceps],
      equipment: [Equipment.machine],
    )..id = 7;
    final gyms = [
      Gym(name: 'Home', isPrimary: true)..id = 1,
      Gym(
        name: 'Hotel',
        perExerciseMultipliers: [
          GymExerciseMultiplier(exerciseId: 7, multiplier: 0.9),
        ],
      )..id = 2,
      Gym(name: 'Unmeasured')..id = 3,
    ];

    test('brings a machine home, or leaves it out', () {
      final weights = HomeWeights(gyms, [press]);
      double? at(int? gymId, {int exerciseId = 7}) => weights.of(
        100,
        exerciseId: exerciseId,
        gymId: gymId,
        machineId: null,
      );

      expect(at(1), 100);
      expect(at(2), closeTo(90, 1e-9));
      // Not measured, deleted, and no gym once there are gyms.
      expect([at(3), at(9), at(null)], [null, null, null]);
      // What is no machine weighs the same anywhere.
      expect(at(3, exerciseId: 8), 100);
    });

    test('rounds a suggestion and a PR bar alike', () {
      final away = [
        Gym(name: 'Home', isPrimary: true)..id = 1,
        Gym(
          name: 'Hotel',
          perExerciseMultipliers: [
            GymExerciseMultiplier(exerciseId: 7, multiplier: 1.04),
          ],
        )..id = 2,
      ];
      expect(
        machineLoad(
          away,
          press,
          32.5,
          WeightUnit.kilograms,
          from: (machineId: null, gymId: 1),
          to: (machineId: null, gymId: 2),
        ),
        32.5,
      );
    });

    test('takes the first gym for home when none is marked', () {
      final weights = HomeWeights([Gym(name: 'Only')..id = 4], [press]);
      expect(weights.of(100, exerciseId: 7, gymId: 4, machineId: null), 100);
    });

    test('a graph says that it left sets out', () {
      GraphSeries graph(int gymId) => graphSeries(
        sessions: [
          _session(DateTime(2026), gymId, [_set(7, 100, 5, SetType.working)]),
        ],
        exerciseId: 7,
        metric: GraphMetric.best1rm,
        range: GraphTimeframe.all,
        now: DateTime(2026, 6),
        weights: HomeWeights(gyms, [press]),
      );
      expect((graph(3).isEmpty, graph(3).leftOut), (true, true));
      expect((graph(2).leftOut, graph(2).converted), (false, true));
      expect((graph(1).leftOut, graph(1).converted), (false, false));
    });

    test('an assisted set is no estimate, not a set left out', () {
      final graph = graphSeries(
        sessions: [
          _session(DateTime(2026), 1, [_set(7, -20, 5, SetType.working)]),
        ],
        exerciseId: 7,
        metric: GraphMetric.best1rm,
        range: GraphTimeframe.all,
        now: DateTime(2026, 6),
        weights: HomeWeights(gyms, [press]),
      );
      expect(
        (graph.isEmpty, graph.noEstimate, graph.leftOut),
        (true, true, false),
      );

      GraphSeries of(List<WorkoutSet> sets, {DateTime? notBefore}) =>
          graphSeries(
            sessions: [_session(DateTime(2026), 1, sets)],
            exerciseId: 7,
            metric: GraphMetric.best1rm,
            range: GraphTimeframe.all,
            now: DateTime(2026, 6),
            notBefore: notBefore,
            weights: HomeWeights(gyms, [press]),
          );
      // A refused set beside a good one costs the workout no point.
      final mixed = of([
        _set(7, 100, 5, SetType.working),
        _set(7, 100, 20, SetType.working),
      ]);
      expect((mixed.noEstimate, mixed.noEstimateWorkout), (true, false));
      expect(graph.noEstimateWorkout, isTrue);
      // What came before a block says nothing about it.
      final block = of([
        _set(7, -20, 5, SetType.working),
      ], notBefore: DateTime(2026, 3));
      expect((block.noEstimate, block.noEstimateWorkout), (false, false));
    });

    test('a column counts the workouts that add nothing to it', () {
      final volume = graphSeries(
        sessions: [
          _session(DateTime(2026, 1, 5), 1, [_set(7, 100, 5, SetType.working)]),
          _session(DateTime(2026, 2, 5), 1, [_set(7, -20, 5, SetType.working)]),
          _session(DateTime(2026, 2, 9), 3, [_set(7, 100, 5, SetType.working)]),
        ],
        exerciseId: 7,
        metric: GraphMetric.volume,
        range: GraphTimeframe.lastYear,
        now: DateTime(2026, 2, 20),
        weights: HomeWeights(gyms, [press]),
      );
      expect(
        volume.buckets
            .map((b) => (b.value, b.sessions))
            .toList()
            .sublist(volume.buckets.length - 2),
        [(500, 1), (0, 2)],
      );
      expect((volume.noEstimate, volume.leftOut), (true, true));
    });

    test('keeps everything for who never set up a gym', () {
      final weights = HomeWeights(const [], [press]);
      expect(weights.of(100, exerciseId: 7, gymId: null, machineId: null), 100);
    });

    test('a snapshot counts the workout it leaves out of the numbers', () {
      final snapshot = AnalyticsService().compute(
        sessions: [
          _session(DateTime(2026), 1, [_set(7, 100, 5, SetType.working)]),
          _session(DateTime(2026, 2), 3, [_set(7, 200, 5, SetType.working)]),
        ],
        weights: HomeWeights(gyms, [press]),
        exerciseId: 7,
      );
      expect(snapshot.peakWeight.map((p) => p.value), [100]);
      expect(snapshot.volume.map((p) => p.value), [500]);
      expect(snapshot.summary.sessionCount, 2);
    });
  });

  group('high-rep sets', () {
    test('are left out of 1RM but still count for volume and peak weight', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 1, [_set(7, 100, 16, SetType.working)]),
        _session(DateTime(2026, 1, 2), 1, [_set(7, 100, 5, SetType.working)]),
      ];

      final snapshot = AnalyticsService().compute(
        sessions: sessions,
        weights: HomeWeights.asLogged(),
        exerciseId: 7,
      );
      expect(snapshot.best1rm, hasLength(1));
      expect(
        snapshot.best1rm.single.value,
        closeTo(wathen1rm(weight: 100, reps: 5), 0.001),
      );
      expect(snapshot.peakWeight, hasLength(2));
      expect(snapshot.volume.map((p) => p.value), [1600, 500]);
      expect(snapshot.summary.peakVolume.kilograms, 1600);
    });
  });

  test('an assisted set has no 1RM or volume, only its logged weight', () {
    final snapshot = AnalyticsService().compute(
      sessions: [
        _session(DateTime(2026, 1, 1), 1, [_set(7, -20, 10, SetType.working)]),
      ],
      weights: HomeWeights.asLogged(),
      exerciseId: 7,
    );
    expect(snapshot.best1rm, isEmpty);
    expect(snapshot.summary.best1rm, isNull);
    expect(snapshot.summary.peakVolume.kilograms, 0);
    expect(snapshot.peakWeight.single.value, -20);
  });

  group('AnalyticsService snapshots', () {
    test('recomputes when revision, filter, or weights change', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 1, [_set(7, 100, 5, SetType.working)]),
      ];
      final service = AnalyticsService();
      final first = service.compute(
        sessions: sessions,
        weights: HomeWeights.asLogged(),
        revision: 1,
      );
      expect(
        identical(
          first,
          service.compute(
            sessions: sessions,
            weights: HomeWeights.asLogged(),
            revision: 2,
          ),
        ),
        isFalse,
      );
      expect(
        identical(
          first,
          service.compute(
            sessions: sessions,
            weights: HomeWeights([
              Gym(name: 'Home', isPrimary: true)..id = 1,
            ], const []),
            revision: 1,
          ),
        ),
        isFalse,
      );
      expect(
        identical(
          first,
          service.compute(
            sessions: sessions,
            weights: HomeWeights.asLogged(),
            exerciseId: 7,
            revision: 1,
          ),
        ),
        isFalse,
      );
      // A rating corrected on a saved set changes its 1RM.
      sessions.single.sets.single.rpe = 7;
      expect(
        identical(
          first,
          service.compute(
            sessions: sessions,
            weights: HomeWeights.asLogged(),
            revision: 1,
          ),
        ),
        isFalse,
      );
    });
  });
}
