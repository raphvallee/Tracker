import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'machine_sheet.dart';
import 'movement_weights_page.dart';
import 'variant_sheet.dart';

/// Picks which of [exercise]'s variants a page is about.
class VariantSwitch extends StatelessWidget {
  const VariantSwitch({
    super.key,
    required this.exercise,
    required this.variantId,
    required this.onChange,
  });

  final Exercise exercise;
  final int variantId;
  final ValueChanged<int> onChange;

  /// More names than this do not fit beside each other.
  static const _segments = 3;

  @override
  Widget build(BuildContext context) {
    final variants = exercise.variants;
    if (variants.length <= _segments) {
      return SegmentedControl<int>(
        minLabelScale: 0.8,
        segments: [
          for (final variant in variants) Segment(variant.id, variant.name),
        ],
        value: variantId,
        onChange: onChange,
      );
    }
    return ItemCard(
      children: <FItem>[
        FItem(
          prefix: const Icon(machineIcon),
          title: Text(
            variantById(exercise, variantId)?.name ?? '',
            overflow: TextOverflow.ellipsis,
          ),
          suffix: const Icon(FLucideIcons.chevronDown),
          onPress: () async {
            final options = await variantsWithLastTime(context, exercise);
            if (!context.mounted) return;
            final picked = await showVariantSheet(
              context,
              exercise: exercise,
              options: options,
              selected: options
                  .where((option) => option.variantId == variantId)
                  .firstOrNull,
            );
            if (picked?.variantId case final id?) onChange(id);
          },
        ),
      ],
    );
  }
}

/// Where [exercise]'s variant [variantId] is done: a row per gym, or per
/// machine that has a name, with how its weights count beside the others. A
/// tap says it is another variant. Then the gyms where nobody said which one
/// it is.
class VariantPlaces extends StatelessWidget {
  const VariantPlaces({
    super.key,
    required this.exercise,
    required this.variantId,
    required this.sessions,
    required this.gyms,
    required this.onShow,
  });

  final Exercise exercise;
  final int variantId;
  final List<WorkoutSession> sessions;
  final List<Gym> gyms;

  /// Turns the page to another variant.
  final ValueChanged<int> onShow;

  /// Asks which variant the machine called [name] is, and says so with
  /// [move]. [machine] can be edited from there too.
  Future<void> _move(
    BuildContext context, {
    required String name,
    required int? from,
    required Future<void> Function(int variantId) move,
    ExerciseMachine? machine,
  }) async {
    final options = [
      for (final variant in exercise.variants)
        VariantOption(variantId: variant.id, title: variant.name),
    ];
    var edits = false;
    final picked = await showVariantSheet(
      context,
      exercise: exercise,
      title: 'Which variant is this?',
      gymName: name,
      options: options,
      selected: options.where((option) => option.variantId == from).firstOrNull,
      footer: 'Every set you logged on it moves with it.',
      more: machine == null
          ? null
          : (
              icon: FLucideIcons.pencil,
              title: machine.name.isEmpty
                  ? 'Name this machine'
                  : 'Edit ${machine.name}',
              onPress: () => edits = true,
            ),
    );
    if (!context.mounted) return;
    if (edits && machine != null) {
      return showEditMachineSheet(
        context,
        exercise: exercise,
        machine: machine,
      );
    }
    final to = picked?.variantId;
    if (to == null || to == from) return;
    final repo = RepositoryScope.maybeOf(context);
    final moved = await tryWrite(context, 'move-variant', () => move(to));
    if (!moved) return;
    if (repo != null) measureInBackground(repo);
    onShow(to);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final unit = weightUnitOf(context);
    final names = {for (final gym in gyms) gym.id: gym.name};
    final variant = variantById(exercise, variantId);
    if (variant == null) return const SizedBox.shrink();
    final used = {
      for (final session in sessions)
        for (final set in session.sets)
          if (set.exerciseId == exercise.id)
            machineSlotOf(
              exercise,
              machineId: set.machineId,
              gymId: session.gymId,
            ),
    };
    final machines = [
      for (final machine in exercise.machines)
        if (machine.variantId == variantId &&
            (machine.name.isNotEmpty ||
                used.contains((machineId: machine.id, gymId: null))))
          machine,
    ];
    final unsaid = {
      for (final slot in used)
        if (slot.machineId == null) slot.gymId,
    };
    String placeOf(int? gymId) => gymId != null
        ? names[gymId] ?? 'A deleted gym'
        : gyms.isEmpty
        ? 'Every gym'
        : 'Other gym';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Where you do it',
          style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ItemCard(
          divider: .full,
          children: <FItem>[
            for (final machine in machines)
              FItem(
                key: ValueKey('variant-place-${machine.id}'),
                prefix: const Icon(FLucideIcons.mapPin),
                title: Text(
                  placeOf(machine.gymId),
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: wrappingText(
                  [
                    if (machine.name.isNotEmpty)
                      [
                        machine.name,
                        ?machine.loading?.label.toLowerCase(),
                      ].join(', '),
                    machines.length == 1
                        ? 'The only one so far'
                        : machineFactorLabel(
                            exercise,
                            gyms,
                            machine,
                            reference: unit.toKilograms(100),
                            weight: (kilograms) =>
                                formatWeight(context, kilograms),
                            round: (kilograms) => roundToLoad(kilograms, unit),
                          ),
                  ].join('\n'),
                ),
                suffix: const Icon(FLucideIcons.chevronRight),
                onPress: () => _move(
                  context,
                  name: placeOf(machine.gymId),
                  from: variantId,
                  machine: machine,
                  move: (to) async {
                    final workout = context.read<WorkoutCubit?>();
                    final id = await RepositoryScope.maybeOf(context)?.exercises
                        .moveMachine(exercise.id, machine.id, to);
                    // The running workout can have sets on it too.
                    if (id != null) {
                      workout?.joinMachines(
                        exercise.id,
                        from: machine.id,
                        to: id,
                      );
                    }
                  },
                ),
              ),
            for (final gymId in unsaid)
              FItem(
                key: ValueKey('variant-unsaid-$gymId'),
                prefix: const Icon(FLucideIcons.mapPin),
                title: Text(placeOf(gymId), overflow: TextOverflow.ellipsis),
                subtitle: wrappingText('Which variant is this?'),
                suffix: const Icon(FLucideIcons.chevronRight),
                onPress: () => _move(
                  context,
                  name: placeOf(gymId),
                  from: null,
                  move: (to) async =>
                      RepositoryScope.maybeOf(context)?.exercises
                          .claimGym(exercise.id, gymId, to),
                ),
              ),
            FItem(
              prefix: const Icon(FLucideIcons.pencil),
              title: Text(
                'Rename ${variant.name}',
                overflow: TextOverflow.ellipsis,
              ),
              onPress: () => showEditVariantSheet(
                context,
                exercise: exercise,
                variant: variant,
              ),
            ),
            newVariantItem(context, exercise, onAdded: onShow),
            for (final movement in exercise.movementPatterns)
              convertWeightItem(context, exercise, movement, variant: variant),
          ],
        ),
      ],
    );
  }
}

/// The row that adds a variant to [exercise].
FItem newVariantItem(
  BuildContext context,
  Exercise exercise, {
  required ValueChanged<int> onAdded,
}) => FItem(
  prefix: const Icon(FLucideIcons.plus),
  title: const Text('New variant'),
  subtitle: exercise.variants.isEmpty
      ? wrappingText('For a machine that moves differently')
      : null,
  onPress: () async {
    final id = await showNewVariantSheet(context, exercise: exercise);
    if (id != null) onAdded(id);
  },
);
