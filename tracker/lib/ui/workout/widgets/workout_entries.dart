import 'dart:math' as math;

import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/superset_order.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// One exercise of the running workout, as the overview lists it.
class WorkoutEntry {
  const WorkoutEntry({
    required this.exercise,
    required this.sets,
    this.listed = true,
  });

  final PlanExercise exercise;
  final List<ActiveSet> sets;

  /// False for sets logged without a card of their own (sessions saved
  /// before free workouts kept their exercises): they cannot be reordered.
  final bool listed;

  /// Planned working sets: planned warm-ups do not count.
  int get planned => exercise.sets.where((set) => !set.isWarmup).length;

  int get workingLogged => sets.where((set) => !set.isWarmup).length;

  bool get isDone => planned > 0 && workingLogged >= planned;

  /// Planned sets are still open. Without planned working sets that is until
  /// every planned warm-up is logged, or one set of an exercise with no plan.
  bool get hasWorkLeft =>
      planned > 0 ? !isDone : sets.length < math.max(1, exercise.sets.length);

  /// The round of its superset its next set is in.
  int get _nextRound => supersetRound(
    workingBefore: workingLogged,
    isWarmup:
        sets.length < exercise.sets.length &&
        exercise.sets[sets.length].isWarmup,
  );

  /// How far along the exercise is, from 0 to 1.
  double get progress => planned > 0
      ? math.min(workingLogged, planned) / planned
      : math.min(1, sets.length / math.max(1, exercise.sets.length));
}

/// The running workout's exercises in card order.
List<WorkoutEntry> workoutEntries(WorkoutState state) {
  final grouped = state.setsByExercise;
  final listed = {for (final exercise in state.plan) exercise.exerciseId};
  return [
    for (final exercise in state.plan)
      WorkoutEntry(
        exercise: exercise,
        sets: grouped[exercise.exerciseId] ?? const [],
      ),
    for (final MapEntry(key: id, value: sets) in grouped.entries)
      if (!listed.contains(id))
        WorkoutEntry(
          exercise: PlanExercise(
            exerciseId: id,
            name: sets.first.exerciseName,
            order: state.plan.length,
          ),
          sets: sets,
          listed: false,
        ),
  ];
}

/// Working sets logged toward the plan, out of the plan's sets. Warm-ups
/// and sets beyond the plan do not move it.
({int done, int total}) plannedProgress(List<WorkoutEntry> entries) {
  var done = 0;
  var total = 0;
  for (final entry in entries) {
    if (entry.planned == 0) continue;
    total += entry.planned;
    done += math.min(entry.workingLogged, entry.planned);
  }
  return (done: done, total: total);
}

/// Logged [sets] counted as every page counts them (see [setCountsLabel]).
String loggedCountsLabel(List<ActiveSet> sets, {String joiner = ', '}) {
  final working = sets.where((set) => !set.isWarmup).length;
  return setCountsLabel(working, sets.length - working, joiner: joiner);
}

/// The supersets among [entries], and the exercises alone.
List<RowRun> entryRuns(List<WorkoutEntry> entries) =>
    rowRuns([for (final entry in entries) entry.exercise.supersetWithNext]);

/// The place of the exercise [run] goes on with: in a superset, the first
/// one that has done the fewest rounds. Null when all of it is done.
int? dueIn(List<WorkoutEntry> entries, RowRun run) {
  int? due;
  for (var i = run.start; i < run.end; i++) {
    if (!entries[i].hasWorkLeft) continue;
    if (due == null || entries[i]._nextRound < entries[due]._nextRound) due = i;
  }
  return due;
}

/// The exercise to move on to from the one at [index] and its superset: the
/// next one with work left, looking after it first, then before it. Null
/// when every other exercise is done.
WorkoutEntry? nextEntryAfter(List<WorkoutEntry> entries, int index) {
  final runs = entryRuns(entries);
  final from = runs.indexWhere((run) => run.contains(index));
  for (var step = 1; step < runs.length; step++) {
    final due = dueIn(entries, runs[(from + step) % runs.length]);
    if (due != null) return entries[due];
  }
  return null;
}
