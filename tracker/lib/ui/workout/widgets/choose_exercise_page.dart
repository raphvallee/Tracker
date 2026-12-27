import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'exercise_page.dart';
import 'swap_exercise.dart';
import 'swap_parts.dart';
import 'workout_dock.dart';
import 'workout_entries.dart';

/// The page of the row [id] ([PlanExercise.exerciseId]) of the workout
/// [state]: its sets, or the choice of an exercise while its movement has
/// none. A superset is done in turns, so each of its movements gets its
/// exercise first.
Widget workoutRowPage(WorkoutState state, int id) {
  final plan = state.plan;
  final index = plan.indexWhere((e) => e.exerciseId == id);
  if (index >= 0) {
    final run = plan.runOf(index);
    for (final row in [plan[index], ...plan.sublist(run.start, run.end)]) {
      if (row.isOpen) return ChooseExercisePage(slotId: row.exerciseId);
    }
  }
  return ExercisePage(exerciseId: id);
}

/// The page to go on with once [id] is chosen or swapped in: of a superset,
/// the exercise whose turn it is.
Widget _pageAfterChoosing(WorkoutState state, int id) {
  final entries = workoutEntries(state);
  final index = entries.indexWhere((e) => e.exercise.exerciseId == id);
  final due = index < 0
      ? null
      : dueIn(
          entries,
          entryRuns(entries).firstWhere((run) => run.contains(index)),
        );
  return workoutRowPage(
    state,
    due == null ? id : entries[due].exercise.exerciseId,
  );
}

/// Chooses the exercise for a row of the running workout: a movement's, or
/// what to do in the place of a planned exercise. The ones that fit come
/// with the most done lately first (see [readSwapPicks]). A tap selects one
/// for the button to start, or for a movement starts it at once when
/// Settings say so. The exercise's own page then takes this one's place.
class ChooseExercisePage extends StatefulWidget {
  const ChooseExercisePage({super.key, required this.slotId});

  /// The row's [PlanExercise.exerciseId]: the movement's stand-in, or the
  /// exercise to choose another one for.
  final int slotId;

  @override
  State<ChooseExercisePage> createState() => _ChooseExercisePageState();
}

class _ChooseExercisePageState extends State<ChooseExercisePage>
    with DataRefresh {
  /// Null until loaded.
  SwapPicks? _loaded;
  bool _failed = false;

  /// Numbers the reads: only the newest one is shown.
  int _reads = 0;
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

  Future<void> _load() async {
    final state = context.read<WorkoutCubit>().state;
    final row = _rowOf(state);
    final repo = RepositoryScope.maybeOf(context);
    if (row == null || repo == null) {
      _loaded = const SwapPicks();
      return;
    }
    final read = ++_reads;
    final SwapPicks loaded;
    try {
      loaded = await readSwapPicks(
        repo,
        exerciseId: widget.slotId,
        pattern: row.pattern,
        gymId: state.gymId,
      );
    } catch (error, stackTrace) {
      AppLog.error('swap-picks', error, stackTrace);
      // A failed refresh keeps the picks already shown.
      if (mounted && read == _reads) setState(() => _failed = true);
      return;
    }
    if (!mounted || read != _reads) return;
    final taken = takenIn(state, widget.slotId);
    bool offered(int? id) => loaded.picks.any((e) => e.id == id);
    setState(() {
      // Read again, what was picked stays picked.
      final keeps = _loaded != null && offered(_selected);
      _loaded = loaded;
      _failed = false;
      if (keeps) return;
      // A movement's exercise stays selected while the gym has it.
      _selected = offered(widget.slotId)
          ? widget.slotId
          : loaded.picks.where((e) => !taken.contains(e.id)).firstOrNull?.id;
    });
  }

  // An exercise created or edited, or one missing at the gym, changes what
  // fits; a finished workout what comes first.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
    repo.sessions.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    if (!_leaving) await _load();
  }

  void _choose(Exercise exercise) {
    if (_leaving) return;
    _leaving = true;
    if (!swapTo(
      context,
      widget.slotId,
      exercise,
      fromTimed: _loaded?.exercise?.timed ?? false,
    )) {
      _leaving = false;
      return;
    }
    replaceWith<void>(
      context,
      _pageAfterChoosing(context.read<WorkoutCubit>().state, exercise.id),
    );
  }

  Future<void> _browse() async {
    final exercise = await pushTo<Exercise>(
      context,
      ExercisePickerPage(
        taken: takenIn(context.read<WorkoutCubit>().state, widget.slotId),
        takenNote: takenInWorkout,
      ),
    );
    if (exercise != null && mounted) _choose(exercise);
  }

  /// The gym has the exercise after all: back to doing it.
  Future<void> _itIsHere(int gymId) async {
    if (_leaving) return;
    _leaving = true;
    final saved = await tryWrite(
      context,
      'gym-availability',
      () => setExerciseAvailable(
        context,
        gymId: gymId,
        exerciseId: widget.slotId,
        available: true,
      ),
    );
    if (!mounted) return;
    if (!saved) {
      setState(() => _leaving = false);
      return;
    }
    replaceWith<void>(
      context,
      _pageAfterChoosing(context.read<WorkoutCubit>().state, widget.slotId),
    );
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
    final oneTapMovements = _oneTapIn(context);
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      // Once chosen, the row is the exercise's: this page leaves as it was.
      buildWhen: (_, _) => !_leaving,
      builder: (context, state) {
        final row = _rowOf(state);
        if (row == null) {
          _close();
          return const SizedBox.shrink();
        }
        final pattern = row.pattern;
        final oneTap = oneTapMovements && pattern != null;
        final loaded = _loaded;
        final picks = loaded?.picks;
        final gymId = state.gymId;
        final taken = takenIn(state, widget.slotId);
        final selected = picks
            ?.where((e) => e.id == _selected && !taken.contains(e.id))
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: CustomScrollView(
                slivers: <Widget>[
                  CustomAppBar(context, title: ExercisePickerPage.title),
                  SliverToBoxAdapter(
                    child: MaxWidth(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (pattern != null || loaded != null)
                              _Movement(
                                row: row,
                                pattern:
                                    pattern ??
                                    loaded
                                        ?.exercise
                                        ?.movementPatterns
                                        .firstOrNull,
                              ),
                            const SizedBox(height: 14),
                            if (loaded != null &&
                                loaded.missing &&
                                gymId != null)
                              _NotHere(
                                gymName: state.gymName ?? 'this gym',
                                onHere: () => _itIsHere(gymId),
                              ),
                            if (_failed && loaded == null)
                              LoadError(
                                message: 'Could not load the exercises.',
                                onRetry: _load,
                              ),
                            if (picks != null && picks.isEmpty)
                              NoSwapPicks(movement: pattern?.inSentence),
                            ExerciseOptions(
                              exercises: picks ?? const [],
                              gymId: gymId,
                              taken: taken,
                              selectedId: selected?.id,
                              oneTap: oneTap,
                              onPress: oneTap
                                  ? _choose
                                  : (e) => setState(() => _selected = e.id),
                            ),
                            if (picks != null || _failed)
                              QuietAction(
                                icon: FLucideIcons.search,
                                label: 'Browse all exercises',
                                onPress: _browse,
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

/// The gym does not have the exercise, with a way to say it does.
class _NotHere extends StatelessWidget {
  const _NotHere({required this.gymName, required this.onHere});

  final String gymName;
  final VoidCallback onHere;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    decoration: BoxDecoration(
      color: context.theme.colors.muted,
      borderRadius: BorderRadius.circular(10),
    ),
    child: SwapNotice(
      icon: missingIcon,
      text: 'Not at $gymName',
      action: 'It is here',
      onPress: onHere,
    ),
  );
}

/// What to choose for: the movement's figure and name ([pattern], null when
/// the exercise to replace has none), what it replaces and what is planned.
class _Movement extends StatelessWidget {
  const _Movement({required this.row, required this.pattern});

  final PlanExercise row;
  final MovementPattern? pattern;

  @override
  Widget build(BuildContext context) => SwapHeader(
    pattern: pattern,
    title: pattern?.label ?? row.name,
    details: [
      if (row.pattern == null && pattern != null) 'Replaces ${row.name}',
      if (row.sets.isNotEmpty)
        setsSummary([
          for (final set in row.sets) SetTarget.fromPlanned(set),
        ], timed: isTimedExercise(context, row.exerciseId)),
    ],
  );
}
