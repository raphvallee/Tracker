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
    this.pattern,
    this.order = 0,
    this.restSeconds,
    this.supersetWithNext = false,
    this.sets = const [],
  });

  int? exerciseId;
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

/// The longest [PlannedSet.instructions].
const maxInstructionsLength = 300;

extension PlannedSetX on PlannedSet {
  bool get isRange => maxReps != null;

  String get repsLabel => maxReps == null ? '$minReps' : '$minReps-$maxReps';

  String get repsUnit => !isRange && minReps == 1 ? 'rep' : 'reps';
}

bool exercisePlanEquals(List<ExerciseItem> a, List<ExerciseItem> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].exerciseId != b[i].exerciseId) return false;
    if (a[i].pattern != b[i].pattern) return false;
    if (a[i].supersetWithNext != b[i].supersetWithNext) return false;
    if (a[i].sets.length != b[i].sets.length) return false;
    for (var j = 0; j < a[i].sets.length; j++) {
      if (a[i].sets[j].minReps != b[i].sets[j].minReps ||
          a[i].sets[j].maxReps != b[i].sets[j].maxReps ||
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
