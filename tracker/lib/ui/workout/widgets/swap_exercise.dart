import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/movement_picks.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';
import 'exercise_at_gym.dart';
import 'start_workout.dart';
import 'swap_parts.dart';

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
/// in the workout already. True when it was done. [fromTimed] says whether
/// the row's planned sets are seconds.
bool swapTo(
  BuildContext context,
  int fromId,
  Exercise to, {
  required bool fromTimed,
}) {
  final swapped = context.read<WorkoutCubit>().swapExercise(
    fromId,
    exerciseId: to.id,
    name: to.title,
    target: retargetFor(context, from: fromTimed, to: to.timed),
  );
  if (!swapped) {
    showFailureToast(
      context,
      '${to.title} is already in this workout',
      duration: const Duration(seconds: 3),
    );
  }
  return swapped;
}

/// Said of an exercise that is on another row ([takenIn]).
const takenInWorkout = 'Already in this workout';

/// The exercises on the rows of [state], other than [exerciseId]'s.
Set<int> takenIn(WorkoutState state, [int? exerciseId]) =>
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
    // A machine that cannot be compared: nothing to say about it here.
    if (atGym == null || atGym.incomparable) return '';
    final previous = atGym.previous;
    // Which variant it would be done on is not said yet.
    if (previous == null && atGym.asksVariant) return '';
    final timed = atGym.exercise?.timed ?? false;
    final top = previous?.topSet(timed: timed);
    // Done, but no set to name it by.
    if (previous != null &&
        previous.sets.isNotEmpty &&
        top == null &&
        carryOverLabel(previous) == null) {
      return 'Warm-ups only, ${agoLabel(previous.date)}';
    }
    if (previous == null || top == null) {
      return currentBlockIn(context) == null
          ? 'Not trained yet'
          : 'Not trained in this block yet';
    }
    final about = atGym.converted ? '≈ ' : '';
    final set =
        '$about${setLabel(context, top.weight, top.reps, timed: timed)}';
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
                ? const Text(takenInWorkout)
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
            ? 'No other exercise shares its movement here. Choose any '
                  'exercise, or edit one in the Exercises tab to add the '
                  'movement.'
            : 'No exercise in your library is marked as $movement. Choose any '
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
