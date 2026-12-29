import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

class _Turn {
  Future<void>? last;
  Future<void>? waiting;
}

final _turns = Expando<_Turn>();

/// Works every machine's and cable's factors out again from all sessions
/// (see [measureMachines]). Call it after anything that changes past workouts,
/// which exercises convert, which machines they have or which gym is home: a
/// workout on the baseline moves the trend every other machine is measured
/// against.
///
/// Runs take turns, so an older one never writes over a newer one. Those
/// asked for while one waits are that one.
Future<void> refreshGymFactors(TrackerRepository repo, {DateTime? now}) {
  final turn = _turns[repo] ??= _Turn();
  if (turn.waiting case final waiting?) return waiting;
  final before = turn.last;
  final Future<void> next;
  if (before == null) {
    next = _refresh(repo, now);
  } else {
    // How the one before ended is its caller's to handle.
    next = turn.waiting = before.then((_) {}, onError: (_) {}).then((_) {
      turn.waiting = null;
      return _refresh(repo, now);
    });
  }
  turn.last = next;
  next.whenComplete(() {
    if (identical(turn.last, next)) turn.last = null;
  }).ignore();
  return next;
}

Future<void> _refresh(TrackerRepository repo, DateTime? now) async {
  final (sessions, exercises, gyms) = await (
    repo.sessions.getAll(),
    repo.exercises.getAll(),
    repo.gyms.getAll(),
  ).wait;
  // The workouts of each exercise: reading all of them for every machine holds
  // the screen once there are thousands.
  final done = <int, List<WorkoutSession>>{};
  for (final session in sessions) {
    for (final id in {for (final set in session.sets) set.exerciseId}) {
      (done[id] ??= []).add(session);
    }
  }
  final homeId = homeGymOf(gyms)?.id;
  final measured = {
    for (final exercise in exercises)
      if (convertsAcrossGyms(exercise))
        exercise.id: measureMachines(
          exercise,
          done[exercise.id] ?? const [],
          homeGymId: homeId,
          now: now,
        ),
  };
  // Both are read in the writes themselves: a setup noted or a machine
  // renamed meanwhile is kept.
  await repo.exercises.updateAll(
    (exercises) => [
      for (final exercise in exercises)
        if (_setFactors(exercise, measured[exercise.id])) exercise,
    ],
  );
  await repo.gyms.updateAll((gyms) {
    if (!gyms.any((gym) => gym.isPrimary)) return const [];
    return [
      for (final gym in gyms)
        if (!gym.isPrimary)
          gym
            ..perExerciseMultipliers = [
              for (final MapEntry(key: id, value: factors) in measured.entries)
                if (factors.estimates[(machineId: null, gymId: gym.id)]
                    case final estimate?)
                  GymExerciseMultiplier(
                    exerciseId: id,
                    multiplier: estimate.factor,
                    samples: estimate.samples,
                    spread: estimate.spread,
                  ),
            ],
    ];
  });
}

/// Gives [exercise]'s machines what was [measured]; says whether any changed.
bool _setFactors(Exercise exercise, MachineFactors? measured) {
  var changed = false;
  for (final machine in exercise.machines) {
    final slot = (machineId: machine.id, gymId: null);
    final estimate = measured?.estimates[slot];
    final isBaseline = measured?.baselines.contains(slot) ?? false;
    if (machine.isBaseline == isBaseline &&
        machine.factor == estimate?.factor &&
        machine.samples == (estimate?.samples ?? 0) &&
        machine.spread == (estimate?.spread ?? 0)) {
      continue;
    }
    machine
      ..isBaseline = isBaseline
      ..factor = estimate?.factor
      ..samples = estimate?.samples ?? 0
      ..spread = estimate?.spread ?? 0;
    changed = true;
  }
  return changed;
}
