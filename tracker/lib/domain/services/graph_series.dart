import 'dart:math' as math;

import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/personal_best.dart';

/// Where [range] starts: the start of the day that many calendar months
/// before [now]; null for all time.
DateTime? graphRangeStart(GraphTimeframe range, DateTime now) {
  final months = switch (range) {
    GraphTimeframe.all => null,
    GraphTimeframe.lastMonth => 1,
    GraphTimeframe.last3Months => 3,
    GraphTimeframe.lastYear => 12,
  };
  if (months == null) return null;
  return monthsBack(now, months);
}

/// How volume is grouped: by week over a month or three, by month beyond.
enum GraphPeriod { week, month }

/// How volume is grouped over [range].
GraphPeriod graphPeriodOf(GraphTimeframe range) => switch (range) {
  GraphTimeframe.lastMonth || GraphTimeframe.last3Months => GraphPeriod.week,
  GraphTimeframe.lastYear || GraphTimeframe.all => GraphPeriod.month,
};

/// The Monday (or the 1st) that starts the [period] holding [date].
DateTime graphPeriodStart(DateTime date, GraphPeriod period) =>
    switch (period) {
      GraphPeriod.week => DateTime(
        date.year,
        date.month,
        date.day - (date.weekday - 1),
      ),
      GraphPeriod.month => DateTime(date.year, date.month),
    };

DateTime _nextPeriod(DateTime start, GraphPeriod period) => switch (period) {
  GraphPeriod.week => DateTime(start.year, start.month, start.day + 7),
  GraphPeriod.month => DateTime(start.year, start.month + 1),
};

/// The set a session's value came from, as logged (not normalized).
class GraphSet {
  const GraphSet({required this.weight, required this.reps});

  final double weight;
  final double reps;
}

/// One session of a graph's exercise.
class GraphSession {
  const GraphSession({
    required this.date,
    required this.value,
    required this.best,
    required this.isRecord,
    required this.isOverallRecord,
    required this.sessionId,
    required this.title,
    required this.sets,
    this.set,
  });

  final DateTime date;

  /// What the session scored on the graph's metric, in kilograms.
  final double value;

  /// The highest [value] up to and including this session, all time.
  final double best;

  /// Whether [value] beat every earlier session of the series, of the block
  /// when the series starts at one. A first time beats nothing; a record
  /// over all time is one in the block too.
  final bool isRecord;

  /// Whether [value] beat every earlier session, before a block included.
  final bool isOverallRecord;

  /// The PR [value] is: the best ever, the best of the block only, or none.
  GraphRecord? get record => !isRecord
      ? null
      : isOverallRecord
      ? GraphRecord.overall
      : GraphRecord.block;

  final int sessionId;
  final String title;

  /// Working sets of the exercise in the session.
  final int sets;

  /// The set behind [value]; null for volume, which sums them all.
  final GraphSet? set;
}

/// What a PR beats: every workout ever, or only the training block's, a
/// Block PR.
enum GraphRecord { overall, block }

/// A week or a month of volume.
class GraphBucket {
  const GraphBucket({
    required this.start,
    required this.value,
    required this.sessions,
    required this.isCurrent,
  });

  final DateTime start;
  final double value;
  final int sessions;

  /// The week or month still running.
  final bool isCurrent;
}

/// What a graph comes to over every workout: the best ever, or for volume
/// the average week or month.
class GraphOverall {
  const GraphOverall({required this.value, this.date, this.sessionId});

  final double value;

  /// When the best was first reached, and in which session; null for volume.
  final DateTime? date;
  final int? sessionId;
}

/// The other reading of a graph while a training block runs: the block next
/// to every workout, whichever one the graph leads with.
class GraphComparison {
  const GraphComparison({
    required this.scope,
    required this.blockStart,
    this.overall,
    this.block,
  });

  /// What the graph leads with.
  final GraphScope scope;
  final DateTime blockStart;

  /// Null when the exercise was never done.
  final GraphOverall? overall;

  /// What the block's own headline shows; null when the exercise was not
  /// done in it.
  final double? block;
}

/// What one graph plots over its range, plus what its headline reads.
class GraphSeries {
  const GraphSeries({
    required this.metric,
    required this.range,
    required this.from,
    required this.to,
    required this.sessions,
    this.bestBefore,
    this.period,
    this.buckets = const [],
    this.comparison,
    this.leftOut = false,
    this.noEstimate = false,
    this.noEstimateWorkout = false,
    this.unlisted = false,
    this.converted = false,
    this.assisted = false,
  });

  /// Whether a set in range was left out, as its machine cannot be compared
  /// with the home gym's.
  final bool leftOut;

  /// Whether a set in range gives this metric nothing to plot ([oneRmOf],
  /// [volumeOf]): no number is possible, unlike [leftOut].
  final bool noEstimate;

  /// Whether a whole workout in range has no point because of [noEstimate].
  final bool noEstimateWorkout;

  /// Whether a workout in range is not among [sessions], as nothing of it
  /// could be measured. A volume column still counts it.
  final bool unlisted;

  /// Whether a weight in range was converted from another gym's machine.
  final bool converted;

  /// Whether the exercise was only ever done with help
  /// ([assistedExercisesIn]): its values are below zero, and less help is
  /// better.
  final bool assisted;

  final GraphMetric metric;
  final GraphTimeframe range;

  /// Where the time axis starts: the range start (a week or month start for
  /// volume), or the first session for all time.
  final DateTime from;
  final DateTime to;

  /// The sessions in range, oldest first.
  final List<GraphSession> sessions;

  /// The highest value before the range; null when nothing came before.
  final double? bestBefore;

  /// Volume only: the period its columns stand for, and the columns, oldest
  /// first, empty weeks or months included.
  final GraphPeriod? period;
  final List<GraphBucket> buckets;

  /// The block against every workout; null without a training block.
  final GraphComparison? comparison;

  GraphSeries compared(GraphComparison comparison) => GraphSeries(
    metric: metric,
    range: range,
    from: from,
    to: to,
    sessions: sessions,
    bestBefore: bestBefore,
    period: period,
    buckets: buckets,
    comparison: comparison,
    leftOut: leftOut,
    noEstimate: noEstimate,
    noEstimateWorkout: noEstimateWorkout,
    unlisted: unlisted,
    converted: converted,
    assisted: assisted,
  );

  bool get isEmpty => sessions.isEmpty;

  /// What the headline shows at rest: the newest session's value, the best
  /// ever for a record graph, the last finished week or month for volume.
  double? get latest {
    switch (metric) {
      case GraphMetric.volume:
        return headlineBucket?.value;
      case GraphMetric.record1rm:
        return sessions.isEmpty ? bestBefore : sessions.last.best;
      case GraphMetric.best1rm:
      case GraphMetric.peakWeight:
      case GraphMetric.longestHold:
        return sessions.isEmpty ? null : sessions.last.value;
    }
  }

  /// How far [latest] moved over the range; null when there is nothing to
  /// compare it with. A record graph compares the best at both ends.
  double? get change {
    switch (metric) {
      case GraphMetric.volume:
        return null;
      case GraphMetric.record1rm:
        if (sessions.isEmpty) return bestBefore == null ? null : 0;
        final start = bestBefore;
        if (start == null) {
          return sessions.length < 2
              ? null
              : sessions.last.best - sessions.first.value;
        }
        return sessions.last.best - start;
      case GraphMetric.best1rm:
      case GraphMetric.peakWeight:
      case GraphMetric.longestHold:
        return sessions.length < 2
            ? null
            : sessions.last.value - sessions.first.value;
    }
  }

  /// Volume: the last finished week or month, or the running one when none
  /// has finished yet.
  GraphBucket? get headlineBucket {
    if (sessions.isEmpty || buckets.isEmpty) return null;
    for (final bucket in buckets.reversed) {
      if (!bucket.isCurrent) return bucket;
    }
    return buckets.last;
  }

  /// Volume: the average finished week or month trained in, so a break does
  /// not sink it.
  double? get average {
    final period = this.period;
    if (period == null) return null;
    final totals = _periodTotals(sessions, period)
      ..remove(graphPeriodStart(to, period));
    return totals.isEmpty ? null : _mean(totals.values);
  }
}

/// The graph of [metric] for [exerciseId] (every exercise when null) over
/// [range] up to [now]. Warm-ups are left out, weights count as [weights]
/// brings them home, and what it refuses is left out.
///
/// [notBefore], when given, is a training block's start: sessions before it
/// are left out, so records and bests restart there (a record that beats
/// them too is still a PR, the rest are Block PRs), and the time
/// axis never starts before it, however far back [range] reaches. "All"
/// then means since [notBefore]. [assisted] is [GraphSeries.assisted].
GraphSeries graphSeries({
  required List<WorkoutSession> sessions,
  required int? exerciseId,
  required GraphMetric metric,
  required GraphTimeframe range,
  required DateTime now,
  DateTime? notBefore,
  required HomeWeights weights,
  bool assisted = false,
}) {
  // Where the range starts, before the first session is known.
  var cut = graphRangeStart(range, now);
  if (notBefore != null && (cut == null || notBefore.isAfter(cut))) {
    cut = notBefore;
  }
  if (cut != null && metric == GraphMetric.volume) {
    cut = graphPeriodStart(cut, graphPeriodOf(range));
  }
  var leftOut = false;
  var noEstimate = false;
  var noEstimateWorkout = false;
  var converted = false;
  // Workouts done with nothing to add up: a column still counts them.
  final unmeasured = <DateTime>[];
  final all = _measured(
    sessions: sessions,
    exerciseId: exerciseId,
    metric: metric,
    notBefore: notBefore,
    weights: weights,
    onSession: (date, measured) {
      // Before the block, nothing is in view.
      if (notBefore != null && date.isBefore(notBefore)) return;
      if (cut != null && date.isBefore(cut)) return;
      leftOut |= measured.leftOut;
      noEstimate |= measured.noEstimate;
      converted |= measured.converted;
      noEstimateWorkout |= measured.value == null && measured.noEstimate;
      if (measured.value == null && (measured.leftOut || measured.noEstimate)) {
        unmeasured.add(date);
      }
    },
  );

  final period = metric == GraphMetric.volume ? graphPeriodOf(range) : null;
  var from =
      graphRangeStart(range, now) ?? (all.isEmpty ? now : all.first.date);
  // A block start later than the range start clamps the axis (and, for
  // volume, the first bucket) to the block, so no empty weeks or months
  // stand before it.
  if (notBefore != null && notBefore.isAfter(from)) from = notBefore;
  from = period == null
      ? DateTime(from.year, from.month, from.day)
      : graphPeriodStart(from, period);
  final shown = [
    for (final session in all)
      if (!session.date.isBefore(from)) session,
  ];
  final before = all.length - shown.length;
  return GraphSeries(
    metric: metric,
    range: range,
    from: from,
    to: now,
    sessions: shown,
    bestBefore: before == 0 ? null : all[before - 1].best,
    period: period,
    buckets: period == null || all.isEmpty
        ? const []
        : _buckets(shown, unmeasured, from, now, period),
    leftOut: leftOut,
    noEstimate: noEstimate,
    noEstimateWorkout: noEstimateWorkout,
    unlisted: unmeasured.any((date) => !date.isBefore(from)),
    converted: converted,
    assisted: assisted,
  );
}

/// What [metric] of [exerciseId] comes to over every one of [sessions]: the
/// best ever, or for volume the average finished [period] trained in. Weeks
/// and months without the exercise are left out, so a long break does not
/// sink the average. Null when the exercise was never done.
GraphOverall? graphOverall({
  required List<WorkoutSession> sessions,
  required int exerciseId,
  required GraphMetric metric,
  required GraphPeriod period,
  required DateTime now,
  required HomeWeights weights,
}) {
  final all = _measured(
    sessions: sessions,
    exerciseId: exerciseId,
    metric: metric,
    weights: weights,
  );
  if (all.isEmpty) return null;
  if (metric != GraphMetric.volume) {
    // The first session to reach it.
    final best = all.firstWhere(
      (session) => !beats(all.last.best, session.value),
    );
    return GraphOverall(
      value: best.value,
      date: best.date,
      sessionId: best.sessionId,
    );
  }
  final totals = _periodTotals(all, period);
  // The running week or month counts only while there is no finished one.
  if (totals.length > 1) totals.remove(graphPeriodStart(now, period));
  return GraphOverall(value: _mean(totals.values));
}

/// The volume of each [period] that has a measured session.
Map<DateTime, double> _periodTotals(
  List<GraphSession> sessions,
  GraphPeriod period,
) {
  final totals = <DateTime, double>{};
  for (final session in sessions) {
    final start = graphPeriodStart(session.date, period);
    totals[start] = (totals[start] ?? 0) + session.value;
  }
  return totals;
}

double _mean(Iterable<double> values) =>
    values.reduce((a, b) => a + b) / values.length;

/// Every session of [exerciseId] since [notBefore], oldest first, measured.
/// Sessions before [notBefore] are left out but still count for
/// [GraphSession.isOverallRecord].
List<GraphSession> _measured({
  required List<WorkoutSession> sessions,
  required int? exerciseId,
  required GraphMetric metric,
  DateTime? notBefore,
  required HomeWeights weights,
  void Function(DateTime date, _Measured measured)? onSession,
}) {
  final ordered = [...sessions]
    ..sort((a, b) => a.startTime.compareTo(b.startTime));
  final all = <GraphSession>[];
  var best = double.negativeInfinity;
  var bestEver = double.negativeInfinity;
  // The bests before this start time: workouts that started at the same
  // moment do not count for each other, as in PersonalRecords.
  var earlierBest = best;
  var earlierBestEver = bestEver;
  DateTime? start;
  for (final session in ordered) {
    if (session.startTime != start) {
      start = session.startTime;
      earlierBest = best;
      earlierBestEver = bestEver;
    }
    final read = _measure(session, exerciseId, metric, weights);
    onSession?.call(session.startTime, read);
    final measured = read.value;
    if (measured == null) continue;
    // Nothing before it: a first time, no record.
    final isOverallRecord =
        earlierBestEver.isFinite && beats(measured.value, earlierBestEver);
    bestEver = math.max(bestEver, measured.value);
    if (notBefore != null && session.startTime.isBefore(notBefore)) continue;
    final isRecord =
        isOverallRecord ||
        (earlierBest.isFinite && beats(measured.value, earlierBest));
    best = math.max(best, measured.value);
    all.add(
      GraphSession(
        date: session.startTime,
        value: measured.value,
        best: best,
        isRecord: isRecord,
        isOverallRecord: isOverallRecord,
        sessionId: session.id,
        title: session.title,
        sets: measured.sets,
        set: measured.set,
      ),
    );
  }
  return all;
}

/// One session on a metric: [value] is null when no set counts.
typedef _Measured = ({
  ({double value, int sets, GraphSet? set})? value,
  bool leftOut,
  bool noEstimate,
  bool converted,
});

_Measured _measure(
  WorkoutSession session,
  int? exerciseId,
  GraphMetric metric,
  HomeWeights weights,
) {
  var count = 0;
  var total = 0.0;
  double? best;
  GraphSet? top;
  var leftOut = false;
  var noEstimate = false;
  var converted = false;
  for (final set in session.sets) {
    if (set.isWarmup) continue;
    if (exerciseId != null && set.exerciseId != exerciseId) continue;
    final weight = weights.of(
      set.weight,
      exerciseId: set.exerciseId,
      gymId: session.gymId,
      machineId: set.machineId,
    );
    if (weight == null) {
      leftOut = true;
      continue;
    }
    if (weight != set.weight) converted = true;
    final value = switch (metric) {
      GraphMetric.volume => volumeOf(weight: weight, reps: set.reps),
      GraphMetric.peakWeight => weight,
      // Seconds: a timed exercise's reps are the seconds held.
      GraphMetric.longestHold => set.reps,
      GraphMetric.best1rm || GraphMetric.record1rm => oneRmOf(
        weight: weight,
        reps: set.reps,
        rpe: set.rpe,
      ),
    };
    // A set with no 1RM or volume ([oneRmOf], [volumeOf]) does not count for
    // that metric; peak weight still counts it.
    if (value == null) {
      noEstimate = true;
      continue;
    }
    count++;
    total += value;
    // Of equally heavy sets, the one with the most reps tells most.
    if (best == null ||
        value > best ||
        (value == best && set.reps > top!.reps)) {
      best = value;
      top = GraphSet(weight: set.weight, reps: set.reps);
    }
  }
  return (
    value: count == 0
        ? null
        : metric == GraphMetric.volume
        ? (value: total, sets: count, set: null)
        : (value: best!, sets: count, set: top),
    leftOut: leftOut,
    noEstimate: noEstimate,
    converted: converted,
  );
}

List<GraphBucket> _buckets(
  List<GraphSession> sessions,
  List<DateTime> unmeasured,
  DateTime from,
  DateTime now,
  GraphPeriod period,
) {
  final current = graphPeriodStart(now, period);
  final buckets = <GraphBucket>[];
  var i = 0;
  for (
    var start = from;
    !start.isAfter(current);
    start = _nextPeriod(start, period)
  ) {
    final end = _nextPeriod(start, period);
    var value = 0.0;
    var count = 0;
    while (i < sessions.length && sessions[i].date.isBefore(end)) {
      value += sessions[i].value;
      count++;
      i++;
    }
    count += unmeasured
        .where((date) => !date.isBefore(start) && date.isBefore(end))
        .length;
    buckets.add(
      GraphBucket(
        start: start,
        value: value,
        sessions: count,
        isCurrent: start == current,
      ),
    );
  }
  return buckets;
}
