import 'package:isar_community/isar.dart';

import 'movement_pattern.dart';

part 'workout_split.g.dart';

@collection
class WorkoutSplit {
  WorkoutSplit({
    this.title = "Split",
    this.description = "",
    this.splitDays = const [],
    this.order = -1,
    this.lastDayId = 0,
  });

  Id id = Isar.autoIncrement;
  String title;
  String description;
  List<WorkoutSplitDay> splitDays;
  int order;

  /// The highest day id ever given here. A removed day's workouts still name
  /// it, so its id is never handed out again.
  int lastDayId;
}

extension WorkoutSplitX on WorkoutSplit {
  /// Gives each day without an id of its own the next free one. Every write of
  /// a split goes through this.
  void assignDayIds() {
    for (final day in splitDays) {
      if (day.id > lastDayId) lastDayId = day.id;
    }
    final taken = <int>{};
    for (final day in splitDays) {
      if (day.id <= 0 || !taken.add(day.id)) {
        day.id = ++lastDayId;
        taken.add(day.id);
      }
    }
  }
}

@embedded
class WorkoutSplitDay {
  WorkoutSplitDay({
    this.title = "Split Day",
    this.description = "",
    this.exercises = const [],
    this.order = -1,
    this.id = 0,
  });

  /// What a workout names the day it logged by: unique in its split, kept
  /// through renames and reordering; 0 until the split is written.
  int id;
  String title;
  String description;
  List<ExerciseItem> exercises;
  int order;
}

/// One row of a split day: a fixed exercise ([exerciseId]) or a movement
/// ([pattern]) whose exercise is chosen at each workout; never both.
/// Embedded, so ordered by [order] rather than an `Id`.
///
/// The planned sets live in [sets] (see [PlannedSet]); every row must carry
/// at least one set.
@embedded
class ExerciseItem {
  ExerciseItem({
    this.exerciseId,
    this.variantId,
    this.pattern,
    this.order = 0,
    this.restSeconds,
    this.supersetWithNext = false,
    this.sets = const [],
  });

  int? exerciseId;

  /// The exercise's variant to do it on; null for any.
  int? variantId;
  @Enumerated(EnumType.name)
  MovementPattern? pattern;
  int order;

  /// Its own rest in seconds; null (or 0, in old splits) for the default.
  int? restSeconds;

  /// Done as a superset with the next row: straight into it, without rest.
  /// The rest of a superset is its first row's.
  bool supersetWithNext;
  List<PlannedSet> sets;
}

@embedded
class PlannedSet {
  PlannedSet({
    this.order = 0,
    this.minReps = 0,
    this.maxReps,
    this.isWarmup = false,
    this.instructions,
  });

  int order;

  int minReps;

  int? maxReps;

  /// A warm-up, not counted among the exercise's working sets. Sets saved
  /// before warm-ups could be planned read as working sets.
  bool isWarmup;

  /// How to do the set ("Pause on your chest"), shown while it is done; null
  /// without any.
  String? instructions;
}

extension PlannedSetX on PlannedSet {
  bool get isRange => maxReps != null;

  String get repsLabel => maxReps == null ? '$minReps' : '$minReps-$maxReps';

  String get repsUnit => !isRange && minReps == 1 ? 'rep' : 'reps';
}

/// The most planned sets a merged row keeps as later rows give it theirs.
/// Below the plan limit for one row in plan_limits.dart, so merging
/// duplicates cannot swell a shared row without bound.
const maxMergedRowSets = 50;

/// A day's rows as a workout can follow them: it counts logged sets by
/// exercise, so a later row of the same exercise gives its sets to the first,
/// up to [maxMergedRowSets], and its own rest when the first has none. A merged row
/// without sets counts as the one [emptySet] it is followed with.
/// A row [keeps] rejects is dropped. A superset ends where a dropped last row
/// of it was. [rows] stay untouched.
List<ExerciseItem> oneRowPerExercise(
  List<ExerciseItem> rows, {
  bool Function(ExerciseItem row)? keeps,
  PlannedSet? emptySet,
}) {
  List<PlannedSet> planned(ExerciseItem row) => row.sets.isNotEmpty
      ? row.sets
      : [emptySet ?? PlannedSet(minReps: 8, maxReps: 12)];
  final kept = <ExerciseItem>[];
  final byExercise = <int, ExerciseItem>{};
  for (final row in rows) {
    final id = row.exerciseId;
    final first = byExercise[id];
    if (first == null && (keeps?.call(row) ?? true)) {
      final copy = ExerciseItem(
        exerciseId: id,
        variantId: row.variantId,
        pattern: row.pattern,
        order: kept.length,
        restSeconds: row.restSeconds,
        supersetWithNext: row.supersetWithNext,
        sets: row.sets,
      );
      kept.add(copy);
      if (id != null) byExercise[id] = copy;
      continue;
    }
    if (first != null) {
      final own = planned(first);
      if ((first.restSeconds ?? 0) <= 0) first.restSeconds = row.restSeconds;
      first.sets = [
        for (final (i, set)
            in [...own, ...planned(row)]
                .take(
                  own.length > maxMergedRowSets ? own.length : maxMergedRowSets,
                )
                .indexed)
          PlannedSet(
            order: i,
            minReps: set.minReps,
            maxReps: set.maxReps,
            isWarmup: set.isWarmup,
            instructions: set.instructions,
          ),
      ];
    }
    if (!row.supersetWithNext && kept.isNotEmpty) {
      kept.last.supersetWithNext = false;
    }
  }
  return kept;
}

/// [rows] as copies without the ones [keeps] rejects, renumbered in
/// [ExerciseItem.order]. An exercise listed twice stays two rows. A superset
/// ends where a dropped last row of it was, so no kept row links past a
/// dropped one. [rows] stay untouched.
List<ExerciseItem> keptExerciseRows(
  List<ExerciseItem> rows, {
  bool Function(ExerciseItem row)? keeps,
}) {
  final kept = <ExerciseItem>[];
  for (final row in rows) {
    if (!(keeps?.call(row) ?? true)) {
      if (!row.supersetWithNext && kept.isNotEmpty) {
        kept.last.supersetWithNext = false;
      }
      continue;
    }
    kept.add(
      ExerciseItem(
        exerciseId: row.exerciseId,
        variantId: row.variantId,
        pattern: row.pattern,
        order: kept.length,
        restSeconds: row.restSeconds,
        supersetWithNext: row.supersetWithNext,
        sets: row.sets,
      ),
    );
  }
  return kept;
}

bool exercisePlanEquals(List<ExerciseItem> a, List<ExerciseItem> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].exerciseId != b[i].exerciseId) return false;
    if (a[i].variantId != b[i].variantId) return false;
    if (a[i].pattern != b[i].pattern) return false;
    if (a[i].supersetWithNext != b[i].supersetWithNext) return false;
    // Old splits save the default rest as 0.
    if ((a[i].restSeconds ?? 0) != (b[i].restSeconds ?? 0)) return false;
    if (a[i].sets.length != b[i].sets.length) return false;
    for (var j = 0; j < a[i].sets.length; j++) {
      // A range of one rep count is that count, as a backup is read.
      int? max(PlannedSet set) =>
          set.maxReps == set.minReps ? null : set.maxReps;
      if (a[i].sets[j].minReps != b[i].sets[j].minReps ||
          max(a[i].sets[j]) != max(b[i].sets[j]) ||
          a[i].sets[j].isWarmup != b[i].sets[j].isWarmup ||
          (a[i].sets[j].instructions ?? '') !=
              (b[i].sets[j].instructions ?? '')) {
        return false;
      }
    }
  }
  return true;
}

bool splitDayPlanEquals(WorkoutSplitDay a, WorkoutSplitDay b) =>
    a.title == b.title &&
    a.description == b.description &&
    exercisePlanEquals(a.exercises, b.exercises);
