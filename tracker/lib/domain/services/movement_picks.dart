import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_session.dart';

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

/// What replaces each exercise of a day its gym does not have, by the id
/// of the exercise replaced: the one [chosen] for it, else the first of its
/// [picks] (in order) that the day does not have yet. [plan] is the day's
/// exercises; no exercise is given twice, and one without a pick left is
/// not in the result.
Map<int, Exercise> suggestedSwaps({
  required List<int> plan,
  required Map<int, List<Exercise>> picks,
  Map<int, Exercise> chosen = const {},
}) {
  final used = {...plan};
  final swaps = <int, Exercise>{};
  for (final id in plan) {
    final own = chosen[id];
    if (picks.containsKey(id) && own != null && used.add(own.id)) {
      swaps[id] = own;
    }
  }
  for (final id in plan) {
    if (swaps.containsKey(id)) continue;
    for (final pick in picks[id] ?? const <Exercise>[]) {
      if (!used.add(pick.id)) continue;
      swaps[id] = pick;
      break;
    }
  }
  return swaps;
}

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
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
}
