import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

const _bench = 7;
const _squat = 8;

// A Wednesday.
final _now = DateTime(2026, 11, 11, 18);

WorkoutSet _set(
  double weight,
  double reps, {
  int exercise = _bench,
  SetType type = SetType.working,
}) => WorkoutSet(exerciseId: exercise, weight: weight, reps: reps, type: type);

WorkoutSession _session(
  DateTime start,
  List<WorkoutSet> sets, {
  int gymId = 1,
  String title = 'Push Day',
}) => WorkoutSession(title: title, startTime: start, gymId: gymId, sets: sets);

GraphSeries _series(
  List<WorkoutSession> sessions,
  GraphMetric metric, {
  GraphTimeframe range = GraphTimeframe.all,
  HomeWeights? weights,
}) => graphSeries(
  sessions: sessions,
  exerciseId: _bench,
  metric: metric,
  range: range,
  now: _now,
  weights: weights ?? HomeWeights.asLogged(),
);

void main() {
  group('graphRangeStart', () {
    test('counts calendar months back from now, from the start of the day', () {
      expect(
        graphRangeStart(GraphTimeframe.lastMonth, _now),
        DateTime(2026, 10, 11),
      );
      expect(
        graphRangeStart(GraphTimeframe.last3Months, _now),
        DateTime(2026, 8, 11),
      );
      expect(
        graphRangeStart(GraphTimeframe.lastYear, _now),
        DateTime(2025, 11, 11),
      );
      expect(graphRangeStart(GraphTimeframe.all, _now), isNull);
    });

    test('a day the earlier month lacks becomes its last one', () {
      expect(
        graphRangeStart(GraphTimeframe.lastMonth, DateTime(2026, 3, 31)),
        DateTime(2026, 2, 28),
      );
    });
  });

  group('estimated 1RM', () {
    test('is each session best working set of the exercise', () {
      final series = _series([
        _session(DateTime(2026, 11, 3), [
          _set(140, 1, type: SetType.warmup),
          _set(200, 5, exercise: _squat),
          _set(100, 5),
          _set(105, 1),
        ]),
      ], GraphMetric.best1rm);
      final session = series.sessions.single;
      expect(session.value, closeTo(wathen1rm(weight: 100, reps: 5), 1e-9));
      expect(session.set!.weight, 100);
      expect(session.set!.reps, 5);
      expect(session.sets, 2);
      expect(session.title, 'Push Day');
    });

    test('drops sets above 15 effective reps from 1RM and PRs', () {
      final sessions = [
        _session(DateTime(2026, 11, 1), [_set(100, 5)]),
        _session(DateTime(2026, 11, 2), [_set(120, 16)]),
        _session(DateTime(2026, 11, 3), [_set(105, 5)]),
      ];
      for (final metric in [GraphMetric.best1rm, GraphMetric.record1rm]) {
        final series = _series(sessions, metric);
        expect(series.sessions, hasLength(2));
        expect(series.sessions.map((s) => s.value), [
          closeTo(wathen1rm(weight: 100, reps: 5), 1e-9),
          closeTo(wathen1rm(weight: 105, reps: 5), 1e-9),
        ]);
      }

      expect(_series(sessions, GraphMetric.peakWeight).sessions, hasLength(3));
      expect(
        _series(sessions, GraphMetric.volume).sessions.map((s) => s.value),
        [500, 1920, 525],
      );
    });
  });

  group('1RM PR', () {
    final sessions = [
      _session(DateTime(2026, 6, 1), [_set(100, 1)]),
      _session(DateTime(2026, 9, 1), [_set(95, 1)]),
      _session(DateTime(2026, 10, 1), [_set(105, 1)]),
      _session(DateTime(2026, 10, 15), [_set(102, 1)]),
      _session(DateTime(2026, 11, 1), [_set(107.5, 1)]),
    ];

    test('the best climbs only on a new record', () {
      final series = _series(sessions, GraphMetric.record1rm);
      expect(series.sessions.map((s) => s.best), [100, 100, 105, 105, 107.5]);
      // A first time is no PR.
      expect(series.sessions.map((s) => s.isRecord), [
        false,
        false,
        true,
        false,
        true,
      ]);
      expect(series.latest, 107.5);
      expect(series.change, 7.5);

      // 132.28 lb is 60 kg with a hair on it: no PR, as in History.
      final typed = _series([
        _session(DateTime(2026, 11, 1), [_set(60, 5)]),
        _session(DateTime(2026, 11, 2), [_set(132.28 * 0.45359237, 5)]),
      ], GraphMetric.peakWeight);
      expect(typed.sessions.map((s) => s.isRecord), [false, false]);
    });

    test('workouts of one moment are not held against each other', () {
      final at = DateTime(2026, 11, 2);
      final series = _series([
        _session(DateTime(2026, 11, 1), [_set(90, 1)]),
        _session(at, [_set(100, 1)]),
        _session(at, [_set(95, 1)]),
      ], GraphMetric.record1rm);
      expect(series.sessions.map((s) => s.isRecord), [false, true, true]);
    });

    test('starts from the best before the range', () {
      final series = _series(
        sessions,
        GraphMetric.record1rm,
        range: GraphTimeframe.last3Months,
      );
      expect(series.bestBefore, 100);
      expect(series.sessions, hasLength(4));
      expect(series.change, 7.5);
    });
  });

  group('volume', () {
    test('goes by week over 3 months, empty weeks included', () {
      final series = _series(
        [
          // Before the range.
          _session(DateTime(2026, 7, 1), [_set(100, 10)]),
          _session(DateTime(2026, 10, 27), [_set(100, 10), _set(100, 10)]),
          _session(DateTime(2026, 10, 30), [_set(50, 10)]),
          _session(DateTime(2026, 11, 10), [_set(100, 5)]),
        ],
        GraphMetric.volume,
        range: GraphTimeframe.last3Months,
      );
      expect(series.period, GraphPeriod.week);
      // 11 Aug 2026 is a Tuesday: the range snaps back to that Monday.
      expect(series.from, DateTime(2026, 8, 10));
      expect(series.buckets.first.start, DateTime(2026, 8, 10));
      expect(series.buckets.last.start, DateTime(2026, 11, 9));
      expect(series.buckets.last.isCurrent, isTrue);
      expect(series.buckets.length, 14);
      final weekOf26Oct = series.buckets.firstWhere(
        (b) => b.start == DateTime(2026, 10, 26),
      );
      expect(weekOf26Oct.value, 2500);
      expect(weekOf26Oct.sessions, 2);
      expect(series.buckets.where((b) => b.value == 0).length, 12);
      // The headline is the last finished week, not the running one.
      expect(series.headlineBucket!.start, DateTime(2026, 11, 2));
      expect(series.latest, 0);
      expect(series.average, closeTo(2500, 1e-9));
      expect(series.change, isNull);
    });
  });
}
