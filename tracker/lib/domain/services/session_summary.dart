import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/analytics.dart';

/// One exercise of a past workout: its sets in the order they were logged.
class ExerciseSets {
  const ExerciseSets({required this.exerciseId, required this.sets});

  final int exerciseId;
  final List<WorkoutSet> sets;

  int get workingCount => sets.where((set) => !set.isWarmup).length;

  int get warmupCount => sets.length - workingCount;

  /// The set that stands for the exercise in one line (see [topSetOf]).
  WorkoutSet? get topSet => topSetOf(sets);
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

/// The heaviest working set, the one with more reps among equals; for a
/// [timed] exercise the longest hold, the heavier among equals. When only
/// warm-ups were logged, the top one of those. Null for no sets.
WorkoutSet? topSetOf(Iterable<WorkoutSet> sets, {bool timed = false}) {
  final beats = timed ? _longer : _heavier;
  WorkoutSet? top;
  WorkoutSet? topWarmup;
  for (final set in sets) {
    if (set.isWarmup) {
      if (beats(set, topWarmup)) topWarmup = set;
    } else if (beats(set, top)) {
      top = set;
    }
  }
  return top ?? topWarmup;
}

bool _heavier(WorkoutSet set, WorkoutSet? than) =>
    than == null ||
    set.weight > than.weight ||
    (set.weight == than.weight && set.reps > than.reps);

bool _longer(WorkoutSet set, WorkoutSet? than) =>
    than == null ||
    set.reps > than.reps ||
    (set.reps == than.reps && set.weight > than.weight);

/// Sets that count: warm-ups left out.
int workingSetCount(Iterable<WorkoutSet> sets) =>
    sets.where((set) => !set.isWarmup).length;

/// Kilograms lifted in working sets ([volumeOf]), warm-ups and the sets of
/// [timed] exercises (their reps are seconds) left out.
Volume workingVolumeOf(Iterable<WorkoutSet> sets, {required Set<int> timed}) =>
    Volume(
      sets
          .where((set) => !set.isWarmup && !timed.contains(set.exerciseId))
          .fold<double>(
            0,
            (sum, set) =>
                sum + (volumeOf(weight: set.weight, reps: set.reps) ?? 0),
          ),
    );

/// How long a workout took; null when unknown. One that ends the moment it
/// starts was imported without an end, and no time was measured.
Duration? sessionLength(DateTime start, DateTime? end) =>
    end == null || end == start ? null : end.difference(start);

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
       length = sessionLength(start, end);

  /// Warm-ups left out.
  final int workingSets;
  final Volume volume;

  /// See [sessionLength].
  final Duration? length;
}

/// The exercises of a workout in one line: "Bench press, Overhead press and
/// 3 more"; two or fewer are just listed.
String exercisePreview(List<String> names, {int shown = 2}) {
  if (names.isEmpty) return 'No sets logged';
  if (names.length <= shown) return names.join(', ');
  return '${names.take(shown).join(', ')} and ${names.length - shown} more';
}

/// Sets counted in one line: "4 sets, 2 warm-ups", working sets first and
/// warm-ups only when there are. [joiner] goes between the two.
String setCountsLabel(int working, int warmups, {String joiner = ', '}) {
  String count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';
  if (working == 0 && warmups > 0) return count(warmups, 'warm-up');
  final sets = count(working, 'set');
  return warmups == 0 ? sets : '$sets$joiner${count(warmups, 'warm-up')}';
}
