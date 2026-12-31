import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/button_pair.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'personal_best.dart';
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
  if (_finishing[cubit] ?? false) return;
  _finishing[cubit] = true;
  try {
    await _finish(context, cubit, openExercise);
  } finally {
    _finishing[cubit] = false;
  }
}

/// The workouts being finished: from the tap until they are saved or kept. A
/// second sheet would stay behind, empty, once the first one has saved.
final _finishing = Expando<bool>();

Future<void> _finish(
  BuildContext context,
  WorkoutCubit cubit,
  ValueChanged<int> openExercise,
) async {
  // Leaving a logged set's row commits its edit: unfocus first, and let that
  // commit land, so a just-typed change makes the save. Only Log logs a set.
  FocusManager.instance.primaryFocus?.unfocus();
  await WidgetsBinding.instance.endOfFrame;
  if (!context.mounted || !cubit.state.isInProgress) return;
  if (cubit.state.sets.isEmpty) {
    await cubit.discardWorkout();
    return;
  }
  final bests = await _personalBests(context, cubit.state);
  if (!context.mounted || !cubit.state.isInProgress) return;
  final choice = await showFSheet<_FinishChoice>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (_) => _FinishSheet(bests),
  );
  switch (choice) {
    case _Save():
      await cubit.endWorkout();
      // Still running: it could not be saved, which [WorkoutPage] says.
      if (!cubit.state.isInProgress) Haptics.success();
    case _GoTo(:final exerciseId) when context.mounted:
      openExercise(exerciseId);
    case _:
      break;
  }
}

/// What the workout's exercises had to beat. Never in the way of finishing:
/// without them the sheet only leaves the PRs out.
Future<Map<int, ExerciseBests>> _personalBests(
  BuildContext context,
  WorkoutState state,
) async {
  final repo = RepositoryScope.maybeOf(context);
  final start = state.startTime;
  if (repo == null || start == null) return const {};
  try {
    return await readPersonalBests(
      repo,
      state.setsByExercise.keys,
      before: start,
      gymId: state.gymId,
      unit: weightUnitOf(context),
    );
  } catch (error, stackTrace) {
    AppLog.error('finish-personal-bests', error, stackTrace);
    return const {};
  }
}

class _FinishSheet extends StatelessWidget {
  const _FinishSheet(this.bests);

  /// What each exercise had to beat for a PR.
  final Map<int, ExerciseBests> bests;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      builder: (context, state) {
        if (!state.isInProgress) {
          // Discarded as the sheet came up: it would stay behind, empty.
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => closeOwnRoute(context),
          );
          return const SizedBox.shrink();
        }
        final entries = workoutEntries(state);
        final open = [
          for (final entry in entries)
            if (entry.hasWorkLeft) entry,
        ];
        final records = _records(entries, bests);
        void close(_FinishChoice? choice) => Navigator.of(context).pop(choice);
        final (:headline, :facts) = _summary(context, state, entries, open);
        return SheetSurface(
          scrollable: true,
          // Docked: a long plan scrolls, the two answers stay in view.
          footerLine: false,
          footer: ButtonPair(
            startFlex: 2,
            endFlex: 3,
            gap: 10,
            start: _KeepGoingButton(onPress: () => close(null)),
            end: AccentButton(
              large: true,
              label: 'Finish workout',
              onPress: () => close(const _Save()),
            ),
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
              if (records.isNotEmpty) const SizedBox(height: 12),
              RowTextScale(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final record in records) _RecordRow(record),
                    if (open.isNotEmpty) const SizedBox(height: 10),
                    for (final (i, entry) in open.indexed)
                      _OpenRow(
                        entry: entry,
                        line: i > 0,
                        onPress: () => close(_GoTo(entry.exercise.exerciseId)),
                      ),
                  ],
                ),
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
  // A timed exercise's reps are seconds: it lifts nothing to count.
  final timed =
      RepositoryScope.maybeOf(context)?.exercises
          .getTimedSync(state.sets.map((set) => set.exerciseId)) ??
      const <int>{};
  final now = DateTime.now();
  final facts = SessionFacts(
    sets: state.sets.map((set) => set.toWorkoutSet()),
    timed: timed,
    start: state.startTime ?? now,
    end: state.endTimeAt(now),
  );
  final logged = setCountsLabel(
    facts.workingSets,
    // Warm-ups count only when there is nothing else to show for it.
    facts.workingSets == 0 ? state.sets.length : 0,
  );
  final plan = plannedProgress(entries);
  final left = plan.total - plan.done;
  return (
    headline: left > 0
        ? '${plural('set', left)} left'
        : plan.total > 0 && open.isEmpty
        ? 'All ${plural('set', facts.workingSets)} done'
        : '$logged logged',
    facts: [
      if (left > 0) '$logged done',
      if (facts.length case final length?) lengthLabel(length),
      ?liftedLabel(context, facts.volume),
    ].join(', '),
  );
}

/// The workout as the sheet's bar: an exercise without a plan is as wide as
/// the sets it got, so a free workout shows how it was split up.
List<PlanSegment> _segments(List<WorkoutEntry> entries) => [
  for (final (i, entry) in entries.indexed)
    PlanSegment(
      sets: entry.planned > 0 ? entry.planned : entry.workingLogged,
      progress: entry.progress,
      joinsPrevious: i > 0 && entries[i - 1].exercise.supersetWithNext,
    ),
];

typedef _Record = ({String name, WorkoutSet set, PersonalBest best});

/// The workout's PRs, at most one per exercise.
List<_Record> _records(
  List<WorkoutEntry> entries,
  Map<int, ExerciseBests> bests,
) {
  final records = <_Record>[];
  for (final entry in entries) {
    final beaten = bests[entry.exercise.exerciseId];
    final sets = [for (final set in entry.sets) set.toWorkoutSet()];
    final at = beaten?.recordIn(sets);
    final best = at == null ? null : beaten?.on(sets[at].machineId);
    if (best == null || at == null) continue;
    records.add((name: entry.exercise.name, set: sets[at], best: best));
  }
  return records;
}

/// A PR of the workout: its exercise, the set, and what it beat.
class _RecordRow extends StatelessWidget {
  const _RecordRow(this.record);

  final _Record record;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final (:name, :set, :best) = record;
    const figures = [FontFeature.tabularFigures()];
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            const LoggedMark(size: 28, record: 1),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                maxLines: isTightOf(context) ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  setLabel(context, set.weight, set.reps, timed: best.timed),
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: figures,
                  ),
                ),
                Text(
                  'was ${personalBestLabel(context, best)}',
                  style: theme.typography.body.xs.copyWith(
                    color: theme.colors.mutedForeground,
                    fontFeatures: figures,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// How much of an open exercise is left: "2 sets left", "Not started".
String _openLabel(WorkoutEntry entry) => entry.sets.isEmpty
    ? 'Not started'
    : entry.planned == 0
    ? '${plural('warm-up', entry.exercise.sets.length - entry.sets.length)} left'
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
    final tight = isTightOf(context);
    final name = Text(
      entry.exercise.name,
      maxLines: tight ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
    );
    final left = Text(
      _openLabel(entry),
      style: theme.typography.body.sm.copyWith(color: colors.mutedForeground),
    );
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
            // With little room what is left goes under the name, as in
            // every other row.
            Expanded(
              child: tight
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[name, left],
                    )
                  : name,
            ),
            if (!tight) ...[const SizedBox(width: 12), left],
            const SizedBox(width: 8),
            AppIcon(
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
        child: ShrinkingText(
          'Keep going',
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
