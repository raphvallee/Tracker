import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'plan_bar.dart';
import 'workout_entries.dart';

/// What the finish sheet closes with.
sealed class _FinishChoice {
  const _FinishChoice();
}

class _Save extends _FinishChoice {
  const _Save();
}

class _GoTo extends _FinishChoice {
  const _GoTo(this.exerciseId);

  final int exerciseId;
}

/// Finish, from the overview or an exercise page. With nothing logged there
/// is nothing to decide: the workout ends at once and the start screen
/// offers Undo. With anything logged a sheet says what is left, each open
/// exercise a tap away through [openExercise], and only Save workout writes
/// it to history.
Future<void> finishWorkout(
  BuildContext context, {
  required ValueChanged<int> openExercise,
}) async {
  final cubit = context.read<WorkoutCubit>();
  // Leaving a focused set's row is what commits it: unfocus first, and let
  // that commit land, so a just-typed row makes the save.
  FocusManager.instance.primaryFocus?.unfocus();
  await WidgetsBinding.instance.endOfFrame;
  if (!context.mounted || !cubit.state.isInProgress) return;
  if (cubit.state.sets.isEmpty) {
    await cubit.discardWorkout();
    return;
  }
  final choice = await showFSheet<_FinishChoice>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (_) => const _FinishSheet(),
  );
  if (!context.mounted) return;
  switch (choice) {
    case _Save():
      await cubit.endWorkout(effectiveReps: countsEffectiveReps(context));
      // Still running: it could not be saved.
      cubit.state.isInProgress ? Haptics.error() : Haptics.success();
    case _GoTo(:final exerciseId):
      openExercise(exerciseId);
    case null:
      break;
  }
}

/// Asks before a running workout's logged sets are thrown away, saying what
/// goes with it.
Future<bool> confirmDiscardWorkout(BuildContext context) {
  final state = context.read<WorkoutCubit>().state;
  final sets = state.sets.length;
  final logged = [
    for (final entry in workoutEntries(state))
      if (entry.sets.isNotEmpty) entry,
  ];
  return showConfirmSheet(
    context,
    title: 'Discard workout?',
    message: 'This deletes the ${plural('set', sets)} logged in this workout.',
    confirmLabel: 'Discard workout',
    cancelLabel: 'Keep going',
    tone: ConfirmTone.destructive,
    child: ConfirmRows([
      for (final entry in logged)
        ConfirmRow(
          entry.exercise.name,
          detail: setCountsLabel(
            entry.sets.where((set) => !set.isWarmup).length,
            entry.sets.where((set) => set.isWarmup).length,
          ),
        ),
    ]),
  );
}

class _FinishSheet extends StatelessWidget {
  const _FinishSheet();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      builder: (context, state) {
        if (!state.isInProgress) return const SizedBox.shrink();
        final entries = workoutEntries(state);
        final open = [
          for (final entry in entries)
            if (entry.hasWorkLeft) entry,
        ];
        void close(_FinishChoice? choice) => Navigator.of(context).pop(choice);
        final (:headline, :facts) = _summary(context, state, entries, open);
        return SheetSurface(
          scrollable: true,
          // Docked: a long plan scrolls, the two answers stay in view.
          footerLine: false,
          footer: Row(
            children: <Widget>[
              Expanded(
                flex: 2,
                child: _KeepGoingButton(onPress: () => close(null)),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: AccentButton(
                  large: true,
                  label: 'Save workout',
                  onPress: () => close(const _Save()),
                ),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                headline,
                style: theme.typography.body.xl2.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                facts,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 18),
              PlanBar(height: 10, segments: _segments(entries)),
              if (open.isNotEmpty) const SizedBox(height: 10),
              for (final (i, entry) in open.indexed)
                _OpenRow(
                  entry: entry,
                  line: i > 0,
                  onPress: () => close(_GoTo(entry.exercise.exerciseId)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// What the sheet leads with, the planned sets left when there are any
/// ("5 sets left"), and what gets saved, in one line under it.
({String headline, String facts}) _summary(
  BuildContext context,
  WorkoutState state,
  List<WorkoutEntry> entries,
  List<WorkoutEntry> open,
) {
  final working = state.sets.where((set) => !set.isWarmup).toList();
  final logged = setCountsLabel(
    working.length,
    // Warm-ups count only when there is nothing else to show for it.
    working.isEmpty ? state.sets.length : 0,
  );
  // A timed exercise's reps are seconds: it lifts nothing to count.
  final timed =
      RepositoryScope.maybeOf(context)?.exercises
          .getTimedSync(working.map((set) => set.exerciseId)) ??
      const <int>{};
  final volume = working
      .where((set) => !timed.contains(set.exerciseId))
      .fold<double>(0, (sum, set) => sum + set.weight * set.reps);
  final length = DateTime.now().difference(state.startTime ?? DateTime.now());
  final plan = plannedProgress(entries);
  final left = plan.total - plan.done;
  return (
    headline: left > 0
        ? '${plural('set', left)} left'
        : plan.total > 0 && open.isEmpty
        ? 'All ${plural('set', working.length)} done'
        : '$logged logged',
    facts: [
      if (left > 0) '$logged done',
      lengthLabel(length),
      if (volume > 0)
        '${groupedNumber(displayWeightOf(context, volume))} '
            '${weightUnitOf(context).symbol} lifted',
    ].join(', '),
  );
}

/// The workout as the sheet's bar: an exercise without a plan is as wide as
/// the sets it got, so a free workout shows how it was split up.
List<PlanSegment> _segments(List<WorkoutEntry> entries) => [
  for (final entry in entries)
    PlanSegment(
      sets: entry.planned > 0 ? entry.planned : entry.workingLogged,
      progress: entry.progress,
    ),
];

/// How much of an open exercise is left: "2 sets left", "Not started".
String _openLabel(WorkoutEntry entry) => entry.sets.isEmpty
    ? 'Not started'
    : '${plural('set', entry.planned - entry.workingLogged)} left';

/// An exercise still open; the whole row goes to it.
class _OpenRow extends StatelessWidget {
  const _OpenRow({
    required this.entry,
    required this.line,
    required this.onPress,
  });

  final WorkoutEntry entry;

  /// A hairline over it, between two rows.
  final bool line;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return FTappable(
      onPress: onPress,
      builder: (context, states, child) => AnimatedOpacity(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        opacity: states.contains(FTappableVariant.pressed) ? 0.6 : 1,
        child: child,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: line
            ? BoxDecoration(
                border: Border(top: BorderSide(color: colors.border)),
              )
            : null,
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                entry.exercise.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _openLabel(entry),
              style: theme.typography.body.sm.copyWith(
                color: colors.mutedForeground,
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              FLucideIcons.chevronRight,
              size: 18,
              color: colors.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}

/// The way back into the workout, as tall as Save beside it.
class _KeepGoingButton extends StatelessWidget {
  const _KeepGoingButton({required this.onPress});

  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FTappable(
      onPress: onPress,
      builder: (context, states, child) => AnimatedOpacity(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        opacity: states.contains(FTappableVariant.pressed) ? 0.6 : 1,
        child: child,
      ),
      child: Container(
        height: 52,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          'Keep going',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
