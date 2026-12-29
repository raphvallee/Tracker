import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';

/// Asks which of [exercise]'s machines at [gymId] it is done on, the
/// [selectedId] one checked, each with what [last]'s top set comes to on it.
/// Gives back the id of the one picked or added; null when it is closed.
Future<int?> showMachinePicker(
  BuildContext context, {
  required Exercise exercise,
  required int? gymId,
  required int? selectedId,
  PreviousPerformance? last,
  bool loggedEarlier = false,
  bool live = true,
}) => showFSheet<int>(
  context: context,
  side: .btt,
  useRootNavigator: true,
  mainAxisMaxRatio: 0.85,
  builder: (sheetContext) {
    final theme = sheetContext.theme;
    final gyms =
        RepositoryScope.maybeOf(sheetContext)?.gyms.getAllSync() ?? const [];
    final unit = weightUnitOf(sheetContext);
    final top = last?.topSet(timed: exercise.timed);
    final from = last?.slotOf(exercise);

    /// Last time's weight on [machine]: logged there, converted, or none.
    String? weightOn(ExerciseMachine machine) {
      if (top == null || from == null) return null;
      final to = (machineId: machine.id, gymId: null);
      final here = machineLoad(
        gyms,
        exercise,
        top.weight,
        unit,
        from: from,
        to: to,
      );
      if (here == null) return 'No weight yet';
      return '${from == to ? '' : '≈ '}${formatWeight(sheetContext, here)}';
    }

    return SheetSurface(
      scrollable: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Which machine?',
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            exercise.title,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 14),
          ItemCard(
            divider: .full,
            children: <FItem>[
              for (final machine in machinesAt(exercise, gymId))
                FItem(
                  key: ValueKey('machine-${machine.id}'),
                  prefix: Icon(
                    machine.id == selectedId
                        ? FLucideIcons.circleCheck
                        : FLucideIcons.circle,
                    color: machine.id == selectedId && live
                        ? TrackerAccents.of(sheetContext).live
                        : null,
                  ),
                  title: Text(machine.name, overflow: TextOverflow.ellipsis),
                  subtitle: machine.loading == null
                      ? null
                      : Text(machine.loading!.label),
                  suffix: switch (weightOn(machine)) {
                    final weight? => Text(
                      weight,
                      style: theme.typography.body.sm.copyWith(
                        color: theme.colors.mutedForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    null => null,
                  },
                  selected: machine.id == selectedId,
                  onPress: () => Navigator.of(sheetContext).pop(machine.id),
                ),
              FItem(
                prefix: const Icon(FLucideIcons.plus),
                title: const Text('Add machine'),
                onPress: () async {
                  final id = await showAddMachineSheet(
                    sheetContext,
                    exercise: exercise,
                    gymId: gymId,
                    loggedEarlier: loggedEarlier,
                  );
                  if (id != null && sheetContext.mounted) {
                    closeOwnRoute(sheetContext, id);
                  }
                },
              ),
            ],
          ),
          if (top != null) ...[
            const SizedBox(height: 12),
            Text(
              'Weights are last time\'s top set, worked out from the workouts '
              'you logged.',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ],
      ),
    );
  },
);
