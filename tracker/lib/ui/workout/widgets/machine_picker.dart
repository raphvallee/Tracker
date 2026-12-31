import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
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

    // Large text gives the name the row's width, and the weight goes under.
    final tight = isTightOf(sheetContext);
    Widget weightText(String weight) => Text(
      weight,
      style: theme.typography.body.sm.copyWith(
        color: theme.colors.mutedForeground,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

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
                  prefix: AppIcon(
                    machine.id == selectedId
                        ? FLucideIcons.circleCheck
                        : FLucideIcons.circle,
                    color: machine.id == selectedId && live
                        ? TrackerAccents.of(sheetContext).live
                        : null,
                  ),
                  title: NameText(machine.name),
                  subtitle: switch ((
                    machine.loading?.label,
                    tight ? weightOn(machine) : null,
                  )) {
                    (null, null) => null,
                    (final loading?, null) => Text(loading),
                    (null, final weight?) => weightText(weight),
                    (final loading?, final weight?) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[Text(loading), weightText(weight)],
                    ),
                  },
                  suffix: switch (tight ? null : weightOn(machine)) {
                    final weight? => weightText(weight),
                    null => null,
                  },
                  selected: machine.id == selectedId,
                  onPress: () => Navigator.of(sheetContext).pop(machine.id),
                ),
              FItem(
                prefix: const AppIcon(FLucideIcons.plus),
                title: const NameText('Add machine'),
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
