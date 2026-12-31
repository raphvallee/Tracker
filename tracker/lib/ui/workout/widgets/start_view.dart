import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/split_rotation.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/notice_strip.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/superset_frame.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/widgets/new_split_sheet.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';
import 'gym_picker.dart';
import 'plan_bar.dart';
import 'start_workout.dart';
import 'swap_parts.dart';
import 'workout_dock.dart';

/// An exercise as a day plans it: its id, and the variant it asks for.
typedef _Planned = (int exerciseId, int? variantId);

/// The Workout tab before a workout: the split's name, whose sheet trains
/// from another split or from a free workout, then the split's days in a
/// row, the one that is up next opened with its plan (a tap on another day
/// opens that one in its place). Start is docked at the bottom, over the gym
/// the workout starts at, and starts the day that is open.
class StartView extends StatefulWidget {
  const StartView({super.key});

  @override
  State<StartView> createState() => _StartViewState();
}

class _StartViewState extends State<StartView> with BuildsWhenSeen, NewDay {
  final List<StreamSubscription<Object?>> _subscriptions = [];
  List<WorkoutSplit>? _splits;
  StreamSubscription<List<WorkoutSplit>>? _splitsSubscription;
  bool _splitsFailed = false;
  List<SplitDayVisit> _visits = const [];
  List<Gym> _gyms = const [];
  Map<int, String> _names = const {};

  Map<int, Exercise> _exercises = const {};

  /// Exercises held for a time: their sets and targets read as times.
  Set<int> _timed = const {};
  bool _didLoad = false;

  /// The split shown in place of the current one, picked from the split
  /// sheet: for this visit of the tab, the current split stays what it is.
  int? _shownSplitId;

  /// The day opened in place of the one that is up next, in the split it was
  /// picked in.
  ({int splitId, int dayId})? _pickedDay;

  /// Last session's sets by exercise and the variant asked for: the plan's
  /// "Last 70 kg × 8".
  Map<_Planned, LastTime> _last = const {};

  /// The gym [_last] was read for.
  int? _lastGymId;
  final Set<_Planned> _lastAsked = {};

  /// The block (and unit) the cached visits and last performances were
  /// read for, so a block change reloads them instead of showing stale
  /// out-of-block data.
  TrainingBlock? _scopedBlock;
  WeightUnit? _scopedUnit;

  /// "Last done today" and the day chips are worded for the day they are
  /// built on.
  @override
  void onNewDay() => setWhenSeen();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _scopedBlock = currentBlockIn(context);
    _scopedUnit = weightUnitOf(context);
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) {
      _splits = const [];
      return;
    }
    unawaited(_watchSplits());
    _subscriptions
      ..add(
        repo.gyms.watchAll().listen((gyms) => setWhenSeen(() => _gyms = gyms)),
      )
      ..add(
        repo.exercises.watchAll().listen(
          (exercises) => setWhenSeen(() {
            _names = {
              for (final exercise in exercises) exercise.id: exercise.title,
            };
            _exercises = {
              for (final exercise in exercises) exercise.id: exercise,
            };
            // Its machines may have changed.
            _lastAsked.clear();
            _timed = {
              for (final exercise in exercises)
                if (exercise.timed) exercise.id,
            };
          }),
        ),
      )
      ..add(
        repo.sessions.watchChanges().listen((_) {
          // What was done last may have changed with the sessions.
          _lastAsked.clear();
          _loadVisits();
        }),
      );
    _loadVisits();
  }

  /// Done once the first read has worked or failed.
  Future<void> _watchSplits() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final first = Completer<void>();
    void answered() {
      if (!first.isCompleted) first.complete();
    }

    unawaited(_splitsSubscription?.cancel());
    _splitsSubscription = repo.splits.watchAll().listen(
      (splits) {
        setWhenSeen(() {
          _splits = [...splits]..sort((a, b) => a.order.compareTo(b.order));
          _splitsFailed = false;
        });
        answered();
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLog.error('start-splits', error, stackTrace);
        setWhenSeen(() => _splitsFailed = true);
        answered();
      },
    );
    await first.future;
  }

  Future<void> _loadVisits() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final block = _scopedBlock;
    // Rotation follows the block: a fresh block starts the split again.
    final visits = await repo.sessions.since(block?.start).getSplitVisits();
    if (!mounted || _scopedBlock != block) return;
    setWhenSeen(() {
      _visits = visits;
    });
  }

  static _Planned _planned(PlanExercise exercise) =>
      (exercise.exerciseId, exercise.plannedVariant);

  /// Loads what [exercises] did last time inside the block (or carried
  /// over from before it), once per exercise per block.
  void _ensureLast(Iterable<_Planned> exercises, int? gymId) {
    if (gymId != _lastGymId) {
      _lastGymId = gymId;
      _lastAsked.clear();
    }
    final missing = [
      for (final exercise in exercises)
        if (_lastAsked.add(exercise)) exercise,
    ];
    if (missing.isEmpty) return;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final block = _scopedBlock;
    final unit = _scopedUnit ?? weightUnitOf(context);
    Future.wait([
      for (final (id, variantId) in missing)
        lastTimeAt(
          repo,
          id,
          exercise: _exercises[id],
          gymId: gymId,
          planned: variantId,
          block: block,
          unit: unit,
        ),
    ]).then((read) {
      if (!mounted || _scopedBlock != block || _lastGymId != gymId) return;
      final found = {for (final (i, last) in read.indexed) missing[i]: last};
      setWhenSeen(
        () => _last = {
          for (final MapEntry(:key, :value) in _last.entries)
            if (!missing.contains(key)) key: value,
          ...found,
        },
      );
    });
  }

  @override
  void dispose() {
    unawaited(_splitsSubscription?.cancel());
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  Future<void> _pickGym(BuildContext context) async {
    final cubit = context.read<WorkoutCubit>();
    final picked = await showGymPicker(
      context,
      _gyms,
      currentId: startGymOf(_gyms, cubit.state.nextGymId)?.id,
      oneWorkoutOnly: true,
    );
    // Begun meanwhile, the workout has its gym: this would be the next one's.
    if (picked is Gym && !cubit.state.isInProgress) cubit.pickNextGym(picked);
  }

  /// The split on screen with its rotation: [current], unless another one
  /// was picked from the split sheet.
  UpNext? _shownOf(List<WorkoutSplit> splits, UpNext? current) {
    if (current == null) return null;
    for (final split in splits) {
      if (split.id == _shownSplitId && split.id != current.split.id) {
        return upNext([split], _visits);
      }
    }
    return current;
  }

  /// The day that is open: the one picked in the row, else the one up next.
  int? _dayOf(UpNext? shown) {
    final picked = _pickedDay;
    if (shown == null || shown.dayIndex == null) return null;
    final at = picked == null || picked.splitId != shown.split.id
        ? -1
        : shown.split.splitDays.indexWhere((day) => day.id == picked.dayId);
    return at < 0 ? shown.dayIndex : at;
  }

  @override
  Widget build(BuildContext context) {
    // Listening to the block reloads the scoped reads when it changes.
    final block = currentBlockIn(context, listen: true);
    final unit = weightUnitOf(context);
    if (_didLoad && (block != _scopedBlock || unit != _scopedUnit)) {
      _scopedBlock = block;
      _scopedUnit = unit;
      _lastAsked.clear();
      _last = const {};
      _loadVisits();
    }
    final splits = _splits;
    if (splits == null) {
      return CustomScrollView(
        slivers: <Widget>[
          _header(context),
          if (_splitsFailed)
            SliverToBoxAdapter(
              child: MaxWidth(
                child: _inset(
                  LoadError(what: 'your splits', onRetry: _watchSplits),
                  top: 4,
                ),
              ),
            ),
        ],
      );
    }
    return _withCurrentSplit((currentSplitId) {
      final current = splits.isEmpty
          ? null
          : upNext(splits, _visits, currentSplitId: currentSplitId);
      final shown = _shownOf(splits, current);
      final dayIndex = _dayOf(shown);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: CustomScrollView(
              slivers: <Widget>[
                _header(context),
                SliverToBoxAdapter(
                  child: MaxWidth(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (shown == null || current == null)
                            _inset(const _FirstRun(), top: 4)
                          else ...[
                            _inset(
                              _SplitName(
                                title: shown.split.title,
                                onPress: () => _pickSplit(
                                  context,
                                  splits,
                                  currentId: current.split.id,
                                  shownId: shown.split.id,
                                ),
                              ),
                            ),
                            if (dayIndex == null)
                              _inset(_NoDays(split: shown.split), top: 6)
                            else ...[
                              _DayRail(
                                key: ValueKey('day-rail-${shown.split.id}'),
                                split: shown.split,
                                due: shown.dayIndex!,
                                selected: dayIndex,
                                lastDone: shown.lastDone,
                                onSelect: (day) => setState(
                                  () => _pickedDay = (
                                    splitId: shown.split.id,
                                    dayId: shown.split.splitDays[day].id,
                                  ),
                                ),
                              ),
                              // Another day's plan crossfades in, the room
                              // moving once to its height.
                              _inset(
                                LaterFrame(
                                  frames: 1,
                                  child: AnimatedSwap(
                                    child: KeyedSubtree(
                                      key: ValueKey(
                                        'day-plan-${shown.split.id}-$dayIndex',
                                      ),
                                      child: _dayPlan(
                                        context,
                                        shown.split,
                                        dayIndex,
                                      ),
                                    ),
                                  ),
                                ),
                                top: 14,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _undoEnd(context),
          LaterFrame(frames: 2, child: _dock(context, shown, dayIndex)),
        ],
      );
    });
  }

  /// The pinned title.
  Widget _header(BuildContext context) =>
      CustomAppBar(context, title: 'Workout');

  /// The page's side margin: everything keeps it but the row of days, which
  /// runs to the screen edges.
  Widget _inset(Widget child, {double top = 0}) =>
      Padding(padding: EdgeInsets.fromLTRB(16, top, 16, 0), child: child);

  /// Right above Start: the workout that just ended with nothing logged, and
  /// Undo to carry on with it.
  Widget _undoEnd(BuildContext context) {
    final cubit = context.read<WorkoutCubit>();
    return BlocSelector<WorkoutCubit, WorkoutState, EndedEmpty?>(
      selector: (state) => state.endedEmpty,
      builder: (context, ended) {
        final title = ended?.name ?? '';
        return NoticeStrip(
          onDismiss: cubit.forgetEmptyEnd,
          notice: ended == null
              ? null
              : Notice(
                  id: ended,
                  title: '$title ended',
                  detail: 'Nothing was logged',
                  actionLabel: 'Undo',
                  actionSemantics: 'Undo, carry on with $title',
                  onAction: cubit.undoEmptyEnd,
                  live: true,
                ),
        );
      },
    );
  }

  /// What the dock says for the day [title]. With little room a long name
  /// would shrink to the smallest words on the page: the day is named right
  /// above, so the button says what it does.
  static String _startLabel(BuildContext context, String title) {
    final label = 'Start $title';
    return isTightOf(context) && label.length > 20 ? 'Start workout' : label;
  }

  /// The one next step: start the day that is open, or with no day to
  /// start, a free workout. The gym it starts at sits right above.
  Widget _dock(BuildContext context, UpNext? shown, int? dayIndex) {
    return BlocSelector<WorkoutCubit, WorkoutState, int?>(
      selector: (state) => state.nextGymId,
      builder: (context, nextGymId) {
        final gym = startGymOf(_gyms, nextGymId);
        return WorkoutDock(
          above: gym == null
              ? null
              : _GymLine(name: gym.name, onPress: () => _pickGym(context)),
          child: shown == null || dayIndex == null
              ? AccentButton(
                  large: true,
                  prefix: FLucideIcons.play,
                  label: 'Start free workout',
                  labelKey: 'start-empty',
                  onPress: () => startFreeWorkout(context),
                )
              : AccentButton(
                  large: true,
                  prefix: FLucideIcons.play,
                  label: _startLabel(
                    context,
                    shown.split.splitDays[dayIndex].title,
                  ),
                  labelKey: ('start', shown.split.id, dayIndex),
                  onPress: () => startSplitDay(
                    context,
                    split: shown.split,
                    dayIndex: dayIndex,
                    names: _names,
                  ),
                ),
        );
      },
    );
  }

  Widget _withCurrentSplit(Widget Function(int? currentSplitId) builder) {
    if (SettingsCubit.maybeOf(context) == null) return builder(null);
    return WhenSeen<SettingsCubit, SettingsState, int?>(
      select: (settings) => settings.currentSplitId,
      builder: (context, currentSplitId) => builder(currentSplitId),
    );
  }

  /// The open day: its name, when it was last done and how long it took,
  /// the shape of its plan as a bar, then its exercises with what they ask
  /// for and what each did last time.
  Widget _dayPlan(BuildContext context, WorkoutSplit split, int dayIndex) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final day = split.splitDays[dayIndex];
    final plan = planOf(
      split,
      dayIndex,
      _names,
      fallback: defaultSetTargetOf(context),
    );
    final figures = plan.any((exercise) => exercise.isOpen);
    final working = [
      for (final exercise in plan)
        exercise.sets.where((set) => !set.isWarmup).length,
    ];
    final sets = working.fold(0, (total, count) => total + count);
    final visit = lastVisitOf(split, day.id, _visits);
    final length = visit?.duration;
    final facts = visit == null
        ? 'Not trained yet'
        : 'Last trained ${agoLabel(visit.startTime)}'
              '${length == null ? '' : ', in ${lengthLabel(length)}'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          day.title,
          style: theme.typography.body.xl2.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
          maxLines: isTightOf(context) ? 3 : 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(facts, style: muted),
        if (plan.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('No exercises yet. Add some in Splits.', style: muted),
          )
        else ...[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: PlanBar(
                  segments: [
                    for (final (i, count) in working.indexed)
                      PlanSegment(
                        sets: count,
                        joinsPrevious: i > 0 && plan[i - 1].supersetWithNext,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(plural('set', sets), style: muted),
            ],
          ),
          const SizedBox(height: 6),
          // Last time's weights read as at the gym the workout starts at.
          BlocSelector<WorkoutCubit, WorkoutState, int?>(
            selector: (state) => state.nextGymId,
            builder: (context, nextGymId) {
              final gym = startGymOf(_gyms, nextGymId);
              _ensureLast([
                for (final exercise in plan)
                  if (!exercise.isOpen) _planned(exercise),
              ], gym?.id);
              final unit = weightUnitOf(context);
              final last = [
                for (final exercise in plan)
                  _last[_planned(exercise)]?.readAt(
                    _exercises[exercise.exerciseId],
                    _gyms,
                    unit,
                  ),
              ];
              // What the gym does not have says so until the workout gets to
              // it.
              Widget row(int i, {required bool line}) =>
                  gym != null &&
                      gym.unavailableExercises.contains(plan[i].exerciseId)
                  ? MissingExerciseRow(
                      name: plan[i].name,
                      reason: 'Not at ${gym.name}',
                      leadingWidth: figures ? 40 : 24,
                    )
                  : _exerciseRow(
                      context,
                      i,
                      plan[i],
                      logged: last[i]?.logged,
                      previous: last[i]?.previous,
                      conversion: last[i]?.conversion,
                      line: line,
                      figures: figures,
                    );
              final runs = plan.runs;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (gym != null &&
                      last.any((time) => time?.conversion?.isKnown ?? false))
                    _ConvertedNote(gym: gym.name),
                  for (final (n, run) in runs.indexed)
                    if (run.isSuperset)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: SupersetFrame(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(9, 5, 9, 1),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                for (var i = run.start; i < run.end; i++)
                                  row(i, line: i < run.last),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      row(
                        run.start,
                        line: n < runs.length - 1 && !runs[n + 1].isSuperset,
                      ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _exerciseRow(
    BuildContext context,
    int index,
    PlanExercise exercise, {
    required PreviousPerformance? logged,
    required PreviousPerformance? previous,
    required GymConversion? conversion,
    required bool line,
    required bool figures,
  }) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final timed = _timed.contains(exercise.exerciseId);
    final top = logged?.topSet(timed: timed);
    final carried = carryOverLabel(logged);
    final here = top == null || conversion == null || !conversion.isKnown
        ? null
        : convertedLoad(conversion, top.weight, weightUnitOf(context));
    // Beside a name in large text the plan leaves it a word per line.
    final under = isTightOf(context);
    final sets = Text(_compactSets(exercise, timed: timed), style: muted);
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: line
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.colors.border)),
            )
          : null,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: figures ? 40 : 24,
            child: exercise.isOpen
                ? MovementFigure(exercise.pattern!, size: 40)
                : Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                NameText(
                  exercise.name,
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (under) sets,
                if (exercise.isOpen)
                  Text('You choose the exercise', style: muted)
                else if (top != null && here != null) ...[
                  Text(
                    carried == null
                        ? 'Last ≈ ${formatWeight(context, here)} × '
                              '${formatReps(top.reps)}'
                        : '≈ ${formatWeight(context, here)} × '
                              '${formatReps(top.reps)}',
                    style: muted,
                  ),
                  Text(
                    carried == null
                        ? '${formatWeight(context, top.weight)} '
                              '${conversion!.from.phrase}'
                        : '$carried, ${formatWeight(context, top.weight)} '
                              '${conversion!.from.phrase}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ] else if (logged != null && previous == null) ...[
                  // Another gym's machine, not measured against this one:
                  // its weight says nothing here, so nothing shows.
                ] else if (top != null && carried != null) ...[
                  Text(
                    setLabel(context, top.weight, top.reps, timed: timed),
                    style: muted,
                  ),
                  Text(carried, style: muted),
                ] else if (top != null)
                  Text(
                    'Last '
                    '${setLabel(context, top.weight, top.reps, timed: timed)}',
                    style: muted,
                  ),
              ],
            ),
          ),
          if (!under) ...[const SizedBox(width: 12), sets],
        ],
      ),
    );
  }

  /// The split sheet: which split's days this tab shows, and last of all a
  /// free workout. Picking a split moves the tab, not the current split.
  Future<void> _pickSplit(
    BuildContext context,
    List<WorkoutSplit> saved, {
    required int currentId,
    required int shownId,
  }) async {
    // Listed as the Splits tab lists them: most recently used first.
    final settings = SettingsCubit.maybeOf(context)?.state;
    final splits = splitsByLastUsed(
      saved,
      _visits,
      currentSplitId: settings?.currentSplitId,
      usedAt: settings?.splitsUsedAt ?? const {},
    );
    final picked = await showFSheet<int>(
      context: context,
      side: .btt,
      useRootNavigator: true,
      mainAxisMaxRatio: 0.85,
      builder: (sheetContext) {
        final theme = sheetContext.theme;
        final accents = TrackerAccents.of(sheetContext);
        return SheetSurface(
          scrollable: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Train from',
                style: theme.typography.body.lg.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              ItemCard(
                divider: .full,
                children: <FItem>[
                  for (final split in splits)
                    FItem(
                      key: ValueKey('train-from-${split.id}'),
                      title: NameText(split.title),
                      subtitle: Text(
                        split.id == currentId
                            ? 'Current split, '
                                  '${plural('day', split.splitDays.length)}'
                            : plural('day', split.splitDays.length),
                      ),
                      suffix: split.id == shownId
                          ? AppIcon(FLucideIcons.check, color: accents.live)
                          : null,
                      selected: split.id == shownId,
                      onPress: () => Navigator.of(sheetContext).pop(split.id),
                    ),
                  FItem(
                    key: const ValueKey('train-from-empty'),
                    title: const NameText(freeWorkoutName),
                    subtitle: const NameText('Choose exercises as you go'),
                    onPress: () async {
                      Navigator.of(sheetContext).pop();
                      // A slow Start may have begun its workout meanwhile.
                      if (context.mounted) await startFreeWorkout(context);
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() {
      _shownSplitId = picked;
      _pickedDay = null;
    });
  }
}

/// Says the machines' last times are converted for the gym the workout
/// starts at.
class _ConvertedNote extends StatelessWidget {
  const _ConvertedNote({required this.gym});

  final String gym;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: theme.colors.muted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(
              FLucideIcons.arrowRightLeft,
              size: 14,
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'At $gym, machine and cable weights are converted from the '
              'machine you last did them on.',
              style: theme.typography.body.xs,
            ),
          ),
        ],
      ),
    );
  }
}

/// "4 × 8-12" for an exercise whose working sets share a target, else its
/// working set count.
String _compactSets(PlanExercise exercise, {required bool timed}) {
  final working = [
    for (final set in exercise.sets)
      if (!set.isWarmup) SetTarget.fromPlanned(set),
  ];
  if (working.isEmpty) return '';
  return working.every((target) => target.sameReps(working.first))
      ? '${working.length} × '
            '${timed ? working.first.timeLabel : working.first.label}'
      : plural('set', working.length);
}

/// The split the days below belong to. A tap opens the sheet to train from
/// another split, or from a free workout.
class _SplitName extends StatelessWidget {
  const _SplitName({required this.title, required this.onPress});

  final String title;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = NameText(
      title,
      style: theme.typography.body.xs.copyWith(
        fontWeight: FontWeight.w600,
        // Two lines of it stand closer together.
        height: isTightOf(context) ? 1.2 : null,
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: FTappable(
        semanticsLabel: 'Split: $title. Choose what to train from',
        onPress: onPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                // Clear of the days under it when the name takes two lines.
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: name,
                ),
              ),
              const SizedBox(width: 4),
              AppIcon(
                FLucideIcons.chevronDown,
                size: 14,
                color: theme.colors.mutedForeground,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The split's days in rotation order, one chip each: the day that is up
/// next says so, the others say when they were last done. A tap opens a
/// day below. Days that do not fit scroll sideways, a cut-off chip at the
/// edge showing there are more; the row opens on the day that is open.
class _DayRail extends StatefulWidget {
  const _DayRail({
    super.key,
    required this.split,
    required this.due,
    required this.selected,
    required this.lastDone,
    required this.onSelect,
  });

  final WorkoutSplit split;

  /// The day that is up next.
  final int due;

  /// The day that is open.
  final int selected;
  final Map<int, DateTime> lastDone;
  final ValueChanged<int> onSelect;

  @override
  State<_DayRail> createState() => _DayRailState();
}

class _DayRailState extends State<_DayRail> {
  static const _gap = 6.0;
  static const _margin = 16.0;
  static const _minChip = 90.0;

  /// How much of the first chip that does not fit stays in view.
  static const _peek = 0.12;

  final _controller = ScrollController();
  List<GlobalKey> _keys = const [];

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(covariant _DayRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _reveal(animate: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Scrolls the row, and only the row, to the open day.
  void _reveal({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (widget.selected >= _keys.length) return;
      final chip = _keys[widget.selected].currentContext?.findRenderObject();
      if (chip == null) return;
      _controller.position.ensureVisible(
        chip,
        alignment: 0.5,
        duration: animate ? Motion.of(context, Motion.state) : Duration.zero,
        curve: Motion.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.split.splitDays;
    if (_keys.length != days.length) {
      _keys = [for (final _ in days) GlobalKey()];
    }
    // Large text needs wider chips for the same words.
    final minChip = MediaQuery.textScalerOf(context).scale(_minChip);
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = days.length;
        final room = constraints.maxWidth - _margin * 2 - _gap * (count - 1);
        final fits = room / count >= minChip;
        // When they do not fit: as many whole chips as there is room for,
        // plus a sliver of the next one.
        final whole =
            ((constraints.maxWidth - _margin - _peek * minChip) /
                    (minChip + _gap))
                .floor()
                .clamp(1, count);
        final width = fits
            ? room / count
            : (constraints.maxWidth - _margin - _gap * whole) / (whole + _peek);
        return SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          physics: fits ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.symmetric(horizontal: _margin),
          child: Row(
            children: <Widget>[
              for (final (i, day) in days.indexed) ...[
                if (i > 0) const SizedBox(width: _gap),
                SizedBox(
                  key: _keys[i],
                  width: width,
                  child: _DayChip(
                    title: day.title,
                    isDue: i == widget.due,
                    isSelected: i == widget.selected,
                    lastDone: widget.lastDone[day.id],
                    onPress: () => widget.onSelect(i),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.title,
    required this.isDue,
    required this.isSelected,
    required this.lastDone,
    required this.onPress,
  });

  final String title;
  final bool isDue;
  final bool isSelected;
  final DateTime? lastDone;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final last = lastDone;
    final when = isDue
        ? 'Up next'
        : last == null
        ? 'Not trained yet'
        : _capitalized(agoLabel(last));
    return FTappable(
      semanticsLabel: '$title, ${when.toLowerCase()}',
      selected: isSelected,
      onPress: onPress,
      // The outline moves to the picked day as the rail scrolls to it.
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.state),
        curve: Motion.enter,
        constraints: const BoxConstraints(minHeight: 50),
        // The outline grows inward: the text stays where it is.
        padding: EdgeInsets.symmetric(
          horizontal: isSelected ? 9 : 10,
          vertical: isSelected ? 4 : 5,
        ),
        decoration: BoxDecoration(
          color: theme.colors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? accents.live : theme.colors.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
            Text(
              when,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.xs.copyWith(
                fontSize: 11,
                height: 1.3,
                color: isDue ? accents.live : theme.colors.mutedForeground,
                fontWeight: isDue ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _capitalized(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// The gym the workout starts at, as a fact that can be corrected: the name
/// and Change. Nothing asks for it; home is assumed.
class _GymLine extends StatelessWidget {
  const _GymLine({required this.name, required this.onPress});

  final String name;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final style = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
    );
    return FTappable(
      semanticsLabel: 'Gym: $name. Change gym',
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: <Widget>[
            const AppIcon(FLucideIcons.mapPin, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Change',
              style: style.copyWith(color: theme.colors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoDays extends StatelessWidget {
  const _NoDays({required this.split});

  final WorkoutSplit split;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '${split.title} has no days yet',
              style: theme.typography.body.md.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add days like Push, Pull and Legs, and the next one will be '
              'waiting here.',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 12),
            AppButton.secondary(
              label: 'Add days in Splits',
              onPress: () => HomePageSingleton().changeTab(TabName.splits),
            ),
          ],
        ),
      ),
    );
  }
}

class _FirstRun extends StatelessWidget {
  const _FirstRun();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    for (final (i, day) in [
                      'Push',
                      'Pull',
                      'Legs',
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(child: _DayTile(label: day)),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Plan your split',
                  style: theme.typography.body.xl.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'A split is your training plan, broken into days like '
                  'Push, Pull and Legs. Plan one and the day you are due '
                  'will be waiting here.',
                  style: theme.typography.body.xs.copyWith(color: muted),
                ),
                const SizedBox(height: 14),
                AppButton.secondary(
                  label: 'Plan a split',
                  onPress: () {
                    HomePageSingleton().changeTab(TabName.splits);
                    showNewSplitSheet(context);
                  },
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            'Or just train: start a free workout and add exercises as '
            'you go.',
            textAlign: TextAlign.center,
            style: theme.typography.body.xs.copyWith(color: muted),
          ),
        ),
      ],
    );
  }
}

/// One dashed placeholder day of the first-run split illustration.
class _DayTile extends StatelessWidget {
  const _DayTile({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return CustomPaint(
      painter: DashedOutline(
        color: theme.colors.tint(theme.colors.mutedForeground, 0.6),
      ),
      child: SizedBox(
        height: 52,
        child: Center(
          child: Text(
            label,
            style: theme.typography.body.xs.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colors.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}
