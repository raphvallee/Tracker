import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

class _Turn {
  Future<void>? last;
  Future<void>? waiting;
}

final _turns = Expando<_Turn>();

/// Works every gym's machine and cable factors out again from all sessions
/// (see [estimatedFactors]). Call it after anything that changes past workouts,
/// which exercises convert or which gym is home: a workout at home moves the
/// trend every other gym is measured against.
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
            ),
    ];
  });
}
