import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/session_summary.dart';

/// The sets one exercise got in the last session that logged it.
class PreviousPerformance {
  const PreviousPerformance({
    required this.date,
    required this.sets,
    this.gymId,
    this.carryOverPercent,
  });

  final DateTime date;

  /// The gym it was done at; null for sessions logged without one.
  final int? gymId;

  /// Set when these sets are not real data but a previous block's last
  /// performance scaled for a new block (see `carriedOver` in
  /// training_blocks.dart): weights start at this percent of them. Null
  /// means the sets were really lifted as shown.
  final int? carryOverPercent;

  /// In logged order.
  final List<WorkoutSet> sets;

  /// Warm-ups logged before the first working set, as many as a plan's row may
  /// hold: each is a row of the next workout.
  int get leadingWarmups {
    var count = 0;
    for (final set in sets) {
      if (!set.isWarmup || count == maxRowSets) break;
      count++;
    }
    return count;
  }

  /// What "last time" means in one line (see [topSetOf]).
  WorkoutSet? topSet({required bool timed}) => topSetOf(sets, timed: timed);

  /// The sets at [places], in that order; a place it has no set at is
  /// skipped.
  PreviousPerformance inOrder(List<int> places) => PreviousPerformance(
    date: date,
    gymId: gymId,
    carryOverPercent: carryOverPercent,
    sets: [
      for (final place in places)
        if (place >= 0 && place < sets.length) sets[place],
    ],
  );

  /// The same sets with each weight passed through [weight]: how they read
  /// at another gym.
  PreviousPerformance withWeights(double Function(double kilograms) weight) =>
      PreviousPerformance(
        date: date,
        gymId: gymId,
        carryOverPercent: carryOverPercent,
        sets: [
          for (final set in sets)
            WorkoutSet(
              exerciseId: set.exerciseId,
              weight: weight(set.weight),
              reps: set.reps,
              type: set.type,
              order: set.order,
              rpe: set.rpe,
              note: set.note,
              noteNextTime: set.noteNextTime,
              loggedAt: set.loggedAt,
              restBeforeSeconds: set.restBeforeSeconds,
              machineId: set.machineId,
            ),
        ],
      );

  /// The machine of [exercise] these sets started on.
  MachineSlot slotOf(Exercise exercise) => machineSlotOf(
    exercise,
    machineId: sets.firstOrNull?.machineId,
    gymId: gymId,
  );

  /// The sets done on a machine of [exercise] that [keeps]; null without
  /// any.
  PreviousPerformance? only(
    Exercise exercise,
    bool Function(MachineSlot slot) keeps,
  ) {
    final kept = [
      for (final set in sets)
        if (keeps(
          machineSlotOf(exercise, machineId: set.machineId, gymId: gymId),
        ))
          set,
    ];
    return kept.isEmpty
        ? null
        : PreviousPerformance(
            date: date,
            gymId: gymId,
            carryOverPercent: carryOverPercent,
            sets: kept,
          );
  }

  /// The sets of one machine only: [slot]'s when there are any, else those
  /// of the one it started on. Their weights then convert as one.
  PreviousPerformance on(Exercise exercise, MachineSlot slot) {
    if (exercise.machines.isEmpty) return this;
    final first = slotOf(exercise);
    return only(exercise, (other) => other == slot) ??
        only(exercise, (other) => other == first) ??
        this;
  }
}

/// The notes of [last]'s sets kept for this time, by the row they show on.
/// [order] says which of last time's sets each of the [rows] stands beside
/// (null: as they were done). A set without a row this time shows its note
/// on the last one, so none is missed.
List<String?> notesForRows(
  List<WorkoutSet> last, {
  required int rows,
  List<int>? order,
}) {
  final notes = List<List<String>>.generate(rows, (_) => []);
  if (rows == 0) return const [];
  for (final (place, set) in last.indexed) {
    final note = set.setNote;
    if (note == null || !note.nextTime) continue;
    final row = order == null ? place : order.indexOf(place);
    notes[row < 0 || row >= rows ? rows - 1 : row].add(note.text);
  }
  return [for (final row in notes) row.isEmpty ? null : row.join('\n')];
}

/// How far today's sets landed from the weights last time's suggested: the
/// latest logged working set ([logged], by row) over last time's set at its
/// row ([last]), when that was a working set too. 1 when none compares. The
/// pending rows carry it, so a first set heavier than the guess for this gym
/// brings the rest along. With [effectiveReps], a set rated very easy or
/// very hard moves them too (see [_effortCorrection]).
double loggedCorrection(
  List<({double weight, double reps, double? rpe, bool warmup})> logged,
  List<WorkoutSet> last, {
  bool effectiveReps = false,
}) {
  for (var i = math.min(logged.length, last.length) - 1; i >= 0; i--) {
    final now = logged[i];
    final then = last[i];
    if (now.warmup || then.isWarmup) continue;
    if (now.weight <= 0 || then.weight <= 0) return 1;
    final effort = effectiveReps
        ? _effortCorrection(now.reps, now.rpe, then.rpe)
        : 1.0;
    return now.weight / then.weight * effort;
  }
  return 1;
}

/// The weight the pending working rows continue with: the latest logged
/// working set's ([logged], by row), once it is not what last time's set at
/// its row ([last]) weighed. Null while today goes as last time did, so a
/// ramp logged as planned keeps its next step.
double? carriedWeight(
  List<({double weight, bool warmup})> logged,
  List<WorkoutSet> last,
) {
  for (var i = logged.length - 1; i >= 0; i--) {
    final now = logged[i];
    if (now.warmup) continue;
    final then = i < last.length && !last[i].isWarmup ? last[i] : null;
    // A prefilled weight comes back rounded from the unit it is shown in.
    return then != null && (now.weight - then.weight).abs() < 0.01
        ? null
        : now.weight;
  }
  return null;
}

/// Ratings at or past these say the weight was off, not a usual day.
const double _easyRpe = 6;
const double _hardRpe = 10;

/// How much more the next sets can take after a set of [reps] rated [rpe],
/// against last time's rating ([expected]), both read as effective reps
/// ([effectiveRepsOf]): RPE 6 where 8 was expected makes 10 reps count as
/// 14 against 12, so about 5% more. A set without a rating counts its reps
/// as done, none in reserve. 1 unless the set was rated very easy or very
/// hard: a rating in between is a usual day.
double _effortCorrection(double reps, double? rpe, double? expected) {
  if (rpe == null || (rpe > _easyRpe && rpe < _hardRpe)) return 1;
  double capacity(double? rating) =>
      wathen1rm(weight: 1, reps: effectiveRepsOf(reps, rating));
  return capacity(rpe) / capacity(expected);
}

/// Placeholder values for a set row that is not logged yet.
class SetGhost {
  const SetGhost({this.weight, this.reps, this.warmup = false});

  /// Kilograms.
  final double? weight;
  final double? reps;
  final bool warmup;

  static const none = SetGhost();
}

/// Rows before the first planned one: last session's opening warm-ups, when
/// a plan with no warm-ups of its own is prefilled from it ([previous]).
int leadingWarmupRows(
  List<PlannedSet> planned,
  PreviousPerformance? previous,
) => planned.isEmpty || planned.any((set) => set.isWarmup)
    ? 0
    : previous?.leadingWarmups ?? 0;

/// The planned set the row at [index] stands for, after [lead] rows that
/// stand for none (see [leadingWarmupRows]).
PlannedSet? plannedForRow(int index, List<PlannedSet> planned, {int lead = 0}) {
  final at = index - lead;
  return at >= 0 && at < planned.length ? planned[at] : null;
}

/// The placeholder for the row at [index] (its position among the
/// exercise's rows): last session's set at that position, else the plan's
/// target reps (a range uses its lower end) with the weight of the row above
/// ([previousWeight]), else the row above's reps. A planned set decides the
/// row's type; else last session's set does.
SetGhost ghostForRow({
  required int index,
  PreviousPerformance? previous,
  List<PlannedSet> planned = const [],
  int lead = 0,
  double? previousWeight,
  double? previousReps,
}) {
  final sets = previous?.sets ?? const <WorkoutSet>[];
  final target = plannedForRow(index, planned, lead: lead);
  if (index >= 0 && index < sets.length) {
    final set = sets[index];
    return SetGhost(
      weight: set.weight,
      reps: set.reps,
      warmup: target?.isWarmup ?? set.isWarmup,
    );
  }
  return SetGhost(
    weight: previousWeight,
    reps: target != null ? target.minReps.toDouble() : previousReps,
    warmup: target?.isWarmup ?? false,
  );
}
