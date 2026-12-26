import 'dart:math' as math;

import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';

/// [before] eased to [percent] percent: each weight scaled down and rounded
/// to a loadable weight in [unit] ([roundToLoad]: 2.5 kg, or 5 lb). An
/// assisted (negative) weight is help, so it scales up instead. Reps and
/// everything else are unchanged, and the copy carries [percent] as its
/// carry-over, so a screen can say "from your last block at 80%" instead of
/// a date. The sets are copies: the originals may be Isar objects in use.
PreviousPerformance carriedOver(
  PreviousPerformance before,
  int percent, {
  required WeightUnit unit,
}) {
  final factor = percent / 100;
  return PreviousPerformance(
    date: before.date,
    gymId: before.gymId,
    carryOverPercent: percent,
    sets: [
      for (final set in before.sets)
        WorkoutSet(
          exerciseId: set.exerciseId,
          weight: _eased(set.weight, factor, unit),
          reps: set.reps,
          type: set.type,
          order: set.order,
          rpe: set.rpe,
          note: set.note,
          noteNextTime: set.noteNextTime,
        ),
    ],
  );
}

double _eased(double weight, double factor, WeightUnit unit) {
  if (weight >= 0 || factor <= 0) return roundToLoad(weight * factor, unit);
  // Rounding to the nearest load must not take help away.
  return math.min(weight, roundToLoad(weight / factor, unit));
}

/// Whether coming back after the latest workout should prompt for a new
/// block: [now] is at least 42 days past [lastWorkout], the gap is not
/// already inside the current block (its start, [blockStart], is not after
/// that workout) and the prompt was not dismissed for this gap
/// ([dismissedAt] is not after that workout).
bool suggestsNewBlock({
  DateTime? lastWorkout,
  DateTime? blockStart,
  DateTime? dismissedAt,
  required DateTime now,
}) {
  if (lastWorkout == null) return false;
  if (now.difference(lastWorkout) < const Duration(days: 42)) return false;
  if (blockStart != null && blockStart.isAfter(lastWorkout)) return false;
  if (dismissedAt != null && dismissedAt.isAfter(lastWorkout)) return false;
  return true;
}

/// The 1-based week of [now] counted from [start]: the first 7 days are
/// week 1. A [now] before [start] also reads as week 1.
int weeksIntoBlock(DateTime start, DateTime now) {
  final days = now.difference(start).inDays;
  if (days < 0) return 1;
  return days ~/ 7 + 1;
}

/// The earliest moment a new block may start: the current block's start (a
/// block can be backdated, never before the one already running), or null
/// when there is no current block. [now] defaults to the real now, so the
/// current block is the one in force then.
DateTime? earliestBlockStart(List<TrainingBlock> blocks, {DateTime? now}) =>
    currentBlockOf(blocks, now ?? DateTime.now())?.start;
