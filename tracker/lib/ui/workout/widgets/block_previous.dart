import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/repositories/workout_session_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// The current training block in force in [context], or null when there is
/// none or no [SettingsCubit] is provided (as in tests without settings).
///
/// With [listen] the caller rebuilds when the current block changes, so a
/// widget that caches block-scoped reads reloads instead of going stale.
TrainingBlock? currentBlockIn(BuildContext context, {bool listen = false}) {
  try {
    return listen
        ? context.select<SettingsCubit, TrainingBlock?>(
            (cubit) => cubit.state.currentBlock,
          )
        : context.read<SettingsCubit>().state.currentBlock;
  } on ProviderNotFoundException {
    return null;
  }
}

/// [exerciseId]'s previous performance inside the current training block.
///
/// In-block data wins. Without any, a block with a carry-over percent falls
/// back to the last performance before the block, scaled by
/// [carriedOver] (its gym is kept, so a machine at another gym still
/// converts). A blank block, or no block at all, reads as it always did:
/// blank gives null, no block gives everything.
///
/// With [on], an exercise and which of its machines count, sets on the
/// others are passed over.
Future<PreviousPerformance?> blockPreviousPerformance(
  TrackerRepository repo,
  int exerciseId, {
  TrainingBlock? block,
  WeightUnit unit = WeightUnit.kilograms,
  (Exercise exercise, bool Function(MachineSlot slot) counts)? on,
}) async {
  Future<PreviousPerformance?> last(
    WorkoutSessionRepository sessions, {
    DateTime? before,
  }) => switch (on) {
    (final exercise, final counts) => sessions.getPreviousPerformanceWhere(
      exercise,
      counts,
      before: before,
    ),
    null when before != null => sessions.getPreviousPerformanceBefore(
      exerciseId,
      before,
    ),
    null => sessions.getPreviousPerformance(exerciseId),
  };
  if (block == null) return last(repo.sessions);
  final inside = await last(repo.sessions.since(block.start));
  if (inside != null) return inside;
  final percent = block.carryOverPercent;
  if (percent == null) return null;
  final before = await last(repo.sessions, before: block.start);
  return before == null ? null : carriedOver(before, percent, unit: unit);
}

/// What an exercise did last, for a workout at one gym: which machine its
/// next sets are on, the last time it was done at all, and the last time on
/// that very machine.
class LastTime {
  const LastTime({this.slot, this.machine, this.last, this.lastHere});

  /// Where the next sets are done; null for an exercise that is gone.
  final MachineSlot? slot;

  /// The machine at [slot], when it has a name.
  final ExerciseMachine? machine;
  final PreviousPerformance? last;

  /// Read only for an exercise with machines: what is shown when [last] was
  /// on one that says nothing about this one.
  final PreviousPerformance? lastHere;

  /// The sets to go by, as logged and as they read here, and how they were
  /// converted. Nothing is suggested from a machine that does not compare.
  ({
    PreviousPerformance? logged,
    PreviousPerformance? previous,
    GymConversion? conversion,
  })
  readAt(Exercise? exercise, List<Gym> gyms, WeightUnit unit) {
    final slot = this.slot;
    final last = this.last;
    if (exercise == null ||
        slot == null ||
        last == null ||
        !convertsAcrossGyms(exercise)) {
      return (logged: last, previous: last, conversion: null);
    }
    final from = last.slotOf(exercise);
    final comparable =
        machineWeight(gyms, exercise, 0, from: from, to: slot) != null;
    if (!comparable) {
      if (lastHere case final here?) {
        return (logged: here, previous: here, conversion: null);
      }
    }
    final conversion = gymConversionOf(
      exercise: exercise,
      gyms: gyms,
      from: from,
      to: slot,
    );
    return (
      logged: last,
      previous: !comparable
          ? null
          : conversion == null
          ? last
          : last.withWeights(
              (kilograms) => convertedLoad(conversion, kilograms, unit),
            ),
      conversion: conversion,
    );
  }
}

/// [kilograms] on the machine [conversion] comes from as kilograms on the
/// other, rounded to a load it makes. Unchanged when the factors match.
double convertedLoad(
  GymConversion conversion,
  double kilograms,
  WeightUnit unit,
) {
  final converted = conversion.convert(kilograms);
  return converted == kilograms ? kilograms : roundToLoad(converted, unit);
}

/// Reads the [LastTime] of [exerciseId] for a workout at [gymId], on its
/// machine [picked], else the variant [planned], else the one it was last
/// done on there. Which machine that was is a habit, whatever training block
/// it was in; the sets are the block's ([blockPreviousPerformance]).
///
/// Of an exercise with variants only the one it is done on counts. While
/// nobody said which that is, only what was done at this gym does.
Future<LastTime> lastTimeAt(
  TrackerRepository repo,
  int exerciseId, {
  required Exercise? exercise,
  required int? gymId,
  int? picked,
  int? planned,
  TrainingBlock? block,
  WeightUnit unit = WeightUnit.kilograms,
}) async {
  if (exercise == null) {
    return LastTime(
      last: await blockPreviousPerformance(
        repo,
        exerciseId,
        block: block,
        unit: unit,
      ),
    );
  }
  final here = machinesAt(exercise, gymId);
  final machine = here.isEmpty
      ? null
      : machineToUse(
          exercise,
          here,
          picked: picked,
          planned: planned,
          last: await repo.sessions.getLastMachine(exercise, gymId),
        );
  final variantId =
      machine?.variantId ??
      variantWanted(exercise, picked: picked, planned: planned);
  // A variant that has no machine here yet is not the one that stands for
  // this gym's earlier sets.
  final slot = machine == null && variantId != null
      ? (machineId: null, gymId: gymId)
      : machineSlotOf(exercise, machineId: machine?.id, gymId: gymId);
  final last = await blockPreviousPerformance(
    repo,
    exerciseId,
    block: block,
    unit: unit,
    on: exercise.variants.isEmpty || !convertsAcrossGyms(exercise)
        ? null
        : (
            exercise,
            variantId == null
                ? (other) => other == slot
                : (other) => variantOf(exercise, other)?.id == variantId,
          ),
  );
  if (last == null || exercise.machines.isEmpty) {
    return LastTime(slot: slot, machine: machine, last: last);
  }
  if (machine == null && variantId != null) {
    return LastTime(slot: slot, last: last);
  }
  final onSlot = last.on(exercise, slot);
  return LastTime(
    slot: slot,
    machine: machine,
    last: onSlot,
    lastHere: onSlot.slotOf(exercise) == slot
        ? null
        : await repo.sessions
              .since(block?.start)
              .getPreviousPerformanceWhere(exercise, (other) => other == slot),
  );
}

/// How a carried-over performance is named where a date or last time would
/// normally stand: "From your last block at 80%". Null for real data, which
/// keeps its usual label.
String? carryOverLabel(PreviousPerformance? previous) {
  final percent = previous?.carryOverPercent;
  return percent == null ? null : 'From your last block at $percent%';
}
