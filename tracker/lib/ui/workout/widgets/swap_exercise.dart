import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/swap_style.dart';
import 'package:tracker/domain/services/movement_picks.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';
import 'exercise_at_gym.dart';
import 'exercise_picker_page.dart';
import 'swap_parts.dart';

/// How exercises are swapped (the setting), rebuilding when it changes.
SwapStyle swapStyleIn(BuildContext context) =>
    SettingsCubit.maybeOf(context) == null
    ? SettingsState().swapStyle
    : context.select((SettingsCubit cubit) => cubit.state.swapStyle);

/// What can be done in an exercise's place.
class SwapPicks {
  const SwapPicks({this.exercise, this.missing = false, this.picks = const []});

  /// The exercise to replace; null for a movement with none chosen yet.
  final Exercise? exercise;

  /// The gym does not have [exercise].
  final bool missing;

  /// The exercises that fit, the most done lately first, without the ones
  /// the gym does not have.
  final List<Exercise> picks;
}

/// Reads what can be done at gym [gymId] in the place of [exerciseId]: the
/// exercises that fit its row's movement ([pattern]), or for a fixed
/// exercise the ones that share a movement with it.
Future<SwapPicks> readSwapPicks(
  TrackerRepository repo, {
  required int exerciseId,
  MovementPattern? pattern,
  int? gymId,
}) async {
  final (library, recent, gym) = await (
    repo.exercises.getAll(),
    repo.sessions.getRecent(limit: movementPickWindow),
    gymId == null ? Future<Gym?>.value() : repo.gyms.getById(gymId),
  ).wait;
  final unavailable = {...?gym?.unavailableExercises};
  Exercise? exercise;
  for (final candidate in library) {
    if (candidate.id == exerciseId) exercise = candidate;
  }
  List<Exercise> pick(Map<int, DateTime> lastDone) => pattern != null
      ? movementPicks(
          pattern,
          library: library,
          recent: recent,
          lastDone: lastDone,
          unavailable: unavailable,
        )
      : exercise == null
      ? const []
      : swapPicks(
          exercise,
          library: library,
          recent: recent,
          lastDone: lastDone,
          unavailable: unavailable,
        );
  // What is done most is a habit, whatever training block it was in.
  final last = await repo.sessions.getPreviousPerformances([
    for (final fitting in pick(const {})) fitting.id,
  ]);
  return SwapPicks(
    exercise: exercise,
    missing: unavailable.contains(exerciseId),
    picks: pick({
      for (final MapEntry(:key, :value) in last.entries) key: value.date,
    }),
  );
}

/// Says whether gym [gymId] has what [exerciseId] needs.
Future<void> setExerciseAvailable(
  BuildContext context, {
  required int gymId,
  required int exerciseId,
  required bool available,
}) async {
  await RepositoryScope.maybeOf(context)?.gyms
      .setExerciseAvailable(gymId, exerciseId, available: available);
}

/// Does [fromId]'s row of the running workout with [to]; says so when it is
/// in the workout already. True when it was done.
bool swapTo(BuildContext context, int fromId, Exercise to) {
  final swapped = context.read<WorkoutCubit>().swapExercise(
    fromId,
    exerciseId: to.id,
    name: to.title,
  );
  if (!swapped) {
    showFToast(
      context: context,
      title: Text('${to.title} is already in this workout'),
      duration: const Duration(seconds: 3),
    );
  }
  return swapped;
}

/// The exercises on other rows of [state] than [exerciseId]'s.
Set<int> takenIn(WorkoutState state, int exerciseId) =>
    {for (final e in state.plan) e.exerciseId, ...state.setsByExercise.keys}
      ..remove(exerciseId);

/// Builds with the exercises gym [gymId] does not have, kept up to date.
class WithMissingExercises extends StatefulWidget {
  const WithMissingExercises({
    super.key,
    required this.gymId,
    required this.builder,
  });

  final int? gymId;
  final Widget Function(BuildContext context, Set<int> missing) builder;

  @override
  State<WithMissingExercises> createState() => _WithMissingExercisesState();
}

class _WithMissingExercisesState extends State<WithMissingExercises> {
  StreamSubscription<List<Gym>>? _subscription;
  List<Gym> _gyms = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscription != null) return;
    final gyms = RepositoryScope.maybeOf(context)?.gyms;
    if (gyms == null) return;
    // Read at once, so a missing exercise never shows as a normal one first.
    _gyms = gyms.getAllSync();
    _subscription = gyms.watchAll().listen(
      (all) => setState(() => _gyms = all),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, {
    for (final gym in _gyms)
      if (gym.id == widget.gymId) ...gym.unavailableExercises,
  });
}

/// [exerciseId]'s last time as it reads at gym [gymId], in a line.
class LastTimeAtGym extends StatelessWidget {
  const LastTimeAtGym({
    super.key,
    required this.exerciseId,
    required this.gymId,
  });

  final int exerciseId;
  final int? gymId;

  @override
  Widget build(BuildContext context) => WithExerciseAtGym(
    exerciseId: exerciseId,
    gymId: gymId,
    builder: (context, atGym) => Text(_lastTime(context, atGym)),
  );

  static String _lastTime(BuildContext context, ExerciseAtGym? atGym) {
    if (atGym == null) return '';
    final previous = atGym.previous;
    final top = previous?.topSet;
    if (previous == null || top == null) {
      return currentBlockIn(context) == null
          ? 'Not done yet'
          : 'Not done in this block yet';
    }
    final about = atGym.conversion == null ? '' : '≈ ';
    final set =
        '$about${formatWeight(context, top.weight)} × ${formatReps(top.reps)}';
    final carried = carryOverLabel(previous);
    return carried == null
        ? 'Last $set, ${agoLabel(previous.date)}'
        : '$carried: $set';
  }
}

/// [exercises] to choose from, each with its last time at gym [gymId].
class ExerciseOptions extends StatelessWidget {
  const ExerciseOptions({
    super.key,
    required this.exercises,
    required this.gymId,
    required this.taken,
    required this.selectedId,
    this.oneTap = false,
    required this.onPress,
  });

  final List<Exercise> exercises;
  final int? gymId;

  /// On other rows of the workout: shown, but not to choose.
  final Set<int> taken;
  final int? selectedId;

  /// A tap chooses at once, so nothing shows as selected.
  final bool oneTap;
  final ValueChanged<Exercise> onPress;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final exercise in exercises)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ExerciseOption(
            key: ValueKey('choose-${exercise.id}'),
            title: exercise.title,
            taken: taken.contains(exercise.id),
            selected: oneTap ? null : exercise.id == selectedId,
            onPress: () => onPress(exercise),
            detail: taken.contains(exercise.id)
                ? const Text('Already in this workout')
                : LastTimeAtGym(exerciseId: exercise.id, gymId: gymId),
          ),
        ),
    ],
  );
}

/// Said in the place of the options when nothing shares the movement.
class NoSwapPicks extends StatelessWidget {
  const NoSwapPicks({super.key, this.movement});

  /// The movement to choose for; null when replacing an exercise.
  final String? movement;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        movement == null
            ? 'No other exercise shares its movement here. Pick any '
                  'exercise, or edit one in the Exercises tab to add the '
                  'movement.'
            : 'No exercise in your library is marked as $movement. Pick any '
                  'exercise, or edit one in the Exercises tab to add the '
                  'movement.',
        style: theme.typography.body.sm.copyWith(
          color: theme.colors.mutedForeground,
        ),
      ),
    );
  }
}

/// A quiet, left-aligned way out under the options.
class QuietAction extends StatelessWidget {
  const QuietAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPress,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: FButton(
      variant: .ghost,
      mainAxisSize: .min,
      onPress: onPress,
      prefix: Icon(icon),
      child: Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ),
  );
}

/// What the swap sheet was closed with.
class SwapChoice {
  const SwapChoice(Exercise this.exercise, {required this.notAtGym});

  /// The gym has it after all: nothing to swap.
  const SwapChoice.back() : exercise = null, notAtGym = false;

  /// What to do instead; null when the exercise stays.
  final Exercise? exercise;

  /// The gym does not have the exercise swapped out, also next time.
  final bool notAtGym;
}

/// The swap sheet ([SwapStyle.sheet]) for [exerciseId]: why it is swapped
/// and what for, the first pick selected unless one is given. Null when it
/// closes without an answer.
Future<SwapChoice?> showSwapSheet(
  BuildContext context, {
  required int exerciseId,
  required String name,
  MovementPattern? pattern,
  required int? gymId,
  required String? gymName,
  required bool missing,
  required Set<int> taken,
  int? selectedId,
}) async {
  // Read before it opens: it slides up with its picks, at its full height.
  final repo = RepositoryScope.maybeOf(context);
  final loaded = repo == null
      ? const SwapPicks()
      : await readSwapPicks(
          repo,
          exerciseId: exerciseId,
          pattern: pattern,
          gymId: gymId,
        );
  if (!context.mounted) return null;
  return showFSheet<SwapChoice>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: (_) => _SwapSheet(
      picks: [
        for (final pick in loaded.picks)
          if (pick.id != exerciseId) pick,
      ],
      name: name,
      gymId: gymId,
      gymName: gymName,
      missing: missing,
      taken: taken,
      selectedId: selectedId,
    ),
  );
}

/// Opens the swap sheet for [row] of the running workout and does what it
/// was closed with. Gives the exercise now on the row, or null when that
/// did not change.
Future<int?> swapInSheet(
  BuildContext context,
  PlanExercise row, {
  required bool missing,
}) async {
  final state = context.read<WorkoutCubit>().state;
  final gyms = RepositoryScope.maybeOf(context)?.gyms;
  final gymId = state.gymId;
  final choice = await showSwapSheet(
    context,
    exerciseId: row.exerciseId,
    name: row.name,
    pattern: row.pattern,
    gymId: gymId,
    gymName: state.gymName,
    missing: missing,
    taken: takenIn(state, row.exerciseId),
  );
  if (choice == null || !context.mounted) return null;
  final to = choice.exercise;
  if (to != null && !swapTo(context, row.exerciseId, to)) return null;
  // The swap shows at once; the gym remembers behind it.
  if (gymId != null && choice.notAtGym != missing) {
    unawaited(
      gyms?.setExerciseAvailable(
        gymId,
        row.exerciseId,
        available: !choice.notAtGym,
      ),
    );
  }
  return to?.id;
}

class _SwapSheet extends StatefulWidget {
  const _SwapSheet({
    required this.picks,
    required this.name,
    required this.gymId,
    required this.gymName,
    required this.missing,
    required this.taken,
    required this.selectedId,
  });

  /// What can be done instead, in order.
  final List<Exercise> picks;
  final String name;
  final int? gymId;
  final String? gymName;
  final bool missing;
  final Set<int> taken;
  final int? selectedId;

  @override
  State<_SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<_SwapSheet> {
  late bool _notAtGym = widget.missing;
  late int? _selectedId = _firstSelected();

  int? _firstSelected() {
    final picks = widget.picks;
    if (picks.any((e) => e.id == widget.selectedId)) return widget.selectedId;
    return picks.where((e) => !widget.taken.contains(e.id)).firstOrNull?.id;
  }

  void _use(Exercise exercise) =>
      Navigator.of(context).pop(SwapChoice(exercise, notAtGym: _notAtGym));

  Future<void> _browse() async {
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise != null && mounted) _use(exercise);
  }

  @override
  Widget build(BuildContext context) {
    final picks = widget.picks;
    final selected = picks.where((e) => e.id == _selectedId).firstOrNull;
    return SheetSurface(
      scrollable: true,
      footerLine: false,
      footer: AccentButton(
        large: true,
        label: selected == null
            ? 'Browse all exercises'
            : 'Use ${selected.title}',
        labelKey: selected?.id ?? 'browse',
        onPress: selected == null ? _browse : () => _use(selected),
      ),
      child: SwapSheetContent(
        name: widget.name,
        gymName: widget.gymId == null ? null : widget.gymName,
        notAtGym: _notAtGym,
        onNotAtGym: (value) => setState(() => _notAtGym = value),
        options: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (picks.isEmpty) const NoSwapPicks(),
            ExerciseOptions(
              exercises: picks,
              gymId: widget.gymId,
              taken: widget.taken,
              selectedId: _selectedId,
              onPress: (e) => setState(() => _selectedId = e.id),
            ),
            if (selected != null)
              QuietAction(
                icon: FLucideIcons.search,
                label: 'Browse all exercises',
                onPress: _browse,
              ),
            if (widget.missing)
              QuietAction(
                icon: FLucideIcons.undo2,
                label: 'It is back at ${widget.gymName}',
                onPress: () =>
                    Navigator.of(context).pop(const SwapChoice.back()),
              ),
          ],
        ),
      ),
    );
  }
}

/// What is selected in the open row of exercise [forId].
typedef RowPick = ({int forId, Exercise? exercise});

/// The choice inside an open row of the workout's list ([SwapStyle.list]):
/// the first picks, more of them behind [onMore], and [onKeep] to close the
/// row with nothing swapped. What is selected goes to [picked], for the
/// dock's button.
class RowSwapOptions extends StatefulWidget {
  const RowSwapOptions({
    super.key,
    required this.row,
    required this.gymId,
    required this.missing,
    required this.picked,
    required this.onMore,
    required this.onKeep,
  });

  final PlanExercise row;
  final int? gymId;
  final bool missing;
  final ValueNotifier<RowPick?> picked;
  final VoidCallback onMore;
  final VoidCallback onKeep;

  @override
  State<RowSwapOptions> createState() => _RowSwapOptionsState();
}

class _RowSwapOptionsState extends State<RowSwapOptions> {
  /// The picks a row has room for.
  static const _shown = 3;

  List<Exercise>? _picks;
  int? _selectedId;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  Future<void> _load() async {
    final repo = RepositoryScope.maybeOf(context);
    final id = widget.row.exerciseId;
    final taken = takenIn(context.read<WorkoutCubit>().state, id);
    final loaded = repo == null
        ? const SwapPicks()
        : await readSwapPicks(
            repo,
            exerciseId: id,
            pattern: widget.row.pattern,
            gymId: widget.gymId,
          );
    if (!mounted) return;
    _picks = [
      for (final pick in loaded.picks)
        if (pick.id != id && !taken.contains(pick.id)) pick,
    ].take(_shown).toList();
    _select(_picks!.firstOrNull);
  }

  void _select(Exercise? exercise) {
    setState(() => _selectedId = exercise?.id);
    widget.picked.value = (forId: widget.row.exerciseId, exercise: exercise);
  }

  @override
  Widget build(BuildContext context) {
    final picks = _picks;
    // The room three options take, so the row opens once.
    if (picks == null) return const SizedBox(height: 244);
    return RowSwapLayout(
      options: picks.isEmpty
          ? const NoSwapPicks()
          : ExerciseOptions(
              exercises: picks,
              gymId: widget.gymId,
              taken: const {},
              selectedId: _selectedId,
              onPress: _select,
            ),
      missing: widget.missing,
      onMore: widget.onMore,
      onKeep: widget.onKeep,
    );
  }
}
