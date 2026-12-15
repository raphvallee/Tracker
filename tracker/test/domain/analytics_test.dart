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
      expect(series[0].value, closeTo(epley1rm(weight: 100, reps: 5), 0.001));
      expect(series[1].value, closeTo(epley1rm(weight: 99, reps: 5), 0.001));
    });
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
