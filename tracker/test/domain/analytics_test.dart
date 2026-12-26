import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/analytics.dart';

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

  group('normalizedWeight (§2.3)', () {
    test('supports per-exercise override before gym fallback', () {
      expect(
        normalizedWeight(
          100,
          const {2: 0.9},
          2,
          7,
          const {
            2: {7: 0.8},
          },
        ),
        closeTo(80, 0.001),
      );
    });
  });

  group('per-exercise series excludes warmups + normalizes', () {
    test('unifies the same movement across two gyms (checkpoint)', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 1, [
          _set(7, 100, 5, SetType.working),
          _set(7, 60, 8, SetType.warmup),
        ]),
        _session(DateTime(2026, 1, 2), 2, [
          _set(7, 110, 5, SetType.working),
          _set(7, 70, 8, SetType.warmup),
        ]),
      ];
      const multipliers = {1: 1.0, 2: 0.9};

      final series = exerciseBest1rm(sessions, multipliers, 7);
      expect(series, hasLength(2));
      expect(series[0].date, DateTime(2026, 1, 1));
      expect(series[0].value, closeTo(wathen1rm(weight: 100, reps: 5), 0.001));
      expect(series[1].value, closeTo(wathen1rm(weight: 99, reps: 5), 0.001));
    });
  });

  group('high-rep sets', () {
    test('are left out of 1RM but still count for volume and peak weight', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 1, [_set(7, 100, 16, SetType.working)]),
        _session(DateTime(2026, 1, 2), 1, [_set(7, 100, 5, SetType.working)]),
      ];

      expect(
        exerciseBest1rm(sessions, const {}, 7).single.value,
        closeTo(wathen1rm(weight: 100, reps: 5), 0.001),
      );
      expect(
        exerciseSummary(sessions, const {}, 7).best1rm,
        closeTo(wathen1rm(weight: 100, reps: 5), 0.001),
      );

      final snapshot = AnalyticsService().compute(
        sessions: sessions,
        multipliers: const {},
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
    final sessions = [
      _session(DateTime(2026, 1, 1), 1, [_set(7, -20, 10, SetType.working)]),
    ];

    final summary = exerciseSummary(sessions, const {}, 7);
    final snapshot = AnalyticsService().compute(
      sessions: sessions,
      multipliers: const {},
      exerciseId: 7,
    );
    expect(exerciseBest1rm(sessions, const {}, 7), isEmpty);
    expect(summary.best1rm, isNull);
    expect(snapshot.summary.best1rm, isNull);
    expect(summary.peakVolume.kilograms, 0);
    expect(snapshot.summary.peakVolume.kilograms, 0);
    expect(snapshot.peakWeight.single.value, -20);
  });

  group('volume trend (§2.1, §2.4)', () {
    test('excludes warmup sets and normalizes weight', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 2, [
          _set(1, 100, 5, SetType.working),
          _set(1, 60, 8, SetType.warmup),
        ]),
      ];
      const multipliers = {2: 0.9};
      final trend = volumeTrend(sessions, multipliers);
      expect(trend.single.value, closeTo(450, 0.001));
    });
  });

  group('AnalyticsService snapshots', () {
    test('recomputes when revision, filter, or multiplier changes', () {
      final sessions = [
        _session(DateTime(2026, 1, 1), 1, [_set(7, 100, 5, SetType.working)]),
      ];
      final service = AnalyticsService();
      final first = service.compute(
        sessions: sessions,
        multipliers: const {1: 1.0},
        revision: 1,
      );
      expect(
        identical(
          first,
          service.compute(
            sessions: sessions,
            multipliers: const {1: 1.0},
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
            multipliers: const {1: 0.9},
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
            multipliers: const {1: 1.0},
            exerciseId: 7,
            revision: 1,
          ),
        ),
        isFalse,
      );
    });
  });
}
