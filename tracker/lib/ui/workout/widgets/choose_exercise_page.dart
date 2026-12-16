import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/services/movement_picks.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';
import 'exercise_at_gym.dart';
import 'exercise_page.dart';
import 'exercise_picker_page.dart';
import 'workout_dock.dart';

/// The page of the workout row [id] ([PlanExercise.exerciseId]): its sets,
/// or the choice of an exercise while its movement has none.
Widget workoutRowPage(int id) =>
    id < 0 ? ChooseExercisePage(slotId: id) : ExercisePage(exerciseId: id);

/// Chooses the exercise for a movement of the running workout: the ones
/// that fit it, the most done lately first (see [movementPicks]). A tap
/// selects one for the button to start, or starts it at once when Settings
/// say so. The exercise's own page then takes this one's place.
class ChooseExercisePage extends StatefulWidget {
  const ChooseExercisePage({super.key, required this.slotId});

  /// The row's [PlanExercise.exerciseId]: the movement's stand-in, or the
  /// exercise to choose another one for.
  final int slotId;

  @override
  State<ChooseExercisePage> createState() => _ChooseExercisePageState();
}

class _ChooseExercisePageState extends State<ChooseExercisePage> {
  /// Null until loaded.
  List<Exercise>? _picks;
  int? _selected;
  bool _didLoad = false;

  /// The page is on its way out: a second tap must not choose twice.
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  PlanExercise? _rowOf(WorkoutState state) {
    if (!state.isInProgress) return null;
    for (final exercise in state.plan) {
      if (exercise.exerciseId == widget.slotId) return exercise;
    }
    return null;
  }

  /// The exercises the workout already has on other rows.
  Set<int> _taken(WorkoutState state) =>
      {for (final e in state.plan) e.exerciseId, ...state.setsByExercise.keys}
        ..remove(widget.slotId);

  Future<void> _load() async {
    final state = context.read<WorkoutCubit>().state;
    final pattern = _rowOf(state)?.pattern;
    final repo = RepositoryScope.maybeOf(context);
    if (pattern == null || repo == null) {
      _picks = const [];
      return;
    }
    final (library, recent) = await (
      repo.exercises.getAll(),
      repo.sessions.getRecent(limit: movementPickWindow),
    ).wait;
    // What is done most is a habit, whatever training block it was in.
    final last = await repo.sessions.getPreviousPerformances([
      for (final exercise in library)
        if (exercise.movementPatterns.contains(pattern)) exercise.id,
    ]);
    if (!mounted) return;
    final picks = movementPicks(
      pattern,
      library: library,
      recent: recent,
      lastDone: {
        for (final MapEntry(:key, :value) in last.entries) key: value.date,
      },
    );
    final taken = _taken(state);
    setState(() {
      _picks = picks;
      _selected = widget.slotId > 0
          ? widget.slotId
          : picks.where((e) => !taken.contains(e.id)).firstOrNull?.id;
    });
  }

  void _choose(Exercise exercise) {
    if (_leaving) return;
    _leaving = true;
    final chosen = context.read<WorkoutCubit>().chooseExercise(
      widget.slotId,
      exerciseId: exercise.id,
      name: exercise.title,
    );
    if (!chosen) {
      _leaving = false;
      showFToast(
        context: context,
        title: Text('${exercise.title} is already in this workout'),
        duration: const Duration(seconds: 3),
      );
      return;
    }
    replaceWith<void>(context, ExercisePage(exerciseId: exercise.id));
  }

  Future<void> _browse() async {
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise != null && mounted) _choose(exercise);
  }

  /// The row left the workout, or the workout ended.
  void _close() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final oneTap = _oneTapIn(context);
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      // Once chosen, the row is the exercise's: this page leaves as it was.
      buildWhen: (_, _) => !_leaving,
      builder: (context, state) {
        final row = _rowOf(state);
        final pattern = row?.pattern;
        if (row == null || pattern == null) {
          _close();
          return const SizedBox.shrink();
        }
        final picks = _picks;
        final taken = _taken(state);
        final selected = picks
            ?.where((e) => e.id == _selected && !taken.contains(e.id))
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: CustomScrollView(
                slivers: <Widget>[
                  CustomAppBar(context, title: 'Choose an exercise'),
                  SliverToBoxAdapter(
                    child: MaxWidth(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _Movement(row: row),
                            const SizedBox(height: 14),
                            if (picks != null && picks.isEmpty)
                              _NoPicks(movement: pattern.inSentence),
                            for (final exercise in picks ?? const <Exercise>[])
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _Option(
                                  key: ValueKey('choose-${exercise.id}'),
                                  exercise: exercise,
                                  gymId: state.gymId,
                                  taken: taken.contains(exercise.id),
                                  selected: oneTap
                                      ? null
                                      : exercise.id == selected?.id,
                                  onPress: oneTap
                                      ? () => _choose(exercise)
                                      : () => setState(
                                          () => _selected = exercise.id,
                                        ),
                                ),
                              ),
                            if (picks != null)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FButton(
                                  variant: .ghost,
                                  mainAxisSize: .min,
                                  onPress: _browse,
                                  prefix: const Icon(FLucideIcons.search),
                                  child: const Text('Browse all exercises'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!oneTap && selected != null)
              WorkoutDock(
                child: AccentButton(
                  large: true,
                  label: 'Use ${selected.title}',
                  labelKey: selected.id,
                  onPress: () => _choose(selected),
                ),
              ),
          ],
        );
      },
    );
  }
}

bool _oneTapIn(BuildContext context) =>
    SettingsCubit.maybeOf(context) != null &&
    context.select((SettingsCubit cubit) => cubit.state.oneTapExercise);

/// The movement to choose for: its figure, its name and what it plans.
class _Movement extends StatelessWidget {
  const _Movement({required this.row});

  final PlanExercise row;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Row(
      children: <Widget>[
        MovementFigure(row.pattern!, size: 88),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                row.pattern!.label,
                style: theme.typography.body.xl.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                setsSummary([
                  for (final set in row.sets) SetTarget.fromPlanned(set),
                ]),
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NoPicks extends StatelessWidget {
  const _NoPicks({required this.movement});

  final String movement;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        'No exercise in your library is marked as $movement. Pick any '
        'exercise, or edit one in the Exercises tab to add the movement.',
        style: theme.typography.body.sm.copyWith(
          color: theme.colors.mutedForeground,
        ),
      ),
    );
  }
}

/// One exercise that fits, with last time's top set as it reads at this
/// gym. [selected] is null when a tap starts it at once.
class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.exercise,
    required this.gymId,
    required this.taken,
    required this.selected,
    required this.onPress,
  });

  final Exercise exercise;
  final int? gymId;

  /// On another row of this workout already.
  final bool taken;
  final bool? selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final on = selected ?? false;
    final Widget detail = taken
        ? Text('Already in this workout', style: muted)
        : WithExerciseAtGym(
            exerciseId: exercise.id,
            gymId: gymId,
            builder: (context, atGym) =>
                Text(_lastTime(context, atGym), style: muted),
          );
    return FTappable(
      selected: on,
      onPress: taken ? null : onPress,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.state),
        curve: Motion.enter,
        // The outline grows inward: what is inside stays in place.
        padding: EdgeInsets.all(on ? 11 : 12),
        decoration: BoxDecoration(
          color: theme.colors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: on ? theme.colors.primary : theme.colors.border,
            width: on ? 2 : 1,
          ),
        ),
        child: Row(
          children: <Widget>[
            if (selected != null) ...[
              _Radio(on: on, off: taken),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    exercise.title,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                      color: taken ? theme.colors.mutedForeground : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  detail,
                ],
              ),
            ),
            if (selected == null && !taken) ...[
              const SizedBox(width: 8),
              Icon(
                FLucideIcons.chevronRight,
                size: 18,
                color: theme.colors.mutedForeground,
              ),
            ],
          ],
        ),
      ),
    );
  }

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

class _Radio extends StatelessWidget {
  const _Radio({required this.on, required this.off});

  final bool on;

  /// Cannot be picked.
  final bool off;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: on
              ? colors.primary
              : colors.mutedForeground.withValues(alpha: off ? 0.3 : 0.7),
          width: on ? 6 : 1.5,
        ),
      ),
    );
  }
}
