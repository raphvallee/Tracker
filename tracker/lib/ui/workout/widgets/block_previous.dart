import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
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

/// When the new-block prompt was last dismissed in [context], or null when
/// it never was or no [SettingsCubit] is provided. With [listen] the caller
/// rebuilds when it changes, so a prompt can leave at once on dismiss.
DateTime? blockPromptDismissedIn(BuildContext context, {bool listen = false}) {
  try {
    return listen
        ? context.select<SettingsCubit, DateTime?>(
            (cubit) => cubit.state.blockPromptDismissedAt,
          )
        : context.read<SettingsCubit>().state.blockPromptDismissedAt;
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
Future<PreviousPerformance?> blockPreviousPerformance(
  TrackerRepository repo,
  int exerciseId, {
  TrainingBlock? block,
  WeightUnit unit = WeightUnit.kilograms,
}) async {
  if (block == null) return repo.sessions.getPreviousPerformance(exerciseId);
  final inside = await repo.sessions
      .since(block.start)
      .getPreviousPerformance(exerciseId);
  if (inside != null) return inside;
  final percent = block.carryOverPercent;
  if (percent == null) return null;
  final before = await repo.sessions.getPreviousPerformanceBefore(
    exerciseId,
    block.start,
  );
  return before == null ? null : carriedOver(before, percent, unit: unit);
}

/// [blockPreviousPerformance] for each of [exerciseIds]; exercises with no
/// in-block performance and no carry-over are left out.
Future<Map<int, PreviousPerformance>> blockPreviousPerformances(
  TrackerRepository repo,
  Iterable<int> exerciseIds, {
  TrainingBlock? block,
  WeightUnit unit = WeightUnit.kilograms,
}) async {
  final ids = exerciseIds.toSet().toList();
  final found = await Future.wait([
    for (final id in ids)
      blockPreviousPerformance(repo, id, block: block, unit: unit),
  ]);
  return {for (final (i, previous) in found.indexed) ids[i]: ?previous};
}

/// How a carried-over performance is named where a date or last time would
/// normally stand: "From your last block at 80%". Null for real data, which
/// keeps its usual label.
String? carryOverLabel(PreviousPerformance? previous) {
  final percent = previous?.carryOverPercent;
  return percent == null ? null : 'From your last block at $percent%';
}
