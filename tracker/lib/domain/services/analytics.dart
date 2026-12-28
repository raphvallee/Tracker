library;

import 'dart:math' as math;

import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// [sessions] without the sets of [timed] exercises (`Exercise.timed`),
/// whose reps are seconds: for what sums or compares every exercise's
/// weight × reps. Sessions with nothing else left are dropped.
List<WorkoutSession> withoutTimedSets(
  List<WorkoutSession> sessions,
  Set<int> timed,
) => timed.isEmpty
    ? sessions
    : sessionsWithSets(sessions, (_, set) => !timed.contains(set.exerciseId));

/// [sessions] with only the sets that [keeps]. Those with nothing left are
/// dropped.
List<WorkoutSession> sessionsWithSets(
  List<WorkoutSession> sessions,
  bool Function(WorkoutSession session, WorkoutSet set) keeps,
) => [
  for (final session in sessions)
    if (session.sets.any((set) => keeps(session, set)))
      session.sets.every((set) => keeps(session, set))
          ? session
          : (WorkoutSession(
              title: session.title,
              startTime: session.startTime,
              endTime: session.endTime,
              gymId: session.gymId,
              sets: [
                for (final set in session.sets)
                  if (keeps(session, set)) set,
              ],
              splitId: session.splitId,
              splitDayId: session.splitDayId,
            )..id = session.id),
];

/// Wathen (1994): [weight] lifted [reps] times to failure as an estimated
/// 1RM. It follows tested maxima closer than Epley at 2 to 5 reps (Epley
/// reads 1 to 2% high there) and stays smooth past 10. Between 1 and 2 reps
/// it blends from the weight itself, so a single at RPE 10 is its weight.
double wathen1rm({required double weight, required double reps}) {
  if (reps <= 1) return weight;
  double share(double r) => (48.8 + 53.8 * math.exp(-0.075 * r)) / 100;
  if (reps < 2) {
    final atTwo = weight / share(2);
    return weight + (atTwo - weight) * (reps - 1);
  }
  return weight / share(reps);
}

/// Reps in reserve count up to this many: a set rated easier than RPE 6 is
/// too far from failure for its rating to say much.
const double maxRepsInReserve = 4;

/// [reps] plus the reps a set rated [rpe] had left in reserve (10 minus it,
/// at most [maxRepsInReserve]): 8 reps at RPE 7 count as 11. A set without
/// a rating counts its reps.
double effectiveRepsOf(double reps, double? rpe) => rpe == null
    ? reps
    : reps + math.min(maxRepsInReserve, math.max(0.0, 10 - rpe));

/// Sets above this many effective reps say too little about a 1RM: the
/// published formulas disagree by 25% at 15, rating accuracy falls as reps
/// rise and loads drop, and validation studies support linear prediction only
/// through about 15 valid reps. Such a set is left out of a 1RM, never
/// shortened. The evidence is in `docs/internals/08_one-rep-max.md`.
const double maxOneRmReps = 15;

/// [weight] lifted [reps] times, rated [rpe], as an estimated 1RM
/// ([wathen1rm]), or null when the set says too little: above [maxOneRmReps]
/// effective reps, or without a weight. A rated set counts the reps it had
/// left ([effectiveRepsOf]), so going easier reads as no heavier.
///
/// An assisted (negative) weight is help, and one rep takes less of it than
/// many: the help shrinks by the same curve a weight grows by, so -30 for 10
/// reps reads about -22. It stays below zero, as whether someone needs no help
/// at all depends on the body weight, which the app does not know. Why that is
/// a careful guess is in `docs/internals/08_one-rep-max.md`.
double? oneRmOf({required double weight, required double reps, double? rpe}) {
  final effective = effectiveRepsOf(reps, rpe);
  if (weight == 0 || effective > maxOneRmReps) return null;
  return weight < 0
      ? weight / wathen1rm(weight: 1, reps: effective)
      : wathen1rm(weight: weight, reps: effective);
}

/// The exercises only ever done with help: a working set with an assisted
/// (negative) weight, and none with a weight above zero. They have no volume,
/// so they are shown without it.
Set<int> assistedExercisesIn(Iterable<WorkoutSession> sessions) {
  final assisted = <int>{};
  final weighted = <int>{};
  for (final session in sessions) {
    for (final set in session.sets) {
      if (set.isWarmup || set.weight == 0) continue;
      (set.weight < 0 ? assisted : weighted).add(set.exerciseId);
    }
  }
  return assisted.difference(weighted);
}

/// Kilograms a set lifted, or null for an assisted (negative) [weight]: what
/// was lifted then depends on the body weight, which the app does not know,
/// so the set adds nothing to any volume.
double? volumeOf({required double weight, required double reps}) =>
    weight < 0 ? null : weight * reps;

class ProgressionPoint {
  const ProgressionPoint({required this.date, required this.value});

  final DateTime date;
  final double value;
}

class ExerciseSummary {
  const ExerciseSummary({
    required this.best1rm,
    required this.peakVolume,
    required this.sessionCount,
  });

  /// Null when no set can give an estimate.
  final double? best1rm;
  final Volume peakVolume;
  final int sessionCount;
}

class AnalyticsSnapshot {
  AnalyticsSnapshot({
    required List<ProgressionPoint> best1rm,
    required List<ProgressionPoint> peakWeight,
    required List<ProgressionPoint> volume,
    required this.summary,
    required this.exerciseId,
    required this.revision,
  }) : best1rm = List.unmodifiable(best1rm),
       peakWeight = List.unmodifiable(peakWeight),
       volume = List.unmodifiable(volume);

  final int? exerciseId;
  final Object? revision;
  final List<ProgressionPoint> best1rm;
  final List<ProgressionPoint> peakWeight;
  final List<ProgressionPoint> volume;
  final ExerciseSummary summary;
}

class AnalyticsService {
  final Map<_AnalyticsKey, AnalyticsSnapshot> _cache = {};

  AnalyticsSnapshot _computeSnapshot({
    required List<WorkoutSession> sessions,
    required HomeWeights weights,
    required int? exerciseId,
    required Object? revision,
  }) {
    final best1rm = <ProgressionPoint>[];
    final peakWeight = <ProgressionPoint>[];
    final volume = <ProgressionPoint>[];
    double? best;
    var peakVolume = 0.0;
    var sessionCount = 0;

    for (final session in sessions) {
      var sessionBest = double.negativeInfinity;
      var sessionVolume = 0.0;
      var selectedVolume = 0.0;
      var hasSelectedSets = false;
      var hasSelectedWeight = false;
      var selectedPeakWeight = double.negativeInfinity;
      var hasWorkingSets = false;
      var hasSelectedOneRm = false;

      for (final set in session.sets) {
        if (set.isWarmup) continue;
        final selected = exerciseId == null || set.exerciseId == exerciseId;
        // A workout counts as done even when its weights cannot be compared.
        if (selected) hasSelectedSets = true;
        final weight = weights.of(
          set.weight,
          exerciseId: set.exerciseId,
          gymId: session.gymId,
          machineId: set.machineId,
        );
        if (weight == null) continue;
        final lifted = volumeOf(weight: weight, reps: set.reps) ?? 0;
        sessionVolume += lifted;
        hasWorkingSets = true;
        if (!selected) continue;
        hasSelectedWeight = true;
        selectedVolume += lifted;
        if (weight > selectedPeakWeight) selectedPeakWeight = weight;
        final oneRm = oneRmOf(weight: weight, reps: set.reps, rpe: set.rpe);
        if (oneRm == null) continue;
        hasSelectedOneRm = true;
        if (oneRm > sessionBest) sessionBest = oneRm;
      }

      if (hasWorkingSets) {
        volume.add(
          ProgressionPoint(date: session.startTime, value: sessionVolume),
        );
      }
      if (!hasSelectedSets) continue;

      sessionCount++;
      if (hasSelectedOneRm) {
        best1rm.add(
          ProgressionPoint(date: session.startTime, value: sessionBest),
        );
        if (best == null || sessionBest > best) best = sessionBest;
      }
      if (hasSelectedWeight) {
        peakWeight.add(
          ProgressionPoint(date: session.startTime, value: selectedPeakWeight),
        );
      }
      if (selectedVolume > peakVolume) peakVolume = selectedVolume;
    }

    best1rm.sort((a, b) => a.date.compareTo(b.date));
    peakWeight.sort((a, b) => a.date.compareTo(b.date));
    volume.sort((a, b) => a.date.compareTo(b.date));
    return AnalyticsSnapshot(
      best1rm: best1rm,
      peakWeight: peakWeight,
      volume: volume,
      summary: ExerciseSummary(
        best1rm: best,
        peakVolume: Volume(peakVolume),
        sessionCount: sessionCount,
      ),
      exerciseId: exerciseId,
      revision: revision,
    );
  }

  AnalyticsSnapshot snapshot({
    required List<WorkoutSession> sessions,
    int? exerciseId,
    Object? revision,
    required HomeWeights weights,
  }) {
    final key = _AnalyticsKey(
      _fingerprint(sessions),
      weights.fingerprint,
      exerciseId,
      revision,
    );
    return _cache[key] ??= _computeSnapshot(
      sessions: sessions,
      weights: weights,
      exerciseId: exerciseId,
      revision: revision,
    );
  }

  void clear() => _cache.clear();

  int get cacheSize => _cache.length;

  AnalyticsSnapshot compute({
    required List<WorkoutSession> sessions,
    int? exerciseId,
    Object? revision,
    required HomeWeights weights,
  }) => snapshot(
    sessions: sessions,
    exerciseId: exerciseId,
    revision: revision,
    weights: weights,
  );
}

class _AnalyticsKey {
  const _AnalyticsKey(
    this.sessions,
    this.weights,
    this.exerciseId,
    this.revision,
  );

  final int sessions;
  final int weights;
  final int? exerciseId;
  final Object? revision;

  @override
  int get hashCode => Object.hash(sessions, weights, exerciseId, revision);

  @override
  bool operator ==(Object other) =>
      other is _AnalyticsKey &&
      sessions == other.sessions &&
      weights == other.weights &&
      exerciseId == other.exerciseId &&
      revision == other.revision;
}

int _fingerprint(List<WorkoutSession> sessions) {
  var hash = 17;
  for (final s in sessions) {
    hash = Object.hash(
      hash,
      s.id,
      s.title,
      s.startTime.microsecondsSinceEpoch,
      s.endTime?.microsecondsSinceEpoch,
      s.gymId,
    );
    for (final set in s.sets) {
      hash = Object.hash(
        hash,
        set.exerciseId,
        set.weight,
        set.reps,
        set.type.index,
        set.machineId,
        set.rpe,
      );
    }
  }
  return hash;
}
