import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// Works every gym's machine and cable factors out again from all sessions
/// (see [estimatedFactors]). Runs when a workout is saved, edited or deleted, and when
/// the primary gym changes: a workout at home moves the trend every other
/// gym is measured against. [effectiveReps] is the setting of that name:
/// rated sets count their reps in reserve too.
Future<void> refreshGymFactors(
  TrackerRepository repo, {
  DateTime? now,
  bool effectiveReps = false,
}) async {
  final (sessions, exercises) = await (
    repo.sessions.getAll(),
    repo.exercises.getAll(),
  ).wait;
  final machines = [
    for (final exercise in exercises)
      if (convertsAcrossGyms(exercise)) exercise.id,
  ];
  // The gyms are read in the write itself: a setup noted meanwhile is kept.
  await repo.gyms.updateAll((gyms) {
    Gym? home;
    for (final gym in gyms) {
      if (gym.isPrimary) home = gym;
    }
    if (home == null) return const [];
    return [
      for (final gym in gyms)
        if (!gym.isPrimary)
          gym
            ..perExerciseMultipliers = estimatedFactors(
              gym.id,
              sessions,
              homeGymId: home.id,
              exerciseIds: machines,
              now: now,
              effectiveReps: effectiveReps,
            ),
    ];
  });
}
