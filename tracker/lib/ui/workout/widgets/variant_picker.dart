import 'package:flutter/widgets.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/exercises/widgets/variant_sheet.dart';

import 'block_previous.dart';

/// Asks which of [exercise]'s variants it is done on at [gymId], the one of
/// the machine [selectedId] checked, or for a new one: right away while it
/// has none. Gives back the id of the machine that stands for the one picked
/// there; null when it is closed.
///
/// With [weights] each says what was last done on it, and what that comes to
/// here; [planned] is the one the split asks for.
Future<int?> showVariantPicker(
  BuildContext context, {
  required Exercise exercise,
  required int? gymId,
  required String? gymName,
  int? selectedId,
  int? planned,
  bool weights = true,
  bool live = true,
}) async {
  final repo = RepositoryScope.maybeOf(context);
  if (repo == null) return null;
  final int? variantId;
  if (exercise.variants.isEmpty) {
    variantId = await showNewVariantSheet(
      context,
      exercise: exercise,
      gymName: gymName,
    );
  } else {
    final options = <VariantOption>[
      for (final variant in exercise.variants)
        for (final machine in _standingFor(exercise, variant.id, gymId))
          VariantOption(
            variantId: variant.id,
            machineId: machine?.id,
            title: machine == null
                ? variant.name
                : machineLabel(exercise, machine),
          ),
    ];
    final shown = !weights
        ? options
        : await _withLastTimes(
            context,
            exercise,
            options,
            gymId: gymId,
            planned: planned,
          );
    if (!context.mounted) return null;
    final picked = await showVariantSheet(
      context,
      exercise: exercise,
      options: shown,
      selected: shown
          .where((option) => option.machineId == selectedId)
          .where((option) => option.machineId != null)
          .firstOrNull,
      title: selectedId == null ? 'Which variant is this?' : 'Which variant?',
      gymName: gymName,
      footer: 'Choose the one that feels the same. How it is loaded does not matter.',
      live: live,
    );
    if (picked?.machineId case final id?) return id;
    variantId = picked?.variantId;
  }
  return variantId == null
      ? null
      : repo.exercises.placeVariant(exercise.id, variantId, gymId);
}

List<ExerciseMachine?> _standingFor(
  Exercise exercise,
  int variantId,
  int? gymId,
) {
  final own = [
    for (final machine in machinesAt(exercise, gymId))
      if (machine.variantId == variantId) machine,
  ];
  return own.isEmpty ? [null] : own;
}

/// [options] with what was last done on each: here, or at another gym and
/// what it comes to here.
Future<List<VariantOption>> _withLastTimes(
  BuildContext context,
  Exercise exercise,
  List<VariantOption> options, {
  required int? gymId,
  required int? planned,
}) async {
  final repo = RepositoryScope.maybeOf(context)!;
  final unit = weightUnitOf(context);
  final format = dateFormatOf(context);
  final block = currentBlockIn(context);
  final (gyms, times) = await (
    repo.gyms.getAll(),
    [
      for (final option in options)
        lastTimeAt(
          repo,
          exercise.id,
          exercise: exercise,
          gymId: gymId,
          picked: option.machineId,
          planned: option.variantId,
          block: block,
          unit: unit,
        ),
    ].wait,
  ).wait;
  return [
    for (final (i, option) in options.indexed)
      () {
        final read = times[i].readAt(exercise, gyms, unit);
        final logged = read.logged;
        final top = logged?.topSet(timed: exercise.timed);
        final from = read.conversion?.from;
        String weight(double kilograms) =>
            '${formatDecimal(unit.fromKilograms(kilograms))} ${unit.symbol}';
        final String detail;
        final String? side;
        if (logged == null || top == null) {
          detail = block == null
              ? 'Not trained yet'
              : 'Not trained in this block yet';
          side = null;
        } else if (read.previous == null) {
          detail = [
            if (top.weight != 0) weight(top.weight),
            from?.phrase ?? dayLabel(logged.date, format),
          ].join(' ');
          side = 'First time here';
        } else if (from != null) {
          detail = 'From your weight ${from.phrase}';
          side =
              '≈ ${weight(read.previous!.topSet(timed: exercise.timed)!.weight)}';
        } else {
          final day = dayLabel(logged.date, format);
          detail = '${day[0].toUpperCase()}${day.substring(1)}';
          side = top.weight == 0 ? null : weight(top.weight);
        }
        return VariantOption(
          variantId: option.variantId,
          machineId: option.machineId,
          title: option.title,
          detail: option.variantId == planned ? '$detail, planned' : detail,
          weight: side,
        );
      }(),
  ];
}
