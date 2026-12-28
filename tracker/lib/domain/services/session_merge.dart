import 'dart:math' as math;

import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/split_merge.dart';

/// A set of the file that is not the same in the workout here.
class SetLine {
  const SetLine({
    required this.id,
    required this.exercise,
    required this.timed,
    required this.setName,
    required this.mine,
    required this.theirs,
    required this.after,
    required this.before,
    required this.takesTheirs,
  });

  /// Its place among the file's sets of the workout.
  final int id;
  final String exercise;
  final bool timed;

  /// "set 2", "warm-up".
  final String setName;

  /// The set here in its place; null when there is none.
  final WorkoutSet? mine;
  final WorkoutSet theirs;

  /// The sets here it goes between when there is none in its place.
  final WorkoutSet? after;
  final WorkoutSet? before;
  final bool takesTheirs;
}

/// Whether two sets say the same was done.
bool sameNumbers(WorkoutSet a, WorkoutSet b) =>
    a.weight == b.weight && a.reps == b.reps && a.type == b.type;

/// Where the file's version of a workout has other numbers than the one here
/// or a set it lacks, by exercise ([idOf] says which one it is here). What
/// only the one here has is no line: it stays.
///
/// A line takes the file's side when [sides] says so by its id, or without
/// that when [theirsUnlessChosen].
({List<SetLine> lines, int same}) compareSets(
  List<WorkoutSet> mine,
  List<WorkoutSet> theirs, {
  required int? Function(int exerciseId) idOf,
  required PlannedExercise Function(int exerciseId) exerciseOf,
  bool theirsUnlessChosen = false,
  Map<Object, bool> sides = const {},
}) {
  // Nearly every workout is the same on both sides, and there are thousands.
  if (mine.length == theirs.length) {
    var i = 0;
    while (i < mine.length &&
        idOf(theirs[i].exerciseId) == mine[i].exerciseId &&
        sameNumbers(mine[i], theirs[i])) {
      i++;
    }
    if (i == mine.length) return (lines: const [], same: i);
  }
  final myRows = <int, List<WorkoutSet>>{};
  for (final set in mine) {
    (myRows[set.exerciseId] ??= []).add(set);
  }
  final theirRows = <int, List<(int, WorkoutSet)>>{};
  for (final (i, set) in theirs.indexed) {
    // One the file does not hold cannot be compared.
    final id = idOf(set.exerciseId);
    if (id != null) (theirRows[id] ??= []).add((i, set));
  }
  final lines = <SetLine>[];
  var same = 0;
  for (final MapEntry(key: exerciseId, value: rows) in theirRows.entries) {
    final own = myRows[exerciseId] ?? const [];
    final others = [for (final (_, set) in rows) set];
    final matches = _aligned(own, others);
    final exercise = exerciseOf(exerciseId);
    WorkoutSet? nearest(Iterable<int?> places, int Function(int, int) of) {
      final here = places.nonNulls;
      return here.isEmpty ? null : own[here.reduce(of)];
    }

    for (final (k, (id, set)) in rows.indexed) {
      final match = matches[k] == null ? null : own[matches[k]!];
      if (match != null && sameNumbers(match, set)) {
        same++;
        continue;
      }
      lines.add(
        SetLine(
          id: id,
          exercise: exercise.name,
          timed: exercise.timed,
          setName: _setName(others, k),
          mine: match,
          theirs: set,
          after: nearest(matches.take(k), math.max),
          before: nearest(matches.skip(k + 1), math.min),
          takesTheirs: sides[id] ?? theirsUnlessChosen,
        ),
      );
    }
  }
  return (lines: lines..sort((a, b) => a.id.compareTo(b.id)), same: same);
}

/// The place in [mine] of each of [theirs]. The same ones go together first,
/// as many as keep their order, so that one set more or less does not make all
/// after it differ, then those that are the same out of order. What is left
/// between two of the first goes together in order, a warm-up never with a
/// working set.
List<int?> _aligned(List<WorkoutSet> mine, List<WorkoutSet> theirs) {
  // The longest run of equal sets from (i, j) on.
  final longest = [
    for (var i = 0; i <= mine.length; i++) List.filled(theirs.length + 1, 0),
  ];
  for (var i = mine.length - 1; i >= 0; i--) {
    for (var j = theirs.length - 1; j >= 0; j--) {
      longest[i][j] = sameNumbers(mine[i], theirs[j])
          ? longest[i + 1][j + 1] + 1
          : math.max(longest[i + 1][j], longest[i][j + 1]);
    }
  }
  final matches = List<int?>.filled(theirs.length, null);
  final left = {for (var i = 0; i < mine.length; i++) i};
  // Pairs what is left of mine from [i] and theirs from [j] on, up to the
  // ends.
  void pair(
    (int, int) from,
    (int, int) to,
    bool Function(WorkoutSet mine, WorkoutSet theirs) alike,
  ) {
    for (var j = from.$2; j < to.$2; j++) {
      if (matches[j] != null) continue;
      for (var i = from.$1; i < to.$1; i++) {
        if (!left.contains(i) || !alike(mine[i], theirs[j])) continue;
        matches[j] = i;
        left.remove(i);
        break;
      }
    }
  }

  final gaps = <((int, int), (int, int))>[];
  var (i, j) = (0, 0);
  var from = (0, 0);
  while (i < mine.length && j < theirs.length) {
    if (sameNumbers(mine[i], theirs[j]) &&
        longest[i][j] == longest[i + 1][j + 1] + 1) {
      gaps.add((from, (i, j)));
      left.remove(i);
      matches[j++] = i++;
      from = (i, j);
    } else if (longest[i + 1][j] >= longest[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  final end = (mine.length, theirs.length);
  gaps.add((from, end));
  pair((0, 0), end, sameNumbers);
  for (final (from, to) in gaps) {
    // The same set, marked as a warm-up on one side only.
    pair(from, to, (a, b) => a.weight == b.weight && a.reps == b.reps);
    pair(from, to, (a, b) => a.type == b.type);
  }
  return matches;
}

String _setName(List<WorkoutSet> sets, int index) {
  final warmup = sets[index].isWarmup;
  final number = sets
      .take(index + 1)
      .where((set) => set.isWarmup == warmup)
      .length;
  if (!warmup) return 'set $number';
  return sets.where((set) => set.isWarmup).length == 1
      ? 'warm-up'
      : 'warm-up $number';
}

/// The workout [mine] with the sets that [lines] take from the file, as
/// [setOf] stores them. A set in the place of one here takes its numbers and
/// keeps when it was logged; one that is missing here goes where it was among
/// those of its exercise.
WorkoutSession withSetsOf(
  WorkoutSession mine,
  List<SetLine> lines, {
  required WorkoutSet Function(WorkoutSet set) setOf,
}) {
  final sets = [...mine.sets];
  final changed = Map<WorkoutSet, WorkoutSet>.identity();
  // The last one that went after a set, or before one.
  final wentAfter = Map<WorkoutSet, WorkoutSet>.identity();
  final wentBefore = Map<WorkoutSet, WorkoutSet>.identity();
  int placeOf(WorkoutSet set) => sets.indexWhere((s) => identical(s, set));
  for (final line in lines) {
    if (!line.takesTheirs) continue;
    final taken = setOf(line.theirs);
    if (line.mine case final own?) {
      changed[own] = WorkoutSet(
        exerciseId: own.exerciseId,
        weight: taken.weight,
        reps: taken.reps,
        type: taken.type,
        rpe: taken.rpe,
        loggedAt: own.loggedAt,
        restBeforeSeconds: own.restBeforeSeconds,
        note: own.note,
        noteNextTime: own.noteNextTime,
        machineId: own.machineId,
      );
    } else if (line.after case final after?) {
      sets.insert(placeOf(wentAfter[after] ?? after) + 1, taken);
      wentAfter[after] = taken;
    } else if (line.before case final before?) {
      final last = wentBefore[before];
      sets.insert(last == null ? placeOf(before) : placeOf(last) + 1, taken);
      wentBefore[before] = taken;
    } else {
      final last = sets.lastIndexWhere((s) => s.exerciseId == taken.exerciseId);
      sets.insert(last < 0 ? sets.length : last + 1, taken);
    }
  }
  return WorkoutSession(
    title: mine.title,
    startTime: mine.startTime,
    endTime: mine.endTime,
    gymId: mine.gymId,
    splitId: mine.splitId,
    splitDayId: mine.splitDayId,
    sets: [
      for (final (i, set) in sets.indexed) _placed(changed[set] ?? set, i),
    ],
  )..id = mine.id;
}

WorkoutSet _placed(WorkoutSet set, int order) => WorkoutSet(
  exerciseId: set.exerciseId,
  weight: set.weight,
  reps: set.reps,
  type: set.type,
  order: order,
  rpe: set.rpe,
  loggedAt: set.loggedAt,
  restBeforeSeconds: set.restBeforeSeconds,
  note: set.note,
  noteNextTime: set.noteNextTime,
  machineId: set.machineId,
);
