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

  /// How far [set] is past [value], as a share of it.
  double _stepOf(WorkoutSet set) {
    final done = timed ? set.reps : set.weight;
    return value == 0 ? done : (done - value) / value.abs();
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

/// What one exercise has to beat in a workout: a best per machine it can be
/// done on there, as a set only ever compares with its own.
class ExerciseBests {
  const ExerciseBests._(this._byMachine, {required this.perMachine});

  /// One [best] for every set, whatever it was done on.
  ExerciseBests.all(PersonalBest best)
    : this._({null: best}, perMachine: false);

  final Map<int?, PersonalBest> _byMachine;
  final bool perMachine;

  /// What a set on [machineId] has to beat; null when nothing compares.
  PersonalBest? on(int? machineId) => _byMachine[perMachine ? machineId : null];

  /// The place in [sets] (one workout's, of this exercise) of its PR: the
  /// best working set that beats what its machine has to beat. Only one set
  /// holds it at a time, so a heavier one logged later takes it over. Between
  /// two machines the bigger step counts.
  int? recordIn(List<WorkoutSet> sets) {
    int? best;
    for (final (i, set) in sets.indexed) {
      final beaten = on(set.machineId);
      if (set.isWarmup ||
          beaten == null ||
          !beaten.isBeatenBy(weight: set.weight, reps: set.reps)) {
        continue;
      }
      if (best == null) {
        best = i;
        continue;
      }
      final than = sets[best];
      final other = on(than.machineId)!;
      final ahead = identical(beaten, other) || beaten == other
          ? beaten._ahead(set, than)
          : beaten._stepOf(set) > other._stepOf(than);
      if (ahead) best = i;
    }
    return best;
  }

  @override
  bool operator ==(Object other) =>
      other is ExerciseBests &&
      other.perMachine == perMachine &&
      other._byMachine.length == _byMachine.length &&
      _byMachine.entries.every((e) => other._byMachine[e.key] == e.value);

  @override
  int get hashCode => Object.hashAllUnordered(_byMachine.values);
}

/// A weight typed in pounds comes back a hair off: that is no PR.
const _dust = 0.005;

/// [exercise]'s bests over [sessions], as they read at gym [gymId]. Null when
/// it was never done, so a first time is no PR, and when it was only done on
/// machines whose weights say nothing about the one at [gymId].
ExerciseBests? personalBestsOf(
  Exercise exercise,
  Iterable<WorkoutSession> sessions, {
  required List<Gym> gyms,
  required int? gymId,
  required WeightUnit unit,
}) {
  final history = _BestBySlot(exercise, gyms: gyms, unit: unit);
  for (final session in sessions) {
    history.add(session.gymId, [
      for (final set in session.sets)
        if (set.exerciseId == exercise.id) set,
    ]);
  }
  return history.at(gymId, [
    null,
    for (final machine in exercise.machines) machine.id,
  ]);
}

/// One exercise's best on each machine, as logged there, and what they come
/// to on another one.
class _BestBySlot {
  _BestBySlot(this.exercise, {required this.gyms, required this.unit})
    : _converts = convertsAcrossGyms(exercise);

  final Exercise exercise;
  final List<Gym> gyms;
  final WeightUnit unit;
  final bool _converts;
  final _best = <MachineSlot, double>{};

  MachineSlot _slotOf(int? machineId, int? gymId) => _converts
      ? machineSlotOf(exercise, machineId: machineId, gymId: gymId)
      : (machineId: null, gymId: null);

  /// Counts [sets] of the exercise, done at gym [gymId]. Warm-ups never do.
  void add(int? gymId, Iterable<WorkoutSet> sets) {
    for (final set in sets) {
      if (set.isWarmup) continue;
      final value = exercise.timed ? set.reps : set.weight;
      final slot = _slotOf(set.machineId, gymId);
      final best = _best[slot];
      if (best == null || value > best) _best[slot] = value;
    }
  }

  /// The bests on each of [machineIds] at gym [gymId]; null when nothing
  /// compares with any.
  ExerciseBests? at(int? gymId, Iterable<int?> machineIds) {
    if (!_converts) {
      final best = _on(_slotOf(null, null));
      return best == null ? null : ExerciseBests.all(best);
    }
    final bests = {
      for (final id in machineIds.toSet()) id: ?_on(_slotOf(id, gymId)),
    };
    return bests.isEmpty ? null : ExerciseBests._(bests, perMachine: true);
  }

  PersonalBest? _on(MachineSlot to) {
    PersonalBest? best;
    for (final MapEntry(key: from, :value) in _best.entries) {
      final here = _converts
          ? machineLoad(gyms, exercise, value, unit, from: from, to: to)
          : value;
      if (here == null) continue;
      final converted =
          _converts &&
          from != to &&
          (from.machineId != null || from.gymId != null);
      // Among equals the one really lifted here counts.
      if (best == null ||
          here > best.value ||
          (here == best.value && best.converted && !converted)) {
        best = PersonalBest(here, timed: exercise.timed, converted: converted);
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
    required this.bests,
  });

  final int sessionId;

  /// When its workout started.
  final DateTime date;
  final WorkoutSet set;

  /// The best before that workout, as it read at its gym.
  final PersonalBest beaten;

  /// The bests before that workout on each machine it used, to find its PR
  /// again among sets edited since.
  final ExerciseBests bests;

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
        exercise.id: _BestBySlot(exercise, gyms: gyms, unit: unit),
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
        final bests = history.at(session.gymId, [
          for (final set in group.sets) set.machineId,
        ]);
        final place = bests?.recordIn(group.sets);
        final beaten = place == null
            ? null
            : bests?.on(group.sets[place].machineId);
        if (bests != null && beaten != null && place != null) {
          final record = PersonalRecord(
            sessionId: session.id,
            date: session.startTime,
            set: group.sets[place],
            beaten: beaten,
            bests: bests,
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
