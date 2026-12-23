import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/session_summary.dart';

/// The most an exercise was ever done with before a workout: the
/// heaviest working set, or for a timed exercise the longest hold. A set
/// that beats it is a PR.
class PersonalBest {
  const PersonalBest(this.value, {this.timed = false, this.converted = false});

  /// Kilograms as they read at the workout's gym; seconds when [timed].
  final double value;

  /// Held for a time: the longest hold counts, whatever the weight.
  final bool timed;

  /// Carried over from another gym's machine, so about this much here.
  final bool converted;

  /// Whether [value] at this set is more than ever before. Equal is not.
  bool isBeatenBy({required double weight, required double reps}) =>
      (timed ? reps : weight) > value + _dust;

  /// The place in [sets] (one workout's, of this exercise) of its PR: the
  /// best working set when it beats this one. Only one set holds it at a
  /// time, so a heavier one logged later takes it over.
  int? recordIn(List<WorkoutSet> sets) {
    int? best;
    for (final (i, set) in sets.indexed) {
      if (set.isWarmup || !isBeatenBy(weight: set.weight, reps: set.reps)) {
        continue;
      }
      if (best == null || _ahead(set, sets[best])) best = i;
    }
    return best;
  }

  /// Among equals the other count decides, so the PR is the set the
  /// exercise is summed up by.
  bool _ahead(WorkoutSet set, WorkoutSet than) {
    final (a, b) = timed ? (set.reps, than.reps) : (set.weight, than.weight);
    if (a != b) return a > b;
    return timed ? set.weight > than.weight : set.reps > than.reps;
  }

  @override
  bool operator ==(Object other) =>
      other is PersonalBest &&
      other.value == value &&
      other.timed == timed &&
      other.converted == converted;

  @override
  int get hashCode => Object.hash(value, timed, converted);
}

/// A weight typed in pounds comes back a hair off: that is no PR.
const _dust = 0.005;

/// [exercise]'s best over [sessions], as it reads at gym [gymId]. Null when
/// it was never done, so a first time is no PR, and when it was only done on
/// machines whose weights say nothing about the one at [gymId].
PersonalBest? personalBestOf(
  Exercise exercise,
  Iterable<WorkoutSession> sessions, {
  required List<Gym> gyms,
  required int? gymId,
  required WeightUnit unit,
}) {
  final history = _BestByGym(exercise, gyms: gyms, unit: unit);
  for (final session in sessions) {
    history.add(session.gymId, [
      for (final set in session.sets)
        if (set.exerciseId == exercise.id) set,
    ]);
  }
  return history.at(gymId);
}

/// One exercise's best at each gym, as logged there, and what they come to
/// at another one.
class _BestByGym {
  _BestByGym(this.exercise, {required this.gyms, required this.unit})
    : _converts = convertsAcrossGyms(exercise);

  final Exercise exercise;
  final List<Gym> gyms;
  final WeightUnit unit;
  final bool _converts;
  final _best = <int?, double>{};
  final _conversions = <(int?, int?), GymConversion?>{};

  /// Counts [sets] of the exercise, done at gym [gymId]. Warm-ups never do.
  void add(int? gymId, Iterable<WorkoutSet> sets) {
    for (final set in sets) {
      if (set.isWarmup) continue;
      final value = exercise.timed ? set.reps : set.weight;
      final best = _best[gymId];
      if (best == null || value > best) _best[gymId] = value;
    }
  }

  PersonalBest? at(int? gymId) {
    PersonalBest? best;
    for (final MapEntry(key: from, :value) in _best.entries) {
      final conversion = _conversions.putIfAbsent(
        (from, gymId),
        () => gymConversionOf(
          converts: _converts,
          gyms: gyms,
          exerciseId: exercise.id,
          fromGymId: from,
          toGymId: gymId,
        ),
      );
      if (conversion != null && !conversion.isKnown) continue;
      final here = conversion == null
          ? value
          : roundToLoad(conversion.convert(value), unit);
      // Among equals the one really lifted here counts.
      if (best == null ||
          here > best.value ||
          (here == best.value && best.converted && conversion == null)) {
        best = PersonalBest(
          here,
          timed: exercise.timed,
          converted: conversion != null,
        );
      }
    }
    return best;
  }
}

/// A PR as it was set: the [set] of a past workout that beat everything
/// before it. It stays one after a later workout beats it.
class PersonalRecord {
  const PersonalRecord({
    required this.sessionId,
    required this.date,
    required this.set,
    required this.beaten,
  });

  final int sessionId;

  /// When its workout started.
  final DateTime date;
  final WorkoutSet set;

  /// The best before that workout, as it read at its gym.
  final PersonalBest beaten;

  /// How much more than [beaten]: kilograms, or seconds when timed.
  double get gain => (beaten.timed ? set.reps : set.weight) - beaten.value;
}

/// Every PR of every past workout.
class PersonalRecords {
  const PersonalRecords._(this._bySession, this._byExercise);

  /// One pass over [sessions], in any order, by the rules of the running
  /// workout: each is held against the workouts that started before it, and
  /// has at most one PR per exercise.
  factory PersonalRecords.of(
    Iterable<WorkoutSession> sessions, {
    required Iterable<Exercise> exercises,
    required List<Gym> gyms,
    required WeightUnit unit,
  }) {
    final histories = {
      for (final exercise in exercises)
        exercise.id: _BestByGym(exercise, gyms: gyms, unit: unit),
    };
    final bySession = <int, Map<int, PersonalRecord>>{};
    final byExercise = <int, List<PersonalRecord>>{};
    final sorted = [...sessions]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    // Workouts that started at the same moment do not count for each other.
    final waiting = <void Function()>[];
    DateTime? start;
    for (final session in sorted) {
      if (session.startTime != start) {
        for (final count in waiting) {
          count();
        }
        waiting.clear();
        start = session.startTime;
      }
      for (final group in groupByExercise(session.sets)) {
        final id = group.exerciseId;
        final history = histories[id];
        if (history == null) continue;
        final beaten = history.at(session.gymId);
        final place = beaten?.recordIn(group.sets);
        if (beaten != null && place != null) {
          final record = PersonalRecord(
            sessionId: session.id,
            date: session.startTime,
            set: group.sets[place],
            beaten: beaten,
          );
          (bySession[session.id] ??= {})[id] = record;
          (byExercise[id] ??= []).add(record);
        }
        waiting.add(() => history.add(session.gymId, group.sets));
      }
    }
    return PersonalRecords._(bySession, {
      for (final MapEntry(key: id, value: records) in byExercise.entries)
        id: records.reversed.toList(),
    });
  }

  static const none = PersonalRecords._({}, {});

  final Map<int, Map<int, PersonalRecord>> _bySession;
  final Map<int, List<PersonalRecord>> _byExercise;

  /// The PRs set in the workout with [sessionId], by exercise.
  Map<int, PersonalRecord> inSession(int sessionId) =>
      _bySession[sessionId] ?? const {};

  /// Every PR of [exerciseId], newest first.
  List<PersonalRecord> ofExercise(int exerciseId) =>
      _byExercise[exerciseId] ?? const [];
}
