import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_set.dart';

/// One exercise of a past workout: its sets in the order they were logged.
class ExerciseSets {
  const ExerciseSets({required this.exerciseId, required this.sets});

  final int exerciseId;
  final List<WorkoutSet> sets;

  int get workingCount => sets.where((set) => !set.isWarmup).length;

  int get warmupCount => sets.length - workingCount;

  /// The set that stands for the exercise in one line (see [topSetOf]).
  WorkoutSet? topSet({required bool timed}) => topSetOf(sets, timed: timed);
}

/// [sets] grouped under their exercise, in the order the exercises were
/// first logged. Each group keeps its sets in logged order.
List<ExerciseSets> groupByExercise(Iterable<WorkoutSet> sets) {
  final grouped = <int, List<WorkoutSet>>{};
  for (final set in sets) {
    (grouped[set.exerciseId] ??= <WorkoutSet>[]).add(set);
  }
  return [
    for (final MapEntry(key: id, value: sets) in grouped.entries)
      ExerciseSets(exerciseId: id, sets: sets),
  ];
}

/// The best working set (see [outranks]). When only warm-ups were logged, the
/// best of those. Null for no sets.
WorkoutSet? topSetOf(Iterable<WorkoutSet> sets, {required bool timed}) {
  WorkoutSet? top;
  WorkoutSet? topWarmup;
  for (final set in sets) {
    if (set.isWarmup) {
      if (outranks(set, topWarmup, timed: timed)) topWarmup = set;
    } else if (outranks(set, top, timed: timed)) {
      top = set;
    }
  }
  return top ?? topWarmup;
}

/// Whether [set] is the better one: heavier, with more reps among equals. A
/// [timed] one is held longer, with more weight among equals.
bool outranks(WorkoutSet set, WorkoutSet? than, {required bool timed}) {
  if (than == null) return true;
  final (a, b) = timed ? (set.reps, than.reps) : (set.weight, than.weight);
  final (c, d) = timed ? (set.weight, than.weight) : (set.reps, than.reps);
  return a > b || (a == b && c > d);
}

/// Sets that count: warm-ups left out.
int workingSetCount(Iterable<WorkoutSet> sets) =>
    sets.where((set) => !set.isWarmup).length;

/// Kilograms lifted in working sets: weight times reps, warm-ups and the
/// sets of [timed] exercises (their reps are seconds) left out.
Volume workingVolumeOf(Iterable<WorkoutSet> sets, {required Set<int> timed}) =>
    Volume(
      sets
          .where((set) => !set.isWarmup && !timed.contains(set.exerciseId))
          .fold<double>(0, (sum, set) => sum + set.weight * set.reps),
    );

/// What a workout comes down to, wherever it is summed up: the Feed, the past
/// workout and the sheet that finishes one.
class SessionFacts {
  /// [timed] holds which of the exercises are held for a time.
  SessionFacts({
    required Iterable<WorkoutSet> sets,
    required Set<int> timed,
    required DateTime start,
    required DateTime? end,
  }) : workingSets = workingSetCount(sets),
       volume = workingVolumeOf(sets, timed: timed),
       length = end?.difference(start);

  /// Warm-ups left out.
  final int workingSets;
  final Volume volume;

  /// Null while the workout has no end.
  final Duration? length;
}

/// The exercises of a workout in one line: "Bench press, Overhead press and
/// 3 more"; two or fewer are just listed.
String exercisePreview(List<String> names, {int shown = 2}) {
  if (names.isEmpty) return 'No sets logged';
  if (names.length <= shown) return names.join(', ');
  return '${names.take(shown).join(', ')} and ${names.length - shown} more';
}

/// An exercise's sets in one line: "4 sets, 2 warm-ups", working sets first
/// and warm-ups only when there are.
String setCountsLabel(int working, int warmups) {
  String count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';
  if (working == 0) return count(warmups, 'warm-up');
  final sets = count(working, 'set');
  return warmups == 0 ? sets : '$sets, ${count(warmups, 'warm-up')}';
}
