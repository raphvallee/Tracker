import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/exercise_library.dart';

/// How many of the latest workouts decide which exercises come first.
const movementPickWindow = 15;

/// The exercises of [library] that fit [pattern], but for the ones the gym
/// does not have ([unavailable]), in the order of [_mostDone].
List<Exercise> movementPicks(
  MovementPattern pattern, {
  required List<Exercise> library,
  required List<WorkoutSession> recent,
  Map<int, DateTime> lastDone = const {},
  Set<int> unavailable = const {},
}) => _mostDone(
  library.where(
    (e) => e.movementPatterns.contains(pattern) && !unavailable.contains(e.id),
  ),
  recent: recent,
  lastDone: lastDone,
);

/// The exercises of [library] that can stand in for [exercise]: the ones
/// that share a movement with it, but for the ones the gym does not have
/// ([unavailable]), in the order of [_mostDone].
List<Exercise> swapPicks(
  Exercise exercise, {
  required List<Exercise> library,
  required List<WorkoutSession> recent,
  Map<int, DateTime> lastDone = const {},
  Set<int> unavailable = const {},
}) => _mostDone(
  library.where(
    (e) =>
        e.id != exercise.id &&
        !unavailable.contains(e.id) &&
        e.movementPatterns.any(exercise.movementPatterns.contains),
  ),
  recent: recent,
  lastDone: lastDone,
);

/// [exercises], the ones done in the most of [recent] (the latest
/// [movementPickWindow] workouts) first. Equals go by [lastDone], the
/// latest first and the ones never done last, then A to Z.
List<Exercise> _mostDone(
  Iterable<Exercise> exercises, {
  required List<WorkoutSession> recent,
  required Map<int, DateTime> lastDone,
}) {
  final counts = <int, int>{};
  for (final session in recent) {
    for (final id in {for (final set in session.sets) set.exerciseId}) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  return exercises.toList()..sort((a, b) {
    final byCount = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
    if (byCount != 0) return byCount;
    final (doneA, doneB) = (lastDone[a.id], lastDone[b.id]);
    if (doneA != null && doneB != null) {
      final byDate = doneB.compareTo(doneA);
      if (byDate != 0) return byDate;
    } else if (doneA != null || doneB != null) {
      return doneA != null ? -1 : 1;
    }
    return compareNames(a.title, b.title);
  });
}
