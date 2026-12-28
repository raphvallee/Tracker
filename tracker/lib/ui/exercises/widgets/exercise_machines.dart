import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/exercises/widgets/movement_weights_page.dart';

/// The machines [exercise] is done on: what each is, its own best, and how
/// its weights count beside the others. A tap edits one.
class ExerciseMachines extends StatelessWidget {
  const ExerciseMachines({
    super.key,
    required this.exercise,
    required this.sessions,
    required this.gyms,
  });

  final Exercise exercise;
  final List<WorkoutSession> sessions;
  final List<Gym> gyms;

  /// What a machine's weights are shown to count as.
  static double _reference(WeightUnit unit) => unit.toKilograms(100);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final unit = weightUnitOf(context);
    final names = {for (final gym in gyms) gym.id: gym.name};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Machines',
          style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ItemCard(
          divider: .full,
          children: <FItem>[
            for (final machine in exercise.machines)
              FItem(
                key: ValueKey('exercise-machine-${machine.id}'),
                prefix: const Icon(machineIcon),
                title: Text(machine.name, overflow: TextOverflow.ellipsis),
                subtitle: wrappingText(
                  [
                    [
                      ?machine.loading?.label,
                      if (machine.gymId case final id?)
                        names[id] ?? 'A deleted gym',
                      if (bestOneRmOn(exercise, sessions, machine)
                          case final best?)
                        'best est. 1RM ${formatWeight(context, best)}',
                    ].join(', '),
                    machineFactorLabel(
                      exercise,
                      gyms,
                      machine,
                      reference: _reference(unit),
                      weight: (kilograms) => formatWeight(context, kilograms),
                      round: (kilograms) => roundToLoad(kilograms, unit),
                    ),
                  ].where((line) => line.isNotEmpty).join('\n'),
                ),
                suffix: const Icon(FLucideIcons.chevronRight),
                onPress: () => showEditMachineSheet(
                  context,
                  exercise: exercise,
                  machine: machine,
                ),
              ),
            FItem(
              prefix: const Icon(FLucideIcons.plus),
              title: const Text('Add machine'),
              subtitle: exercise.machines.isEmpty
                  ? wrappingText(
                      'When you use more than one, each keeps its own weights',
                    )
                  : null,
              onPress: () => showAddMachineSheet(
                context,
                exercise: exercise,
                gymId: homeGymOf(gyms)?.id,
                picksGym: true,
              ),
            ),
            for (final movement in exercise.movementPatterns)
              FItem(
                prefix: const Icon(FLucideIcons.arrowRightLeft),
                title: const Text('Convert a weight'),
                subtitle: wrappingText(
                  'Between every ${movement.label.toLowerCase()} machine',
                ),
                suffix: const Icon(FLucideIcons.chevronRight),
                onPress: () => pushTo<void>(
                  context,
                  MovementWeightsPage(
                    movement: movement,
                    exerciseId: exercise.id,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
