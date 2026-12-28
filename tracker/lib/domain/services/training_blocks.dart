import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';

/// [before] eased to [percent] percent: each weight scaled down and rounded
/// to a loadable weight in [unit] ([roundToLoad]: 2.5 kg, or 5 lb). An
/// assisted (negative) weight is help and stays as it was: without the body
/// weight, any other amount of help is a guess. Reps and everything else are
/// unchanged.
///
/// The copy carries [percent] as its carry-over, so a screen can say "from
/// your last block at 80%" instead of a date. It carries none when the sets
/// are assisted and no weight was scaled. The sets are copies: the originals
/// may be Isar objects in use.
PreviousPerformance carriedOver(
  PreviousPerformance before,
  int percent, {
  required WeightUnit unit,
}) {
  final factor = percent / 100;
  final unscaled =
      before.sets.any((set) => set.weight < 0) &&
      !before.sets.any((set) => set.weight > 0);
  return PreviousPerformance(
    date: before.date,
    gymId: before.gymId,
    carryOverPercent: unscaled ? null : percent,
    sets: [
      for (final set in before.sets)
        WorkoutSet(
          exerciseId: set.exerciseId,
          weight: set.weight < 0
              ? set.weight
              : roundToLoad(set.weight * factor, unit),
          reps: set.reps,
          type: set.type,
          order: set.order,
          rpe: set.rpe,
          note: set.note,
          noteNextTime: set.noteNextTime,
          machineId: set.machineId,
        ),
    ],
  );
}

/// Whether coming back after the latest workout should prompt for a new
/// block: [now] is at least 42 calendar days past [lastWorkout], the gap is
/// not already inside the current block (its start, [blockStart], is not
/// after that workout) and the prompt was not dismissed for this gap
/// ([dismissedAt] is not after that workout).
bool suggestsNewBlock({
  DateTime? lastWorkout,
  DateTime? blockStart,
  DateTime? dismissedAt,
  required DateTime now,
}) {
  if (lastWorkout == null) return false;
  if (calendarDaysBetween(lastWorkout, now) < 42) return false;
  if (blockStart != null && blockStart.isAfter(lastWorkout)) return false;
  if (dismissedAt != null && dismissedAt.isAfter(lastWorkout)) return false;
  return true;
}

/// The 1-based week of [now] counted from [start]: the first 7 calendar
/// days are week 1. A [now] before [start] also reads as week 1.
int weeksIntoBlock(DateTime start, DateTime now) {
  final days = calendarDaysBetween(start, now);
  if (days < 0) return 1;
  return days ~/ 7 + 1;
}

/// The earliest moment a new block may start: the current block's start (a
/// block can be backdated, never before the one already running), or null
/// when there is no current block. [now] defaults to the real now, so the
/// current block is the one in force then.
DateTime? earliestBlockStart(List<TrainingBlock> blocks, {DateTime? now}) =>
    currentBlockOf(blocks, now ?? DateTime.now())?.start;
