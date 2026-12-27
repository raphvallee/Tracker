import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// Works every machine's and cable's factors out again from all sessions
/// (see [measureMachines]). Runs when a workout is saved, edited or deleted,
/// when a machine is added, and when the primary gym changes: a workout on
/// the baseline moves the trend every other machine is measured against.
/// [effectiveReps] is the setting of that name: rated sets count their reps
/// in reserve too.
Future<void> refreshGymFactors(
  TrackerRepository repo, {
  DateTime? now,
  bool effectiveReps = false,
}) async {
  final (sessions, exercises, gyms) = await (
    repo.sessions.getAll(),
    repo.exercises.getAll(),
    repo.gyms.getAll(),
  ).wait;
  final homeId = homeGymOf(gyms)?.id;
  final measured = {
    for (final exercise in exercises)
      if (convertsAcrossGyms(exercise))
        exercise.id: measureMachines(
          exercise,
          sessions,
          homeGymId: homeId,
          now: now,
          effectiveReps: effectiveReps,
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
    final isBaseline = measured?.baseline == slot;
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
