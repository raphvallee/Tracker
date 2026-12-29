import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/superset_layout.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/superset_order.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/decimal_input_formatter.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/effort_sheet.dart';
import 'package:tracker/ui/core/ui/effort_strip.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/hold_entry.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/notice_strip.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/set_note.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/slide_up_panel.dart';
import 'package:tracker/ui/core/ui/step_button.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_confirmation.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/utils/decimal_input.dart';
import 'package:tracker/utils/duration_input.dart';
import 'package:tracker/utils/form_validators.dart';

import 'block_previous.dart';
import 'choose_exercise_page.dart';
import 'elapsed_clock.dart';
import 'exercise_at_gym.dart';
import 'finish_workout.dart';
import 'gym_conversion_card.dart';
import 'hold_clock.dart';
import 'machine_picker.dart';
import 'machine_setup.dart';
import 'personal_best.dart';
import 'plan_bar.dart';
import 'rest_time.dart';
import 'set_comparison.dart';
import 'set_row_motion.dart';
import 'slide_track.dart';
import 'start_workout.dart';
import 'swap_exercise.dart';
import 'swap_parts.dart';
import 'variant_picker.dart';
import 'workout_dock.dart';
import 'workout_entries.dart';

/// One exercise of the running workout on its own page: where it sits in the
/// workout, a row per set with weight and reps side by side (last time's
/// values small under each), the set being done opened up with steppers and
/// its rating, and the next step docked in thumb reach: Log, then Next, then
/// Finish.
///
/// An exercise of a superset opens the superset's page: the sets of all its
/// exercises, done in turns, as one list or a tab per exercise
/// ([SupersetLayout]).
class ExercisePage extends StatefulWidget {
  const ExercisePage({super.key, required this.exerciseId});

  final int exerciseId;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  bool _closing = false;

  /// The exercises the page opened on.
  String? _openedWith;

  /// The exercise shown, or one of the superset shown:
  /// [ExercisePage.exerciseId] until it is swapped for another one, which the
  /// page then turns into.
  late int _exerciseId = widget.exerciseId;

  /// The exercise left the workout, or the workout ended: leave its page.
  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) closeOwnRoute(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      // The page wrote what is typed: it shows it already.
      buildWhen: (a, b) => !a.sameButTyped(b),
      builder: (context, state) {
        final entries = state.isInProgress
            ? workoutEntries(state)
            : const <WorkoutEntry>[];
        final index = entries.indexWhere(
          (entry) => entry.exercise.exerciseId == _exerciseId,
        );
        if (index < 0) {
          _close();
          return const SizedBox.shrink();
        }
        final run = entryRuns(entries).firstWhere((run) => run.contains(index));
        // A superset is opened once each of its movements has an exercise.
        final members = [
          for (var i = run.start; i < run.end; i++)
            if (i == index || !entries[i].exercise.isOpen) entries[i],
        ];
        final shown = [for (final entry in members) entry.exercise.exerciseId]
            .join(',');
        _openedWith ??= shown;
        // Last time's sets come as they read at this workout's gym.
        Widget page(SettingsState settings) => KeyedSubtree(
          key: ValueKey(shown),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: maxRowTextScale,
            child: _WithExercisesAtGym(
              entries: members,
              gymId: state.gymId,
              builder: (context, loaded) => _ExerciseBody(
                openedOn: _exerciseId,
                fadesIn: shown != _openedWith && !Motion.reduced(context),
                lanes: [
                  for (final (i, entry) in members.indexed)
                    (
                      entry: entry,
                      atGym: loaded[i].atGym?.beside(entry.exercise),
                      bests: loaded[i].bests,
                    ),
                ],
                run: run,
                entries: entries,
                next: nextEntryAfter(entries, index),
                title: state.name,
                isPlan: state.planTitle != null,
                startTime: state.startTime ?? DateTime.now(),
                keepsEnd: state.keepsEndTime,
                endTime: state.endTime,
                lastSetAt: state.lastSetAt,
                hold: state.hold,
                rest: restTimerLength(state, settings),
                prefill: settings.prefillSets,
                entryMode: settings.numberEntry,
                effort: settings.effortScale,
                layout: settings.supersetLayout,
                onTurnInto: (id) => setState(() => _exerciseId = id),
              ),
            ),
          ),
        );
        // A swap turns the page into the other exercise's, a superset taken
        // apart into the page of the one being done.
        Widget body(SettingsState settings) => AnimatedSwitcher(
          duration: Motion.of(context, Motion.state),
          switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
          switchOutCurve: const Interval(0.7, 1),
          // One tree for both, so the page left fades as it stands instead of
          // being made again.
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: <Widget>[
              for (final page in [...previous, ?current])
                IgnorePointer(
                  key: page.key,
                  ignoring: page != current,
                  child: ExcludeSemantics(
                    excluding: page != current,
                    child: page,
                  ),
                ),
            ],
          ),
          child: page(settings),
        );
        if (SettingsCubit.maybeOf(context) == null) {
          return body(SettingsState());
        }
        return BlocBuilder<SettingsCubit, SettingsState>(
          buildWhen: (a, b) =>
              a.prefillSets != b.prefillSets ||
              a.numberEntry != b.numberEntry ||
              a.effortScale != b.effortScale ||
              a.supersetLayout != b.supersetLayout ||
              a.unit != b.unit ||
              a.restClock != b.restClock ||
              a.currentBlock != b.currentBlock ||
              a.defaultRestSeconds != b.defaultRestSeconds,
          builder: (context, settings) => body(settings),
        );
      },
    );
  }
}

/// What an exercise brings to the workout's gym and has to beat for a PR:
/// null until each has loaded.
typedef _Loaded = ({ExerciseAtGym? atGym, ExerciseBests? bests});

/// Builds with what each of [entries] brings to a workout at [gymId], in
/// their order.
class _WithExercisesAtGym extends StatelessWidget {
  const _WithExercisesAtGym({
    required this.entries,
    required this.gymId,
    required this.builder,
  });

  final List<WorkoutEntry> entries;
  final int? gymId;
  final Widget Function(BuildContext context, List<_Loaded> loaded) builder;

  @override
  Widget build(BuildContext context) => _from(context, const []);

  Widget _from(BuildContext context, List<_Loaded> loaded) {
    if (loaded.length == entries.length) return builder(context, loaded);
    final id = entries[loaded.length].exercise.exerciseId;
    return WithExerciseAtGym(
      exerciseId: id,
      gymId: gymId,
      machineId: entries[loaded.length].exercise.machineId,
      plannedVariant: entries[loaded.length].exercise.plannedVariant,
      builder: (context, atGym) => WithPersonalBest(
        exerciseId: id,
        builder: (context, bests) =>
            _from(context, [...loaded, (atGym: atGym, bests: bests)]),
      ),
    );
  }
}

enum _Kind { weight, reps }

/// What an exercise's rows are drawn from: its logged sets, and for each row
/// its placeholders and its badge.
typedef _LaneView = ({
  List<ActiveSet> sets,
  List<SetGhost> ghosts,
  List<String> badges,
});

/// An exercise on the page, and what it brings to this workout's gym.
typedef _LaneData = ({
  WorkoutEntry entry,
  ExerciseAtGym? atGym,
  ExerciseBests? bests,
});

/// One exercise's sets on the page. A superset's page has a lane for each of
/// its exercises.
class _Lane {
  _Lane(_LaneData data, {required this.cubit})
    : entry = data.entry,
      atGym = data.atGym,
      bests = data.bests,
      toRestore = [...data.entry.exercise.typed];

  final WorkoutCubit cubit;
  WorkoutEntry entry;

  /// The gym's side of things: how [previous] was converted, the machine's
  /// setup there.
  ExerciseAtGym? atGym;

  /// The bests ever before this workout, one of which a PR beats.
  ExerciseBests? bests;

  /// The machine the next set is done on; null while they have no names.
  int? get machineId => atGym?.machine?.id;

  /// The machine of the set at [index]: its own once logged.
  int? machineAt(int index) {
    final sets = liveSets;
    return index >= 0 && index < sets.length
        ? sets[index].machineId
        : machineId;
  }

  /// What the set at [index] has to beat for a PR.
  PersonalBest? bestAt(int index) => bests?.on(machineAt(index));

  /// Last time's set beside the row at [index]; null without one, and for a
  /// set logged on another machine than the one last time's now read for.
  WorkoutSet? lastAt(int index) {
    final last = previous?.sets;
    if (last == null || index < 0 || index >= last.length) return null;
    final sets = liveSets;
    return index < sets.length && !(atGym?.isOnMachine(sets[index]) ?? true)
        ? null
        : last[index];
  }

  /// Whether the rows are prefilled with last time's sets (the setting).
  bool prefill = true;

  /// Its set being held, or stopped and not logged yet.
  ActiveHold? hold;

  final List<_Row> rows = [];

  /// Rows added with Add set to an exercise without a plan (a planned one
  /// gets the set in its plan).
  int extraRows = 0;

  /// What was typed here before and waits for its row: rows come as last
  /// time's sets load.
  final List<TypedSet> toRestore;

  /// The row being held, or whose time waits to be logged, and the hold it
  /// last followed.
  _Row? holdRow;
  ActiveHold? followedHold;

  /// Last time's notes kept for this time, by row. They are read as logged:
  /// a note holds at a gym whose weights do not carry over too.
  List<String?> lastNotes = const [];

  int get exerciseId => entry.exercise.exerciseId;

  String get name => entry.exercise.name;

  /// Last time's sets as they read at this workout's gym.
  PreviousPerformance? get previous => atGym?.previous;

  /// Held for a time (a plank): the second field is a time ("1:30"), and
  /// the weight is optional.
  bool get timed => atGym?.exercise?.timed ?? timedAtFirst;

  /// [timed] until the exercise has loaded, so a plank never opens as a
  /// weight and reps.
  bool timedAtFirst = false;

  /// The kind its rows were last filled as; null until the exercise loaded.
  bool? loadedTimed;

  /// The row whose hold runs.
  _Row? get holding => hold?.isRunning ?? false ? holdRow : null;

  /// The value a set is typed from: its weight, or the time held.
  _Kind get firstField => timed ? _Kind.reps : _Kind.weight;

  /// The count typed in a row's second field: reps, or seconds held.
  double? parseCount(String text) =>
      timed ? parseDuration(text) : parseDecimal(text);

  /// A count as its field shows it: "8", or "1:30" held.
  String formatCount(double count) =>
      timed ? formatDuration(count) : formatDecimal(count);

  /// The exercise's sets as the cubit holds them right now. Handlers read
  /// these rather than the entry's: the blur a tap causes can change a set
  /// before the page is rebuilt with it.
  List<ActiveSet> get liveSets =>
      cubit.state.setsByExercise[exerciseId] ?? const [];

  List<PlannedSet> get plan => entry.exercise.sets;

  /// Rows ahead of the first planned one (see [leadingWarmupRows]).
  int get lead => entry.exercise.leadOver(prefill ? previous : null);

  PlannedSet? plannedAt(int index) => plannedForRow(index, plan, lead: lead);

  /// Rows the page starts with: one per planned set, warm-ups included (plus
  /// last session's opening warm-ups when prefilling a plan without any); a
  /// free exercise gets last session's row count, or one blank row.
  int get baseRows {
    if (plan.isNotEmpty) return plan.length + lead;
    final count = (prefill ? previous : null)?.sets.length ?? 0;
    // Every row is built with the page: as many as a plan's row may hold.
    return count.clamp(1, maxRowSets);
  }

  int rowCountFor(int logged) => math.max(baseRows, logged) + extraRows;

  /// Until a set is logged the exercise can be swapped for another one.
  bool get canSwap => entry.listed && entry.sets.isEmpty;

  /// The workout's gym does not have this exercise.
  bool get missing =>
      atGym?.gym?.unavailableExercises.contains(exerciseId) ?? false;
}

class _Row {
  _Row(this.lane);

  /// The exercise it is a set of.
  final _Lane lane;

  /// Its place among them; -1 once it is gone.
  int get index => lane.rows.indexOf(this);

  final weight = TextEditingController();
  final reps = TextEditingController();
  final weightFocus = FocusNode(debugLabel: 'set weight');
  final repsFocus = FocusNode(debugLabel: 'set reps');

  // The fields keep their state (focus included) while their row switches
  // between the compact and the opened layout.
  final weightKey = GlobalKey(debugLabel: 'set weight field');
  final repsKey = GlobalKey(debugLabel: 'set reps field');

  String? weightError;
  String? repsError;
  double? lastWeightKg;
  double? lastReps;

  /// The set type a pending row logs with; null follows its plan or
  /// placeholder.
  bool? warmup;

  /// The rating (RPE) a pending row logs with.
  double? rpe;

  /// The note a pending row logs with.
  SetNote? note;

  /// The row's frame: a hold fills the screen out of it.
  final frameKey = GlobalKey(debugLabel: 'set row frame');

  /// The row as last built, and what it was built from.
  (Object, Widget)? built;

  /// Its parts as last built, whether it was open then, and what it showed that
  /// only takes a few of them to change.
  KeptParts kept = KeptParts();
  bool wasOpen = false;
  (bool, (String?, String?)?)? small;

  // What a step changes in the built rows, so that none has to be built
  // again for it: the placeholders, and how the open row compares with last
  // time (kept while that line leaves). A row built again gets new ones.
  ValueNotifier<String> weightHint = ValueNotifier('');
  ValueNotifier<String> repsHint = ValueNotifier('');
  ValueNotifier<SetComparison?> comparison = ValueNotifier(null);

  ValueNotifier<String> hintOf(_Kind kind) =>
      kind == _Kind.weight ? weightHint : repsHint;

  /// A commit is waiting on a dialog: a second one must not log twice.
  bool busy = false;

  bool hadWeightFocus = false;
  bool hadRepsFocus = false;

  bool get hasFocus => weightFocus.hasFocus || repsFocus.hasFocus;

  bool get hasText =>
      weight.text.trim().isNotEmpty || reps.text.trim().isNotEmpty;

  TextEditingController controllerOf(_Kind kind) =>
      kind == _Kind.weight ? weight : reps;

  FocusNode focusOf(_Kind kind) =>
      kind == _Kind.weight ? weightFocus : repsFocus;

  void clear() {
    weight.clear();
    reps.clear();
    weightError = null;
    repsError = null;
    lastWeightKg = null;
    lastReps = null;
    warmup = null;
    rpe = null;
    note = null;
  }

  void dispose() {
    weight.dispose();
    reps.dispose();
    weightFocus.dispose();
    repsFocus.dispose();
  }
}

class _ExerciseBody extends StatefulWidget {
  const _ExerciseBody({
    required this.openedOn,
    required this.fadesIn,
    required this.lanes,
    required this.run,
    required this.entries,
    required this.next,
    required this.title,
    required this.isPlan,
    required this.startTime,
    required this.keepsEnd,
    required this.endTime,
    required this.lastSetAt,
    required this.hold,
    required this.rest,
    required this.prefill,
    required this.entryMode,
    required this.effort,
    required this.layout,
    required this.onTurnInto,
  });

  /// The exercise the page was opened on, one of [lanes].
  final int openedOn;

  /// The page takes another one's place: nothing of it shows at first.
  final bool fadesIn;

  /// The exercise, or the ones of the superset: always the same ones, in the
  /// same order.
  final List<_LaneData> lanes;

  /// Where [lanes] sit in [entries], the running workout's exercises.
  final RowRun run;
  final List<WorkoutEntry> entries;

  /// The exercise to move on to: the next one with sets left, past the whole
  /// superset.
  final WorkoutEntry? next;

  /// The day's name ("Free workout" without a plan).
  final String title;
  final bool isPlan;
  final DateTime startTime;
  final bool keepsEnd;
  final DateTime? endTime;

  /// When the workout's last set was logged: the rest clock counts from it.
  final DateTime? lastSetAt;

  /// The workout's set being held, or stopped and not logged yet.
  final ActiveHold? hold;

  /// The rest the timer counts down from [lastSetAt]; null while the rest
  /// clock is a stopwatch.
  final Duration? rest;

  final bool prefill;
  final NumberEntry entryMode;
  final EffortScale effort;

  /// How a superset's sets are laid out.
  final SupersetLayout layout;

  /// The page goes on with the exercise of the id given: the one swapped in,
  /// or one left of a superset.
  final ValueChanged<int> onTurnInto;

  @override
  State<_ExerciseBody> createState() => _ExerciseBodyState();
}

class _ExerciseBodyState extends State<_ExerciseBody> {
  /// One per exercise of [_ExerciseBody.lanes].
  late final List<_Lane> _lanes;

  Iterable<_Row> get _allRows => _lanes.expand((lane) => lane.rows);

  bool get _isSuperset => _lanes.length > 1;

  /// A superset with a tab per exercise.
  bool get _tabbed => _isSuperset && widget.layout == SupersetLayout.tabs;

  /// A superset in one list, in the order its sets are done.
  bool get _inOrder => _isSuperset && !_tabbed;

  /// The place in [_lanes] of the exercise being done: the tab that shows.
  int _at = 0;

  /// The unit the rows' weights are typed in.
  WeightUnit? _unit;

  /// Kept for the writes that outlive the page's context.
  late final WorkoutCubit _cubit;

  /// Runs from the last value typed until it is kept ([_keepTyped]).
  Timer? _typing;

  /// The row tapped, which has no focus to follow.
  _Row? _selected;

  OverlayEntry? _overlay;

  /// The keypad is sliding away; its entry goes once it is out of sight.
  bool _overlayClosing = false;
  final _panelKey = GlobalKey<SlideUpPanelState>();

  /// The panel last shown, kept on screen while it slides away.
  Widget? _lastPanel;

  /// The panel is the app's own keypad, not the bar over the phone's.
  bool _panelIsKeypad = false;

  /// The field to lift above the keypad once the page has made room.
  GlobalKey? _pendingReveal;

  /// The logged set just deleted, while it can be taken back.
  ({_Lane lane, RemovedSet removed, String title, String detail})? _deleted;

  /// The dock, and the notice on it: an opening row keeps clear of them.
  final _dockKey = GlobalKey(debugLabel: 'exercise dock');

  /// How the values are typed: a timed set always on the keypad, whose keys
  /// are made for a time.
  NumberEntry _entryModeOf(_Lane lane) =>
      lane.timed ? NumberEntry.keypadSteppers : widget.entryMode;

  /// The row whose hold runs.
  _Row? get _holding {
    for (final lane in _lanes) {
      if (lane.holding case final row?) return row;
    }
    return null;
  }

  /// A weight as its field shows it; a timed set without one shows none.
  String _formatWeightField(_Lane lane, double kilograms) =>
      lane.timed && kilograms == 0
      ? ''
      : formatDecimal(displayWeightOf(context, kilograms));

  /// Changes the workout's plan along with the rows: [edit] gets the planned
  /// set of every row (none without a plan) and the places of last time's
  /// sets beside them.
  void _editPlan(
    _Lane lane,
    void Function(List<PlannedSet> sets, List<int> last) edit,
  ) {
    final cubit = _cubit;
    // Read live: an edit may follow another before the page is rebuilt.
    final exercise = cubit.state.plan
        .where((e) => e.exerciseId == lane.exerciseId)
        .firstOrNull;
    if (exercise == null) return;
    final previous = lane.previous?.sets ?? const <WorkoutSet>[];
    final lead = exercise.leadOver(widget.prefill ? lane.previous : null);
    final sets = [
      // Last time's opening warm-ups become planned ones.
      for (final set in previous.take(lead))
        PlannedSet(minReps: set.reps.round(), isWarmup: true),
      ...exercise.sets,
    ];
    final last = [
      ...exercise.lastOrder ?? Iterable<int>.generate(previous.length),
    ];
    edit(sets, last);
    cubit.setPlannedSets(lane.exerciseId, [
      for (final (i, set) in sets.indexed) _plannedSet(set, order: i),
    ], last);
  }

  static PlannedSet _plannedSet(PlannedSet set, {int? order, bool? isWarmup}) =>
      PlannedSet(
        order: order ?? set.order,
        minReps: set.minReps,
        maxReps: set.maxReps,
        isWarmup: isWarmup ?? set.isWarmup,
        instructions: set.instructions,
      );

  /// Moves the row at [from] to [to] in the plan, with last time's set
  /// beside it.
  void _movePlanned(_Lane lane, int from, int to) {
    if (from == to) return;
    _editPlan(lane, (sets, last) {
      if (math.max(from, to) < sets.length) {
        sets.insert(to, sets.removeAt(from));
      }
      if (math.max(from, to) < last.length) {
        last.insert(to, last.removeAt(from));
      }
    });
  }

  /// The parts around the rows: a step of the number entry's ruler rebuilds
  /// the page on every frame of a drag, and a logged set changes two rows, so
  /// only what changed is built. A new theme, unit or screen size drops them
  /// ([_forget]), like the rows ([_Row.built]).
  final KeptParts _kept = KeptParts();

  /// A page that slides or fades in is built over its first frames: what is
  /// around the rows while none of it can be seen, then the rows, then a
  /// row's fields a frame.
  bool _hasRows = true;

  /// How many rows have their fields; null for all of them. The others show
  /// the same numbers without a field to type in.
  final ValueNotifier<int?> _fieldRows = ValueNotifier(null);

  void _buildInSteps() {
    _hasRows = false;
    _fieldRows.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _hasRows = true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _moreFields());
    });
  }

  void _moreFields() {
    if (!mounted) return;
    final rows = _fieldRows.value! + 1;
    if (rows >= _allRows.length) {
      _fieldRows.value = null;
      return;
    }
    _fieldRows.value = rows;
    WidgetsBinding.instance.addPostFrameCallback((_) => _moreFields());
  }

  /// The set just logged, while the page catches up with it. Its row, the one
  /// that opens next and what is around them (the keypad, the dock, the other
  /// rows) each take a frame of their own to build, and wait as they were until
  /// then; the two rows start to move together, once both are built.
  _Row? _justFolded;
  int _logStep = 0;
  bool _stepAsked = false;

  /// The rows' motion waits for the last of them to be built.
  final ValueNotifier<bool> _still = ValueNotifier(false);

  /// What the bar over the rows is drawn from.
  late List<WorkoutEntry> _entriesShown = widget.entries;

  /// The dock and the keypad as last built.
  Widget? _keptDock;
  Widget? _keptPanel;

  /// Whether a row was built in this frame, and another one waits for the next.
  bool _rowBuilt = false;
  bool _rowWaits = false;

  void _nextStep() {
    if (_stepAsked) return;
    _stepAsked = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _stepAsked = false;
        if (!mounted || _justFolded == null) return;
        _logStep++;
        if (_logStep == 1) {
          setState(() {});
          return;
        }
        if (_logStep == 2) {
          _still.value = false;
          _nextStep();
          return;
        }
        if (_logStep == 3) {
          _overlay?.markNeedsBuild();
          _nextStep();
          return;
        }
        // What is around the rows, then a row at a time.
        if (_logStep > 4 && !_rowWaits) {
          _justFolded = null;
          return;
        }
        setState(() {});
      })
      ..ensureVisualUpdate();
  }

  void _forget() {
    _kept.clear();
    for (final row in _allRows) {
      row
        ..built = null
        ..wasOpen = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _cubit = context.read<WorkoutCubit>();
    _lanes = [for (final data in widget.lanes) _Lane(data, cubit: _cubit)];
  }

  /// Hands the lanes what the widget now says.
  void _update() {
    for (final (i, lane) in _lanes.indexed) {
      lane
        ..entry = widget.lanes[i].entry
        ..atGym = widget.lanes[i].atGym
        ..bests = widget.lanes[i].bests
        ..prefill = widget.prefill
        ..hold = widget.hold?.exerciseId == lane.exerciseId
            ? widget.hold
            : null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final first = _allRows.isEmpty;
    _update();
    for (final lane in _lanes) {
      lane.timedAtFirst = isTimedExercise(context, lane.exerciseId);
    }
    _followUnit();
    _forget();
    if (!first) return;
    if (widget.fadesIn || OpeningFrames.isFirst(context)) _buildInSteps();
    _lanes.forEach(_reconcile);
    _openOn(widget.openedOn);
    _lanes.forEach(_followHold);
    // Back on a hold already running: its clock may open under the dock.
    if (_holding case final row?) {
      // The page is laid out whole from its second frame ([OpeningFrames]).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final frame = row.frameKey.currentContext;
          if (mounted && frame != null) _followOpening(frame, 1);
        });
      });
    }
  }

  /// Opens the page on an exercise of the superset: on its next set, when
  /// another one's comes first.
  void _openOn(int exerciseId) {
    if (!_isSuperset) return;
    final at = _lanes.indexWhere((lane) => lane.exerciseId == exerciseId);
    if (at < 0) return;
    _at = at;
    final due = _nextDue();
    if (due != null && !identical(due.lane, _lanes[at])) {
      _selected = _pendingIn(_lanes[at]);
    }
  }

  @override
  void didUpdateWidget(covariant _ExerciseBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
    _followUnit();
    final before = _allRows.length;
    _lanes.forEach(_reconcile);
    // Last time's sets, read as the page opens, can bring several rows at
    // once.
    if (_fieldRows.value == null && _allRows.length > before + 1) {
      _fieldRows.value = before;
      WidgetsBinding.instance.addPostFrameCallback((_) => _moreFields());
    }
    _lanes.forEach(_followHold);
  }

  /// Settings switched units: the weights in the fields are the same weights
  /// in the new one. Left as they were, leaving a logged row would save its
  /// old number in the new unit.
  void _followUnit() {
    final unit = weightUnitOf(context);
    final from = _unit;
    _unit = unit;
    if (from == null || from == unit) return;
    for (final row in _allRows) {
      row.weight.text = convertWeightText(
        row.weight.text,
        from: from,
        to: unit,
        kilograms: row.lastWeightKg,
      );
    }
  }

  /// Puts the workout's hold on its row: the first one not logged, when the
  /// page opens on a hold already running. Once stopped, its time is the
  /// row's.
  void _followHold(_Lane lane) {
    final hold = lane.hold;
    if (hold == lane.followedHold) return;
    lane.followedHold = hold;
    if (hold == null) {
      lane.holdRow = null;
      return;
    }
    final logged = lane.entry.sets.length;
    var row = lane.holdRow;
    if (row == null || lane.rows.indexOf(row) < logged) {
      if (lane.rows.length <= logged) {
        lane.extraRows++;
        lane.rows.add(_newRow(lane));
      }
      row = lane.rows[logged];
    }
    lane.holdRow = row;
    _show(row);
    if (hold.weight != 0 && row.weight.text.isEmpty) {
      row.weight.text = _formatWeightField(lane, hold.weight);
    }
    if (hold.held case final held?) {
      row.reps.text = lane.formatCount(held.toDouble());
      row.repsError = null;
    }
  }

  @override
  void dispose() {
    if (_typing?.isActive ?? false) _keepTyped();
    _logTapped?.cancel();
    _removeOverlay();
    for (final row in _allRows) {
      row.dispose();
    }
    _fieldRows.dispose();
    _still.dispose();
    super.dispose();
  }

  _Row _newRow(_Lane lane) {
    final row = _Row(lane);
    row.weightFocus.addListener(_onFocusChange);
    row.repsFocus.addListener(_onFocusChange);
    row.weight.addListener(_keepTypedSoon);
    row.reps.addListener(_keepTypedSoon);
    return row;
  }

  /// Keeps what is typed once typing (or a step's drag) pauses: saving the
  /// workout on each change would cost it frames.
  void _keepTypedSoon() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), _keepTyped);
  }

  /// Saves what the rows not logged yet hold with the workout, so leaving the
  /// page or closing the app loses none of it.
  void _keepTyped() {
    _typing?.cancel();
    if (_cubit.isClosed || !_cubit.state.isInProgress) return;
    for (final lane in _lanes) {
      // A time typed over a stopped hold's is the hold's now, or reopening
      // the page would write the old one back. A blank or wrong one drops it.
      if ((lane.followedHold, lane.holdRow) case (final hold?, final row?)) {
        final held = hold.held;
        final typed = row.reps.text;
        final seconds = lane.parseCount(typed)?.round();
        if (held != null && seconds != held) {
          if (seconds != null && requiredDuration(typed) == null) {
            // Already followed: the field is not rewritten while typed in.
            lane.followedHold = hold.stoppedAt(seconds);
            _cubit.correctHold(seconds);
          } else {
            lane.holdRow = null;
            _cubit.clearHold();
          }
        }
      }
      final logged = lane.liveSets.length;
      _cubit.setTyped(lane.exerciseId, [
        for (var i = logged; i < lane.rows.length; i++)
          ?_typedIn(lane.rows[i], i),
        for (final typed in lane.toRestore)
          if (typed.place >= math.max(logged, lane.rows.length)) typed,
      ]);
    }
  }

  TypedSet? _typedIn(_Row row, int place) {
    final weight = parseDecimal(row.weight.text, allowNegative: true);
    final reps = row.lane.parseCount(row.reps.text);
    return weight == null &&
            reps == null &&
            row.rpe == null &&
            row.note == null &&
            row.warmup == null
        ? null
        : (
            place: place,
            weight: weight == null ? null : _unit!.toKilograms(weight),
            reps: reps,
            rpe: row.rpe,
            note: row.note,
            warmup: row.warmup,
          );
  }

  /// Puts what was typed here before back in its rows.
  void _restoreTyped(_Lane lane) {
    if (lane.toRestore.isEmpty) return;
    // Once last time's sets have loaded, a row still missing was added by
    // hand.
    if (lane.atGym != null) {
      while (lane.rows.length <= lane.toRestore.last.place) {
        lane.extraRows++;
        lane.rows.add(_newRow(lane));
      }
    }
    final logged = lane.entry.sets.length;
    lane.toRestore.removeWhere((typed) {
      if (typed.place >= lane.rows.length) return false;
      final row = lane.rows[typed.place];
      if (typed.place < logged || row.hasText) return true;
      if (typed.weight case final weight?) {
        row.weight.text = _formatWeightField(lane, weight);
      }
      if (typed.reps case final reps?) row.reps.text = lane.formatCount(reps);
      row.rpe = typed.rpe;
      row.note = typed.note;
      row.warmup = typed.warmup;
      return true;
    });
  }

  void _disposeLater(_Row row) {
    // Its fields unmount with the next frame; release them after.
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  void _reconcile(_Lane lane) {
    final sets = lane.entry.sets;
    final count = lane.rowCountFor(sets.length);
    while (lane.rows.length < count) {
      lane.rows.add(_newRow(lane));
    }
    while (lane.rows.length > count) {
      final removed = lane.rows.removeLast();
      if (identical(removed, _selected)) _selected = null;
      _disposeLater(removed);
    }
    // Switched between timed and counted: what is typed and not logged would
    // be reread in the other unit.
    if (lane.atGym?.exercise?.timed case final timed?) {
      if (lane.loadedTimed == !timed) {
        for (final row in lane.rows.skip(sets.length)) {
          row.clear();
        }
        lane.toRestore.clear();
      }
      lane.loadedTimed = timed;
    }
    for (var i = 0; i < lane.rows.length && i < sets.length; i++) {
      final row = lane.rows[i];
      final set = sets[i];
      final untouched =
          row.lastWeightKg == null ||
          row.lastReps == null ||
          !_sameKg(row.lastWeightKg!, set.weight) ||
          row.lastReps != set.reps;
      if (untouched) {
        row.weight.text = _formatWeightField(lane, set.weight);
        row.reps.text = lane.formatCount(set.reps);
        row.lastWeightKg = set.weight;
        row.lastReps = set.reps;
      }
    }
    _restoreTyped(lane);
  }

  // Placeholders --------------------------------------------------------

  List<SetGhost> _ghosts(_Lane lane, List<ActiveSet> sets) {
    final ghosts = <SetGhost>[];
    final lead = lane.lead;
    double? previousWeight;
    double? previousReps;
    // A working row carries from the working row above, past any warm-up.
    double? workingWeight;
    double? workingReps;
    var hasWorking = false;
    // Weights logged on another machine say nothing about the next set's.
    final here = sets.isEmpty || (lane.atGym?.isOnMachine(sets.last) ?? true)
        ? sets
        : const <ActiveSet>[];
    for (var i = 0; i < lane.rows.length; i++) {
      if (i < sets.length) {
        ghosts.add(SetGhost.none);
        previousWeight = here.isEmpty ? null : sets[i].weight;
        previousReps = sets[i].reps;
        if (!sets[i].isWarmup) {
          final onMachine = lane.atGym?.isOnMachine(sets[i]) ?? true;
          workingWeight = onMachine ? sets[i].weight : null;
          workingReps = sets[i].reps;
          hasWorking = true;
        }
        continue;
      }
      final row = lane.rows[i];
      // The row's type, as [_isWarmup] reads it.
      final planned = row.warmup ?? lane.plannedAt(i)?.isWarmup;
      final fromWorking = hasWorking && !(planned ?? false);
      final aboveWeight = fromWorking ? workingWeight : previousWeight;
      final aboveReps = fromWorking ? workingReps : previousReps;
      final ghost = widget.prefill
          ? correctedGhost(
              ghostForRow(
                index: i,
                previous: lane.previous,
                planned: lane.plan,
                lead: lead,
                previousWeight: aboveWeight,
                previousReps: aboveReps,
              ),
              index: i,
              logged: here,
              atGym: lane.atGym,
              unit: weightUnitOf(context),
            )
          : SetGhost.none;
      ghosts.add(ghost);
      final typedWeight = parseDecimal(row.weight.text, allowNegative: true);
      previousWeight = typedWeight == null
          ? ghost.weight ?? aboveWeight
          : kilogramsFromDisplay(context, typedWeight);
      previousReps = lane.parseCount(row.reps.text) ?? ghost.reps ?? aboveReps;
      if (!(planned ?? ghost.warmup)) {
        workingWeight = previousWeight;
        workingReps = previousReps;
        hasWorking = true;
      }
    }
    return ghosts;
  }

  SetGhost _ghostAt(_Lane lane, int index) {
    final ghosts = _ghosts(lane, lane.liveSets);
    return index >= 0 && index < ghosts.length ? ghosts[index] : SetGhost.none;
  }

  /// A logged set's type; a pending row's toggle, else its planned set's,
  /// else its placeholder's (prefill off: the plan still decides).
  bool _isWarmup(
    _Lane lane,
    int index,
    List<ActiveSet> sets,
    List<SetGhost> ghosts,
  ) => index < sets.length
      ? sets[index].isWarmup
      : (lane.rows[index].warmup ??
            lane.plannedAt(index)?.isWarmup ??
            ghosts[index].warmup);

  double? _rpeAt(_Lane lane, int index, List<ActiveSet> sets) =>
      index < sets.length ? sets[index].rpe : lane.rows[index].rpe;

  SetNote? _noteAt(_Lane lane, int index, List<ActiveSet> sets) =>
      index < sets.length ? sets[index].note : lane.rows[index].note;

  /// Whether the set at [index] is the workout's latest: right after a set
  /// is when there is something to say about it.
  bool _justLogged(int index, List<ActiveSet> sets) =>
      index < sets.length &&
      _cubit.state.sets.lastOrNull?.order == sets[index].order;

  /// The variant the set at [index] was done on, once this workout has sets
  /// on more than one or the next ones are on another; else null.
  String? _variantAt(_Lane lane, int index, List<ActiveSet> sets) {
    final atGym = lane.atGym;
    if (index >= sets.length || atGym == null || !atGym.hasVariants) {
      return null;
    }
    final own = atGym.variantOfSet(sets[index]);
    return own == null ||
            sets.every((set) => atGym.variantOfSet(set)?.id == own.id) &&
                atGym.variant?.id == own.id
        ? null
        : own.name;
  }

  /// The row of [lane] holding this workout's PR, or null.
  int? _recordIndex(_Lane lane, List<ActiveSet> sets) =>
      lane.bests?.recordIn([for (final set in sets) set.toWorkoutSet()]);

  /// What the set at [index] has to beat: the best ever, this workout's
  /// other sets included.
  PersonalBest? _bestFor(_Lane lane, int index, List<ActiveSet> sets) {
    final best = lane.bestAt(index);
    final bests = lane.bests;
    if (best == null || bests == null) return null;
    final machineId = lane.machineAt(index);
    final others = [
      for (final (i, set) in sets.indexed)
        if (i != index && (!bests.perMachine || set.machineId == machineId))
          set.toWorkoutSet(),
    ];
    final record = bests.recordIn(others);
    if (record == null) return best;
    final set = others[record];
    return PersonalBest(best.timed ? set.reps : set.weight, timed: best.timed);
  }

  List<String> _badges(
    _Lane lane,
    List<ActiveSet> sets,
    List<SetGhost> ghosts,
  ) {
    var working = 0;
    return [
      for (var i = 0; i < lane.rows.length; i++)
        _isWarmup(lane, i, sets, ghosts) ? 'W' : '${++working}',
    ];
  }

  /// How [row]'s set is called: "set 2", "warm-up".
  String _whoOf(_Row row) {
    final lane = row.lane;
    final sets = lane.liveSets;
    final badge = _badges(lane, sets, _ghosts(lane, sets))[row.index];
    return badge == 'W' ? 'warm-up' : 'set $badge';
  }

  // Order ----------------------------------------------------------------

  /// The page's sets in the order they are done, a superset's exercises in
  /// turns.
  List<({_Row row, int round})> _order() => [
    for (final set in supersetOrder([
      for (final lane in _lanes)
        if ((lane.liveSets, _ghosts(lane, lane.liveSets)) case (
          final sets,
          final ghosts,
        ))
          [
            for (var i = 0; i < lane.rows.length; i++)
              _isWarmup(lane, i, sets, ghosts),
          ],
    ]))
      (row: _lanes[set.lane].rows[set.row], round: set.round),
  ];

  /// The first set of [lane] not logged yet; none once the exercise is done,
  /// whatever warm-up it skipped.
  _Row? _pendingIn(_Lane lane) {
    if (_isDone(lane)) return null;
    final logged = lane.liveSets.length;
    return logged < lane.rows.length ? lane.rows[logged] : null;
  }

  /// As the overview and the finish sheet count it (see [WorkoutEntry.isDone]),
  /// by the cubit's plan and sets of this moment.
  bool _isDone(_Lane lane) => WorkoutEntry(
    exercise:
        _cubit.state.plan
            .where((e) => e.exerciseId == lane.exerciseId)
            .firstOrNull ??
        lane.entry.exercise,
    sets: lane.liveSets,
  ).isDone;

  /// The set to do next: in a superset, the first one not logged in the
  /// order they are done.
  _Row? _nextDue() {
    if (!_isSuperset) return _pendingIn(_lanes.single);
    for (final (:row, round: _) in _order()) {
      if (row.index >= row.lane.liveSets.length && !_isDone(row.lane)) {
        return row;
      }
    }
    return null;
  }

  /// The set that is open: the one held, typed in or tapped, else the next
  /// one to do. Under tabs it is always one of the exercise that shows.
  _Row? _currentRow() {
    // A set being held stays open: its clock is on it.
    if (_holding case final row?) return row;
    for (final row in _allRows) {
      if (row.hasFocus) return row;
    }
    if (_selected case final row? when row.index >= 0) return row;
    return _tabbed ? _pendingIn(_lanes[_at]) : _nextDue();
  }

  /// Makes [row] the set being done, on its exercise's tab.
  void _show(_Row row) {
    _selected = row;
    _at = _lanes.indexOf(row.lane);
  }

  /// Shows an exercise's tab, on its next set. While a field is typed in,
  /// the keypad moves on to that set.
  void _showLane(int at) {
    if (_holding != null) return;
    final row = _pendingIn(_lanes[at]);
    if (row != null && _focused != null && !row.lane.timed) {
      _show(row);
      row.focusOf(row.lane.firstField).requestFocus();
    } else {
      if (_focused != null) _unfocus();
      _selected = row;
      _at = at;
    }
    setState(() {});
  }

  // Focus and number entry ---------------------------------------------

  ({_Row row, _Kind kind})? get _focused {
    for (final row in _allRows) {
      if (row.weightFocus.hasFocus) return (row: row, kind: _Kind.weight);
      if (row.repsFocus.hasFocus) return (row: row, kind: _Kind.reps);
    }
    return null;
  }

  void _onFocusChange() {
    if (!mounted) return;
    for (final row in _allRows) {
      for (final kind in _Kind.values) {
        final focused = row.focusOf(kind).hasFocus;
        final had = kind == _Kind.weight
            ? row.hadWeightFocus
            : row.hadRepsFocus;
        if (focused && !had) {
          // Typing replaces the value: select it once the tap that focused
          // the field has placed its caret.
          final controller = row.controllerOf(kind);
          final field = kind == _Kind.weight ? row.weightKey : row.repsKey;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!row.focusOf(kind).hasFocus) return;
            controller.selection = TextSelection(
              baseOffset: 0,
              extentOffset: controller.text.length,
            );
          });
          if (_entryModeOf(row.lane).usesKeypad) _pendingReveal = field;
        }
        if (kind == _Kind.weight) {
          row.hadWeightFocus = focused;
        } else {
          row.hadRepsFocus = focused;
        }
      }
    }
    // Left a field, perhaps by leaving the page.
    if (_typing?.isActive ?? false) _keepTyped();
    setState(() {});
    _syncOverlay();
  }

  /// The keypad is an overlay the scroll view cannot see: scroll the field's
  /// row into the space above it. Runs after the frame that made the room.
  void _revealAboveKeypad(GlobalKey field) {
    final lane = _focused?.row.lane;
    if (lane == null) return;
    if (lane.timed) {
      _revealTimedRow();
      return;
    }
    final fieldContext = field.currentContext;
    final box = fieldContext?.findRenderObject();
    if (fieldContext == null || box is! RenderBox || !box.attached) return;
    final scrollable = Scrollable.maybeOf(fieldContext);
    if (scrollable == null) return;
    final media = mediaNow(fieldContext);
    final keypadTop =
        media.size.height -
        NumberKeypad.heightOf(_entryModeOf(lane), screen: media.size.height) -
        media.padding.bottom;
    // Leave the rest of the opened row (unit labels, its padding) in view.
    final rowBottom = box.localToGlobal(Offset(0, box.size.height)).dy + 40;
    final overlap = rowBottom - keypadTop;
    if (overlap <= 0) return;
    final position = scrollable.position;
    final target = (position.pixels + overlap).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    // In step with the keypad sliding in.
    Motion.reduced(context)
        ? position.jumpTo(target)
        : position.animateTo(
            target,
            duration: Motion.panelIn,
            curve: Motion.enter,
          );
  }

  /// The title bar's height, with a little room under it.
  static const _titleBarHeight = 70.0;

  /// Scrolls a timed set's whole row clear of the keypad, once the rows have
  /// opened and folded: it is tall, and a row folding above it moves it up.
  Future<void> _revealTimedRow() async {
    await Future<void>.delayed(Motion.of(context, Motion.state));
    if (!mounted) return;
    final frame = _focused?.row.frameKey.currentContext;
    if (frame == null || !frame.mounted) return;
    final box = frame.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final bar = mediaNow(context).padding.top + _titleBarHeight;
    final hidden = bottom + 12 - _visibleBottom();
    // Under the keypad it comes up; scrolled past the title bar while the
    // rows moved, it comes back down.
    if (hidden <= 0 && top >= bar) return;
    final position = Scrollable.of(frame).position;
    await position.animateTo(
      (position.pixels + math.max(hidden, top - bar)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
      duration:
          Motion.of(context, Motion.state) + const Duration(milliseconds: 1),
      curve: Motion.enter,
    );
  }

  /// Where the page stops being seen, in global coordinates: the keypad's
  /// top while it is up (or on its way up), the phone keyboard's bar, else
  /// the dock's top.
  double _visibleBottom() {
    final media = mediaNow(context);
    final size = media.size;
    if (_focused case (row: _Row(:final lane), kind: _)) {
      if (_entryModeOf(lane).usesKeypad) {
        return size.height -
            NumberKeypad.heightOf(
              _entryModeOf(lane),
              screen: media.size.height,
            ) -
            media.padding.bottom;
      }
      final keyboard = media.viewInsets.bottom;
      if (keyboard > 0) return size.height - keyboard - _keyboardBarHeight;
    }
    final dock = _dockKey.currentContext?.findRenderObject();
    if (dock is RenderBox && dock.attached && dock.hasSize) {
      return dock.localToGlobal(Offset.zero).dy;
    }
    return size.height;
  }

  /// About the height of [_undoStrip].
  static const _undoStripHeight = 70.0;

  /// About the height of the bar on top of the phone keyboard.
  static const _keyboardBarHeight = 56.0;

  /// Keeps a row that is opening clear of the dock or the keypad.
  void _followOpening(BuildContext rowContext, double share) {
    if (!mounted) return;
    followOpening(rowContext, share, visibleBottom: _visibleBottom());
  }

  void _syncOverlay() {
    if (_focused == null) {
      _hideOverlay();
      return;
    }
    if (_overlay == null) {
      _overlay = OverlayEntry(builder: _buildOverlay);
      Overlay.of(context, rootOverlay: true).insert(_overlay!);
    } else {
      if (_overlayClosing) {
        // Focus came back while it slid away: bring it back up.
        _overlayClosing = false;
        _panelKey.currentState?.show();
        _overlay!.markNeedsBuild();
      } else {
        _followWithOverlay();
      }
    }
  }

  bool _overlayFollows = false;

  /// Brings the open keypad up to date one frame after the rows: a logged set
  /// folds one row and opens another, which fills a frame of its own.
  void _followWithOverlay() {
    if (_overlayFollows || _justFolded != null) return;
    _overlayFollows = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _overlayFollows = false;
      if (mounted) _overlay?.markNeedsBuild();
    });
  }

  /// Slides the panel away, then removes its entry.
  void _hideOverlay() {
    final entry = _overlay;
    if (entry == null || _overlayClosing) return;
    final panel = _panelKey.currentState;
    if (panel == null) {
      _removeOverlay();
      return;
    }
    _overlayClosing = true;
    entry.markNeedsBuild();
    panel.hide().then((_) {
      if (_overlayClosing && identical(_overlay, entry)) _removeOverlay();
    });
  }

  void _removeOverlay() {
    _overlayClosing = false;
    _lastPanel = null;
    _keptPanel = null;
    _overlay?.remove();
    _overlay?.dispose();
    _overlay = null;
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    if (_justFolded != null && _logStep < 3) {
      if (_keptPanel case final panel?) return panel;
    }
    return _keptPanel = _freshPanel();
  }

  Widget _freshPanel() {
    final focused = _focused;
    if (focused != null && mounted && !_overlayClosing) {
      _lastPanel = _panel(focused);
      _panelIsKeypad = _entryModeOf(focused.row.lane).usesKeypad;
    }
    final panel = _lastPanel;
    if (panel == null) return const SizedBox.shrink();
    return OnKeyboard(
      // The keyboard bar rides on the phone's keyboard.
      rides: !_panelIsKeypad,
      child: IgnorePointer(
        ignoring: _overlayClosing,
        child: SlideUpPanel(
          key: _panelKey,
          onDismiss: _panelIsKeypad ? _dismissKeypad : null,
          child: panel,
        ),
      ),
    );
  }

  Widget _panel(({_Row row, _Kind kind}) focused) {
    final lane = focused.row.lane;
    final sets = lane.liveSets;
    final index = focused.row.index;
    final ghosts = _ghosts(lane, sets);
    final badges = _badges(lane, sets, ghosts);
    final logged = index < sets.length;
    // A weight added to a hold is no reason to log it yet.
    final weighing = lane.timed && !logged && focused.kind == _Kind.weight;
    final logLabel = logged || weighing
        ? 'Done'
        : _logLabel(lane, index, ghosts, badges);
    final rating = logged || weighing ? null : focused.row.rpe;
    final logTrailing = rating == null
        ? null
        : effortLabel(widget.effort, rating);
    final onLog = logged
        ? _unfocus
        : weighing
        ? () => _putKeypadAway(focused.row)
        : () => _logRow(focused.row);
    // A new set crossfades the Log label; typing updates it in place.
    final logKey = (logged || weighing ? 'done' : 'log', focused.row);
    // The keypad covers the dock: the rest clock comes along beside Log.
    final lastSetAt = _cubit.state.lastSetAt;
    final restClock = lastSetAt == null
        ? null
        : RestTime(since: lastSetAt, rest: widget.rest);
    final restTime = lastSetAt == null
        ? null
        : RestTime(since: lastSetAt, rest: widget.rest, compact: true);
    final isWeight = focused.kind == _Kind.weight;
    if (_entryModeOf(lane).usesKeypad) {
      final unit = weightUnitOf(context).symbol;
      final set = badges[index] == 'W' ? 'Warm-up' : 'Set ${badges[index]}';
      final who = _isSuperset ? '${lane.name}, ${set.toLowerCase()}' : set;
      return NumberKeypad(
        semanticsLabel: isWeight
            ? '$who ${lane.timed ? 'added weight' : 'weight'}, in $unit'
            : '$who${lane.timed ? ', time held' : ' reps'}',
        allowSign: isWeight,
        logLabel: logLabel,
        logTrailing: logTrailing,
        logKey: logKey,
        logLeading: restClock,
        onLog: onLog,
        onKey: (key, digit) => _onKey(focused, key, digit),
        steps: _keypadSteps(focused, index, ghosts[index]),
      );
    }
    return KeyboardToolbar(
      onSign: isWeight ? () => _onKey(focused, KeypadKey.sign, '') : null,
      onNext: () => _onKey(focused, KeypadKey.next, ''),
      logLabel: logLabel,
      logTrailing: logTrailing,
      logKey: logKey,
      leading: restTime,
      onLog: onLog,
    );
  }

  /// The keypad's steppers for [field] at row [index], in the number
  /// entries that have them.
  KeypadSteps? _keypadSteps(
    ({_Row row, _Kind kind}) field,
    int index,
    SetGhost ghost,
  ) {
    final lane = field.row.lane;
    final entry = _entryModeOf(lane);
    if (!entry.usesKeypad) return null;
    final ruler = entry == NumberEntry.keypadRuler;
    final value = _stepBase(field.row, field.kind, ghost);
    void onStep(int steps) => _step(field.row, field.kind, steps);
    final last = lane.lastAt(index);
    return field.kind == _Kind.weight
        ? KeypadSteps.weight(
            ruler: ruler,
            value: value,
            unit: weightUnitOf(context),
            last: last == null ? null : displayWeightOf(context, last.weight),
            onStep: onStep,
          )
        : lane.timed
        ? KeypadSteps.time(value: value, onStep: onStep)
        : KeypadSteps.reps(
            ruler: ruler,
            value: value,
            last: last?.reps,
            onStep: onStep,
          );
  }

  void _onKey(({_Row row, _Kind kind}) field, KeypadKey key, String digit) {
    switch (key) {
      case KeypadKey.next:
        if (field.kind == _Kind.weight) {
          field.row.repsFocus.requestFocus();
        } else {
          if (_rowAfter(field.row) case final next?) {
            _show(next);
            next.focusOf(next.lane.firstField).requestFocus();
          } else {
            _dismissKeypad();
          }
        }
      case KeypadKey.hide:
        _dismissKeypad();
      case KeypadKey.digit:
      case KeypadKey.backspace:
      case KeypadKey.clear:
      case KeypadKey.sign:
        if (field.row.lane.timed && field.kind == _Kind.reps) {
          applyTimeKey(field.row.reps, key, digit: digit);
        } else {
          applyKeypadKey(
            field.row.controllerOf(field.kind),
            key,
            digit: digit,
            allowNegative: field.kind == _Kind.weight,
          );
        }
        setState(() {});
        _overlay?.markNeedsBuild();
    }
  }

  /// The row under [row], where the keypad goes on.
  _Row? _rowAfter(_Row row) {
    final rows = _inOrder
        ? [for (final (:row, round: _) in _order()) row]
        : row.lane.rows;
    final at = rows.indexOf(row);
    return at >= 0 && at + 1 < rows.length ? rows[at + 1] : null;
  }

  void _unfocus() {
    FocusManager.instance.primaryFocus?.unfocus();
    _selected = null;
    if (mounted) setState(() {});
  }

  /// Closes the keypad by its own key or a drag, which never logs.
  void _dismissKeypad() {
    final row = _focused?.row;
    row != null ? _putKeypadAway(row) : _unfocus();
  }

  /// Closes the keypad with [row] still the set being done: its values wait
  /// for Log.
  void _putKeypadAway(_Row row) {
    _unfocus();
    if (row.index >= row.lane.liveSets.length) _show(row);
    setState(() {});
  }

  // Holding -------------------------------------------------------------

  /// Starts the clock on [row], at the size the last hold was left in.
  void _startHold(_Row row) {
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return;
    _unfocus();
    final typed = parseDecimal(row.weight.text, allowNegative: true);
    lane.holdRow = row;
    _show(row);
    Haptics.grab();
    _cubit.startHold(
      lane.exerciseId,
      target: lane.plannedAt(index)?.minReps,
      weight: typed == null ? 0 : kilogramsFromDisplay(context, typed),
    );
    if (SettingsCubit.maybeOf(context)?.state.holdFullScreen ?? false) {
      _fillScreen(row);
    }
  }

  /// Shows [row]'s hold over the whole screen. The next hold opens at the
  /// size this one is left in.
  void _fillScreen(_Row row) {
    if (row.index < 0) return;
    final settings = SettingsCubit.maybeOf(context);
    settings?.setHoldFullScreen(true);
    showFullScreenHold(
      context,
      title: '${row.lane.name}, ${_whoOf(row)}',
      last: _lastValue(row.lane, row.index, _Kind.reps),
      cardRect: () {
        final box = row.frameKey.currentContext?.findRenderObject();
        return box is RenderBox && box.attached && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null;
      },
      onLeave: () => settings?.setHoldFullScreen(false),
    );
  }

  // Logging -------------------------------------------------------------

  String _logLabel(
    _Lane lane,
    int index,
    List<SetGhost> ghosts,
    List<String> badges,
  ) {
    if (index < 0 || index >= lane.rows.length) return 'Log set';
    final (:weight, :reps) = _valuesAt(lane, index, ghosts[index]);
    if (weight == null || reps == null) {
      return badges[index] == 'W' ? 'Log warm-up' : 'Log set ${badges[index]}';
    }
    return 'Log ${shownSetLabel(context, weight, reps, timed: lane.timed)}';
  }

  /// A double tap on Log is one set: the second tap would find the next one
  /// under the same button.
  Timer? _logTapped;

  Future<void> _logRow(_Row row) async {
    if (_logTapped?.isActive ?? false) return;
    _logTapped = Timer(kDoubleTapTimeout, () {});
    // Logged from the keypad (or the keyboard): it stays up and moves on to
    // the next set's weight, so that set is typed without a tap to bring the
    // keypad back. After the last set it goes down.
    final typing = row.hasFocus;
    await _commitRow(row, explicit: true);
    if (!mounted) return;
    if (row.index >= row.lane.liveSets.length) return;
    final next = _nextDue();
    // A superset goes on with its next exercise, whose tab slides in.
    if (next != null) _at = _lanes.indexOf(next.lane);
    // A set held for a time starts from the dock, not from the keypad.
    if (typing &&
        next != null &&
        (!next.lane.timed || identical(next.lane, row.lane))) {
      _show(next);
      next.focusOf(next.lane.firstField).requestFocus();
      setState(() {});
    } else {
      _unfocus();
    }
  }

  /// The set at [index] last time, to hold a doubtful value against.
  ConfirmValue? _lastTimeAt(_Lane lane, int index) {
    final set = lane.lastAt(index);
    if (set == null) return null;
    final percent = lane.previous?.carryOverPercent;
    return (
      value:
          '${lane.atGym?.converted ?? false ? '≈ ' : ''}'
          '${setLabel(context, set.weight, set.reps, timed: lane.timed)}',
      label: percent == null ? 'last time' : 'last block, $percent%',
    );
  }

  Future<void> _commitRow(_Row row, {bool explicit = false}) async {
    if (row.busy) return;
    final lane = row.lane;
    var index = row.index;
    if (index < 0) return;
    var sets = lane.liveSets;
    final mapped = index < sets.length ? sets[index] : null;

    if (mapped == null && !explicit) {
      // Only Log logs a set: one left by closing the keypad, or for another
      // row, keeps what was typed and waits. An error Log showed goes once
      // its value is fixed or cleared.
      final seconds = lane.timed ? parseDuration(row.reps.text) : null;
      final weight = row.weight.text.trim();
      final reps = row.reps.text.trim();
      setState(() {
        if (weight.isEmpty ||
            requiredWeight(weight, unit: weightUnitOf(context)) == null) {
          row.weightError = null;
        }
        if (reps.isEmpty ||
            (lane.timed ? requiredDuration(reps) : requiredReps(reps)) ==
                null) {
          row.repsError = null;
        }
        if (seconds != null) row.reps.text = lane.formatCount(seconds);
      });
      return;
    }

    var weightText = row.weight.text.trim();
    var repsText = row.reps.text.trim();
    if (mapped != null &&
        (repsText.isEmpty || (weightText.isEmpty && !lane.timed))) {
      // Blanked and left: the set is skipped, so it comes back out rather
      // than staying completed over an error. A timed set's weight may
      // always be blank. Undo is offered while the page is open.
      row.weightError = null;
      row.repsError = null;
      _removeLoggedSet(lane, index, sets, mapped);
      return;
    }

    if (mapped == null) {
      // Blanks take the row's placeholder, as the Log button spells out.
      final ghost = _ghostAt(lane, index);
      if (weightText.isEmpty && ghost.weight != null) {
        row.weight.text = _formatWeightField(lane, ghost.weight!);
        weightText = row.weight.text;
      }
      if (repsText.isEmpty && ghost.reps != null) {
        row.reps.text = lane.formatCount(ghost.reps!);
        repsText = row.reps.text;
      }
    }

    // Values keep the typed digits (never rounded): the input formatter caps
    // both fields at two decimal places, and the parse truncates pasted or
    // hand-set values the same way.
    // A timed set without a weight holds none: 0.
    final weightless = lane.timed && weightText.isEmpty;
    final weightDisplay = weightless
        ? 0.0
        : parseDecimal(weightText, allowNegative: true);
    final reps = lane.parseCount(repsText);
    // A stored weight left as shown stays valid: 10000 kg reads just over
    // the pound limit.
    final kept =
        mapped != null &&
        weightDisplay != null &&
        formatDecimal(weightDisplay) ==
            formatDecimal(displayWeightOf(context, mapped.weight));
    final weightError = weightless || kept
        ? null
        : requiredWeight(weightText, unit: weightUnitOf(context));
    final repsError = lane.timed
        ? requiredDuration(repsText)
        : requiredReps(repsText);
    if (weightError != null ||
        repsError != null ||
        weightDisplay == null ||
        reps == null) {
      if (explicit) Haptics.error();
      setState(() {
        row.weightError = weightError;
        row.repsError = repsError;
      });
      return;
    }

    // The kilograms stay untouched unless the shown value moved.
    final kilograms =
        mapped != null &&
            formatDecimal(weightDisplay) ==
                formatDecimal(displayWeightOf(context, mapped.weight))
        ? mapped.weight
        : kilogramsFromDisplay(context, weightDisplay);
    if (mapped != null &&
        _sameKg(mapped.weight, kilograms) &&
        mapped.reps == reps) {
      setState(() {
        row.weightError = null;
        row.repsError = null;
      });
      return;
    }

    final warmup = _isWarmup(lane, index, sets, _ghosts(lane, sets));
    row.busy = true;
    // An edit to a logged set is used, not logged again.
    final live = mapped == null;
    final reference = _lastTimeAt(lane, index);
    var asked = _Kind.weight;
    var answer = await confirmWeightEntry(
      context,
      weightDisplay,
      reps: reps,
      timed: lane.timed,
      reference: reference,
      live: live,
    );
    if (!mounted) return;
    if (answer == EntryAnswer.use && !lane.timed && mapped?.reps != reps) {
      asked = _Kind.reps;
      answer = await confirmRepsEntry(
        context,
        reps,
        weight: weightDisplay,
        reference: reference,
        live: live,
      );
      if (!mounted) return;
    }
    row.busy = false;
    if (answer == EntryAnswer.change && lane.rows.contains(row)) {
      // Straight back to the number, selected, so typing replaces it.
      _show(row);
      row.focusOf(asked).requestFocus();
    }
    if (answer != EntryAnswer.use) return;

    // The modal blocks other edits, but the session may still have been
    // ended or restored underneath: re-read the mapping before writing.
    index = row.index;
    if (index < 0) return;
    final cubit = _cubit;
    sets = lane.liveSets;
    final target = index < sets.length ? sets[index] : null;
    if (target != null) {
      if (!_sameKg(target.weight, kilograms) || target.reps != reps) {
        cubit.updateSet(target.order, weight: kilograms, reps: reps);
      }
    } else {
      // The new set is appended after the logged ones. Move a row filled
      // further down up to that slot, or the set would show in the first
      // open row and leave this one behind as a stale copy.
      if (index > sets.length) {
        lane.rows.insert(sets.length, lane.rows.removeAt(index));
        _movePlanned(lane, index, sets.length);
      }
      final rowsBefore = lane.rowCountFor(sets.length);
      final isRecord =
          !warmup &&
          (_bestFor(
                lane,
                sets.length,
                sets,
              )?.isBeatenBy(weight: kilograms, reps: reps) ??
              false);
      cubit.logSet(
        exerciseId: lane.exerciseId,
        exerciseName: lane.entry.exercise.name,
        weight: kilograms,
        reps: reps,
        type: warmup ? SetType.warmup : SetType.working,
        rpe: row.rpe,
        note: row.note,
        machineId: lane.machineId,
      );
      isRecord ? Haptics.record() : Haptics.success();
      // Logging into a row past the base rows keeps the row count.
      if (lane.rowCountFor(sets.length + 1) > rowsBefore &&
          lane.extraRows > 0) {
        lane.extraRows--;
      }
      row.warmup = null;
      row.rpe = null;
      row.note = null;
      if (identical(_selected, row)) _selected = null;
      _justFolded = row;
      _logStep = 0;
      _still.value = true;
    }
    // Remember the committed values so the next reconcile keeps the typed
    // text (kg is exact; in lb the display rounds to the stored value).
    row.weightError = null;
    row.repsError = null;
    // A time typed as 0:90 reads 1:30 once it is kept.
    if (lane.timed) row.reps.text = lane.formatCount(reps);
    row.lastWeightKg = kilograms;
    row.lastReps = reps;
    _keepTyped();
    setState(() {});
    _followWithOverlay();
  }

  /// Rows map to sets by position, so removing a logged set shifts every
  /// later set up one row. Clear the rows from [index] on, so the next
  /// reconcile refills them from the shifted sets instead of leaving the
  /// last one behind as a stale copy of the set it held. Its planned set is
  /// the next one to do. A strip over the dock offers it back.
  void _removeLoggedSet(
    _Lane lane,
    int index,
    List<ActiveSet> sets,
    ActiveSet mapped,
  ) {
    final who = _whoOf(lane.rows[index]);
    for (var j = index; j < sets.length && j < lane.rows.length; j++) {
      lane.rows[j].clear();
    }
    final planBefore = _cubit.state.plan
        .where((e) => e.exerciseId == lane.exerciseId)
        .firstOrNull;
    _movePlanned(lane, index, sets.length - 1);
    final removed = _cubit.removeSet(mapped.order, planBefore: planBefore);
    _keepTyped();
    setState(() {
      _deleted = removed == null
          ? null
          : (
              lane: lane,
              removed: removed,
              title: '${who[0].toUpperCase()}${who.substring(1)} deleted',
              detail:
                  '${lane.name}, '
                  '${setLabel(context, mapped.weight, mapped.reps, timed: lane.timed)}',
            );
    });
  }

  /// Puts the set just deleted back. The rows follow by hand, as in
  /// [_removeLoggedSet]: a blank one moves up to its place, so what is typed
  /// in the others stays theirs.
  void _undoDelete() {
    final deleted = _deleted;
    if (deleted == null) return;
    setState(() => _deleted = null);
    final (:lane, :removed, title: _, detail: _) = deleted;
    final logged = lane.liveSets.length;
    final place = _cubit.restoreSet(removed);
    if (place == null) return;
    final blank = lane.rows.indexWhere(
      (row) =>
          !row.hasText &&
          _typedIn(row, 0) == null &&
          !identical(row, lane.holdRow),
      math.min(logged, lane.rows.length),
    );
    final _Row row;
    if (blank >= 0) {
      row = lane.rows.removeAt(blank);
    } else {
      // Counted as an extra row, unless the set itself makes room for it.
      if (lane.rowCountFor(logged + 1) <= lane.rows.length) lane.extraRows++;
      row = _newRow(lane);
    }
    lane.rows.insert(math.min(place, lane.rows.length), row);
    if (identical(_selected, row)) _selected = null;
    _keepTyped();
  }

  /// Offers the set just deleted back, right above the dock. The offer and
  /// its time wait while the keypad covers both, or another tab shows.
  Widget _undoStrip() {
    final seen = _focused == null && TabVisibilityScope.isActiveOf(context);
    final deleted = seen ? _deleted : null;
    return NoticeStrip(
      onDismiss: () => setState(() => _deleted = null),
      notice: deleted == null
          ? null
          : Notice(
              id: deleted.removed,
              title: deleted.title,
              detail: deleted.detail,
              actionLabel: 'Undo',
              actionSemantics: 'Undo, put the set back',
              onAction: _undoDelete,
            ),
    );
  }

  // Row actions ---------------------------------------------------------

  void _toggleWarmup(_Row row) {
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return;
    final sets = lane.liveSets;
    final warmup = !_isWarmup(lane, index, sets, _ghosts(lane, sets));
    final planBefore = _cubit.state.plan
        .where((e) => e.exerciseId == lane.exerciseId)
        .firstOrNull;
    if (lane.plan.isNotEmpty) {
      // The plan asks for as many working sets as there are working rows.
      _editPlan(lane, (sets, _) {
        if (index < sets.length) {
          sets[index] = _plannedSet(sets[index], isWarmup: warmup);
        }
      });
    } else if (index >= sets.length) {
      setState(() => row.warmup = warmup);
      _keepTyped();
    }
    if (index < sets.length) {
      // After the plan, which the rest is worked out from.
      _cubit.updateSet(
        sets[index].order,
        type: warmup ? SetType.warmup : SetType.working,
        planBefore: planBefore,
      );
    }
  }

  Future<void> _pickEffort(_Row row) async {
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return;
    final sets = lane.liveSets;
    final badge = _badges(lane, sets, _ghosts(lane, sets))[index];
    final choice = await showEffortSheet(
      context,
      title: badge == 'W' ? 'Warm-up rating' : 'Set $badge rating',
      scale: widget.effort,
      rpe: _rpeAt(lane, index, sets),
    );
    if (choice == null || !mounted) return;
    _rate(row, choice.rpe);
  }

  /// Rates [row]'s set ([rpe] null clears it). It may have been
  /// logged since the sheet opened: re-read where the rating goes.
  void _rate(_Row row, double? rpe) {
    final at = row.index;
    if (at < 0) return;
    final live = row.lane.liveSets;
    if (at < live.length) {
      _cubit.setRpe(live[at].order, rpe);
    } else {
      setState(() => row.rpe = rpe);
      _keepTyped();
      _overlay?.markNeedsBuild();
    }
  }

  /// Writes the note of [row]'s set.
  Future<void> _editNote(_Row row) async {
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return;
    if (_focused?.row case final typing?) _putKeypadAway(typing);
    final sets = lane.liveSets;
    final badge = _badges(lane, sets, _ghosts(lane, sets))[index];
    final name = lane.name;
    final set = index < sets.length ? sets[index] : null;
    final edit = await showSetNoteSheet(
      context,
      title: badge == 'W' ? 'Note for the warm-up' : 'Note for set $badge',
      description: set == null
          ? name
          : '$name, ${setLabel(context, set.weight, set.reps, timed: lane.timed)}',
      note: _noteAt(lane, index, sets),
      recent: distinctNotes([
        for (final set in _cubit.state.sets.reversed) ?set.note?.text,
        ...?RepositoryScope.maybeOf(context)?.sessions.getRecentNotesSync(),
      ]),
    );
    if (edit == null || !mounted) return;
    // It may have been logged or removed since the sheet opened.
    final at = row.index;
    if (at < 0) return;
    final live = lane.liveSets;
    if (at < live.length) {
      _cubit.setNote(live[at].order, edit.note);
    } else {
      setState(() => row.note = edit.note);
      _keepTyped();
    }
  }

  void _addRow(_Lane lane) {
    if (lane.plan.isNotEmpty) {
      // One more working set to do, like the last one planned.
      _editPlan(lane, (sets, _) {
        final like = setToCopy(sets, isWarmup: (set) => set.isWarmup);
        // Its instructions were for that one set.
        sets.add(_plannedSet(like, isWarmup: false)..instructions = null);
      });
      return;
    }
    setState(() {
      lane.extraRows++;
      // Materialize the row now: build() walks lane.rows, so without this the
      // blank row would only appear on the next cubit emission.
      lane.rows.add(_newRow(lane));
    });
  }

  bool _canDelete(_Lane lane, int index) {
    if (index < lane.entry.sets.length) return true;
    return lane.rows[index].hasText || lane.rows.length > 1;
  }

  /// The row's second swipe (or its Delete tap) removes it; the first only
  /// slid it open, so no dialog asks again.
  void _onDeleted(_Row row) {
    final lane = row.lane;
    final index = row.index;
    // A stale gesture must not remove a row that can no longer go.
    if (index < 0 || !_canDelete(lane, index)) return;
    final sets = lane.liveSets;
    if (index < sets.length) {
      _removeLoggedSet(lane, index, sets, sets[index]);
      return;
    }
    if (identical(lane.holdRow, row)) {
      lane.holdRow = null;
      _cubit.clearHold();
    }
    if (lane.rows.length == 1) {
      // An exercise keeps a row: only what was typed goes.
      setState(row.clear);
      _keepTyped();
      return;
    }
    setState(() {
      lane.rows.removeAt(index);
      if (identical(_selected, row)) _selected = null;
      _disposeLater(row);
      if (index < lane.baseRows && lane.baseRows > 1) {
        // The page is rebuilt with a row less.
        _editPlan(lane, (sets, last) {
          if (index < sets.length) sets.removeAt(index);
          if (index < last.length) last.removeAt(index);
        });
      } else {
        if (lane.extraRows > 0) lane.extraRows--;
        _reconcile(lane);
      }
    });
    _keepTyped();
  }

  /// The value a step starts from: what is typed, else the placeholder.
  double _stepBase(_Row row, _Kind kind, SetGhost ghost) => kind == _Kind.weight
      ? parseDecimal(row.weight.text, allowNegative: true) ??
            (ghost.weight == null
                ? 0.0
                : displayWeightOf(context, ghost.weight!))
      : row.lane.parseCount(row.reps.text) ?? ghost.reps ?? 0;

  /// Moves the [kind] value of [row] by [steps], down when negative.
  void _step(_Row row, _Kind kind, int steps) {
    // The keypad outlives the page by a frame, with its ruler still moving.
    if (!mounted) return;
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return;
    final current = _stepBase(row, kind, _ghostAt(lane, index));
    final String text;
    if (kind == _Kind.weight) {
      final unit = weightUnitOf(context);
      final next = (current + unit.weightStep * steps).clamp(
        unit.lowestWeight,
        unit.highestWeight,
      );
      text = formatDecimal(next.toDouble());
    } else if (lane.timed) {
      // Five seconds a step, never under one second.
      final next = (current + KeypadSteps.holdStep * steps).clamp(
        1.0,
        maximumHoldSeconds,
      );
      text = formatDuration(next.toDouble());
    } else {
      // Stepping never goes below one rep, or below a partial rep typed in.
      final next = (current + steps).clamp(
        math.min(1.0, math.max(current, minimumReps)),
        maximumReps,
      );
      text = formatDecimal(next.toDouble());
    }
    final controller = row.controllerOf(kind);
    if (_entryModeOf(lane).usesKeypad && row.focusOf(kind).hasFocus) {
      // The next key typed starts the value over, as after focusing.
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    } else {
      controller.text = text;
    }
    if (lane.timed && kind == _Kind.reps) row.repsError = null;
    _shareStep(lane);
    setState(() {});
    _overlay?.markNeedsBuild();
    // A logged set saves right away; or once its row is left when a
    // field holds the focus; a pending one waits for Log.
    if (index < lane.liveSets.length && !row.hasFocus) _commitRow(row);
  }

  /// Passes a stepped value on to what follows it in the rows already
  /// built: the placeholders under it and the open row's comparison.
  void _shareStep(_Lane lane) {
    final sets = lane.liveSets;
    final ghosts = _ghosts(lane, sets);
    final current = _currentRow();
    for (final (index, row) in lane.rows.indexed) {
      final ghost = ghosts[index];
      row.weightHint.value = _hint(lane, _Kind.weight, ghost);
      row.repsHint.value = _hint(lane, _Kind.reps, ghost);
      if (!identical(row, current)) continue;
      final comparison = _comparison(
        lane,
        index,
        ghost,
        warmup: _isWarmup(lane, index, sets, ghosts),
      );
      if (comparison != null) row.comparison.value = comparison;
    }
  }

  /// A step from the buttons beside the value, felt when it moved. The
  /// keypad's steppers tick themselves.
  void _pressStep(_Row row, _Kind kind, int direction) {
    final controller = row.controllerOf(kind);
    final before = controller.text;
    _step(row, kind, direction);
    if (controller.text != before) Haptics.tick();
  }

  void _select(_Row row) {
    if (identical(_selected, row)) return;
    setState(() => _show(row));
  }

  Future<void> _removeExercise(_Lane lane) async {
    final sets = lane.entry.sets;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Remove ${lane.name}?',
      message: sets.isEmpty
          ? 'This will remove it from this workout.'
          : 'This will delete its ${loggedCountsLabel(sets, joiner: ' and ')} '
                'from this workout.',
      confirmLabel: 'Remove exercise',
      cancelLabel: 'Keep exercise',
      tone: ConfirmTone.destructive,
    );
    if (!confirmed || !mounted) return;
    // The page goes on with what is left of the superset.
    if (_lanes.where((other) => !identical(other, lane)).firstOrNull
        case final left?) {
      _keepTyped();
      widget.onTurnInto(left.exerciseId);
    }
    _cubit.removeExercise(lane.exerciseId);
  }

  /// Does the superset's exercises one after the other, for this workout
  /// only: the page goes on with the one being done.
  void _doSeparately() {
    _unfocus();
    _keepTyped();
    final exerciseId = _lanes[_at].exerciseId;
    widget.onTurnInto(exerciseId);
    _cubit.doSeparately(exerciseId);
  }

  // Swapping ------------------------------------------------------------

  /// Opens the choice of what to do instead.
  void _swap(_Lane lane) {
    _unfocus();
    replaceWith<void>(context, ChooseExercisePage(slotId: lane.exerciseId));
  }

  /// The gym does not have it: remembers that, then goes on to the choice.
  Future<void> _markMissing(_Lane lane, int gymId) async {
    final saved = await tryWrite(
      context,
      'gym-availability',
      () => setExerciseAvailable(
        context,
        gymId: gymId,
        exerciseId: lane.exerciseId,
        available: false,
      ),
    );
    if (!saved || !mounted) return;
    // Gone back meanwhile: this would replace the page beneath.
    if (ModalRoute.of(context)?.isCurrent ?? false) _swap(lane);
  }

  /// Back to the exercise the day plans, which the gym then has again.
  Future<void> _putBack(_Lane lane, ({int id, String name}) planned) async {
    final gym = lane.atGym?.gym;
    if (gym != null && gym.unavailableExercises.contains(planned.id)) {
      final repo = RepositoryScope.maybeOf(context);
      final saved = await tryWrite(
        context,
        'gym-availability',
        () async => repo?.gyms.setExerciseAvailable(
          gym.id,
          planned.id,
          available: true,
        ),
      );
      if (!saved || !mounted) return;
      showToast(
        context,
        '${planned.name} is back at ${gym.name}',
        duration: const Duration(seconds: 3),
      );
    }
    final back = await RepositoryScope.maybeOf(context)?.exercises
        .getById(planned.id);
    if (!mounted) return;
    final swapped = _cubit.swapExercise(
      lane.exerciseId,
      exerciseId: planned.id,
      name: planned.name,
      target: retargetFor(
        context,
        from: lane.timed,
        to: back?.timed ?? lane.timed,
      ),
    );
    if (swapped) widget.onTurnInto(planned.id);
  }

  // Build ---------------------------------------------------------------

  /// What [lane]'s rows are drawn from.
  _LaneView _viewOf(_Lane lane) {
    final sets = lane.entry.sets;
    final ghosts = _ghosts(lane, sets);
    lane.lastNotes = notesForRows(
      lane.atGym?.logged?.sets ?? const [],
      rows: lane.rows.length,
      order: lane.entry.exercise.lastOrder,
    );
    return (sets: sets, ghosts: ghosts, badges: _badges(lane, sets, ghosts));
  }

  @override
  Widget build(BuildContext context) {
    if (!TabVisibilityScope.isActiveOf(context) && _focused != null) {
      // Another tab is showing: put the keypad away with the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) => _unfocus());
    }
    if (_justFolded != null) _nextStep();
    _rowBuilt = false;
    _rowWaits = false;
    if (_justFolded == null || _logStep >= 4) _entriesShown = widget.entries;
    final current = _currentRow();
    if (current != null) _at = _lanes.indexOf(current.lane);
    final views = {for (final lane in _lanes) lane: _viewOf(lane)};
    final focused = _focused;
    final entryMode = focused == null ? null : _entryModeOf(focused.row.lane);
    final keypadOpen = entryMode?.usesKeypad ?? false;
    final reveal = _pendingReveal;
    if (keypadOpen && reveal != null) {
      _pendingReveal = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealAboveKeypad(reveal),
      );
    }

    // The value fields are Material text fields; the page paints nothing.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              _titleBar(context, _lanes[_at]),
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: EntryRoom(
                    gap: 80,
                    atRest: _deleted == null ? 96 : 96 + _undoStripHeight,
                    keypad: keypadOpen
                        ? NumberKeypad.heightOf(
                            entryMode!,
                            screen: MediaQuery.heightOf(context),
                          )
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        // Its place in the workout follows the exercise being done.
                        _kept.part('strip', [
                          _at,
                          _inOrder,
                          _entriesShown,
                          widget.title,
                          widget.startTime,
                          widget.keepsEnd,
                          widget.endTime,
                        ], () => _position(context)),
                        if (_tabbed && _hasRows) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: SegmentedControl<int>(
                              height: 40,
                              minLabelScale: 0.8,
                              segments: [
                                for (final (i, lane) in _lanes.indexed)
                                  Segment(
                                    i,
                                    '${String.fromCharCode(0x41 + i)}\u2002'
                                    '${lane.name}',
                                    semantics: lane.name,
                                  ),
                              ],
                              value: _at,
                              onChange: _showLane,
                            ),
                          ),
                          SlideTrack(
                            at: _at,
                            children: <Widget>[
                              for (final lane in _lanes)
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: _laneParts(
                                    context,
                                    lane,
                                    views[lane]!,
                                    current: current,
                                  ),
                                ),
                            ],
                          ),
                        ] else if (!_hasRows)
                          const SizedBox.shrink()
                        else if (_inOrder)
                          ..._thread(context, views, current: current)
                        else
                          ..._laneParts(
                            context,
                            _lanes.single,
                            views.values.single,
                            current: current,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: KeyedSubtree(
              key: _dockKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Rows scroll under it, and would show around the card.
                  ColoredBox(
                    color: context.theme.colors.background,
                    child: _undoStrip(),
                  ),
                  _justFolded != null && _logStep < 4 && _keptDock != null
                      ? _keptDock!
                      : _keptDock = _dock(
                          context,
                          current,
                          views[_lanes[_at]]!,
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The title bar, with the menus of the exercise being done.
  Widget _titleBar(BuildContext context, _Lane lane) => _kept.part(
    'title bar',
    [lane, lane.name, _inOrder, ..._gymSide(lane)],
    () => CustomAppBar(
      context,
      title: _isSuperset ? 'Superset' : lane.name,
      scrollTitle: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (lane.canSwap) _swapButton(context, lane),
          _menu(lane),
        ],
      ),
    ),
  );

  /// What the title bar and the notices over the rows say of [lane].
  List<Object?> _gymSide(_Lane lane) => [
    lane.atGym?.exercise,
    lane.atGym?.gym,
    lane.atGym?.machine,
    lane.atGym?.machines.length,
    lane.atGym?.logged,
    lane.atGym?.conversion,
    lane.entry.exercise.pattern,
    lane.entry.exercise.swappedFrom,
    lane.entry.exercise.plannedVariant,
    lane.canSwap,
  ];

  /// One exercise's own part of the page: what stands over its sets, a row
  /// per set and Add set.
  List<Widget> _laneParts(
    BuildContext context,
    _Lane lane,
    _LaneView view, {
    required _Row? current,
  }) => <Widget>[
    _kept.part(
      lane,
      [lane.name, lane.timed, widget.effort, ..._gymSide(lane)],
      () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ..._swapNotice(context, lane),
          ..._machine(context, lane),
          ..._conversion(context, lane),
          ..._machineSetup(context, lane),
          ..._carryOverNote(context, lane),
          if (!lane.timed) _columnHeader(context),
        ],
      ),
    ),
    for (final row in lane.rows)
      _keyed(row, _rowFrame(context, row, view, isCurrent: row == current)),
    _kept.part(
      ('add set', lane),
      const [],
      () => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: FButton(
            variant: .ghost,
            mainAxisSize: .min,
            onPress: () => _addRow(lane),
            prefix: const Icon(FLucideIcons.plus),
            child: const Text('Add set'),
          ),
        ),
      ),
    ),
  ];

  /// A superset's sets in the order they are done, a line from badge to
  /// badge through the ones done without a rest in between.
  List<Widget> _thread(
    BuildContext context,
    Map<_Lane, _LaneView> views, {
    required _Row? current,
  }) {
    final order = _order();
    bool tied(int above) =>
        above >= 0 &&
        above + 1 < order.length &&
        order[above].round > 0 &&
        order[above].round == order[above + 1].round;
    return <Widget>[
      _kept.part(
        'notices',
        [
          for (final lane in _lanes) ...[lane.name, ..._gymSide(lane)],
        ],
        () => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final lane in _lanes) ...[
              ..._swapNotice(context, lane),
              ..._machine(context, lane),
              ..._conversion(context, lane),
              if (lane.atGym?.setupNote != null)
                ..._machineSetup(context, lane),
            ],
            ..._lanes
                    .map((lane) => _carryOverNote(context, lane))
                    .where((note) => note.isNotEmpty)
                    .firstOrNull ??
                const [],
          ],
        ),
      ),
      for (final (i, (:row, :round)) in order.indexed)
        _keyed(
          row,
          CustomPaint(
            painter: tied(i)
                ? _ThreadGapPainter(color: _threadColor(context))
                : null,
            child: _rowFrame(
              context,
              row,
              views[row.lane]!,
              isCurrent: row == current,
              tiedAbove: tied(i - 1),
              tiedBelow: tied(i),
              // A round ends with a rest: its sets stand closer together.
              gap: i + 1 < order.length && order[i + 1].round != round
                  ? _roundGap
                  : _rowGap,
            ),
          ),
        ),
    ];
  }

  /// The room under a set, and under the last one of a superset's round.
  static const _rowGap = 6.0;
  static const _roundGap = 10.0;

  Color _threadColor(BuildContext context) =>
      context.theme.colors.mutedForeground.withValues(alpha: 0.65);

  /// [child] keyed by its [row]: a commit can move the row up to the slot the
  /// new set lands in, and the fields (focus included) must move along with
  /// it. A row that only moves, as another one opens, is not painted again.
  Widget _keyed(_Row row, Widget child) => RepaintBoundary(
    key: ObjectKey(row),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: child,
    ),
  );

  /// The menus of a superset name the exercise they are about.
  static const double _namingMenuWidth = 300;

  /// Swaps the exercise. Where the workout's gym is known, a small menu
  /// first asks why: it is taken, or this gym does not have it.
  Widget _swapButton(BuildContext context, _Lane lane) {
    final gym = lane.atGym?.gym;
    final once = lane.entry.exercise.pattern != null
        ? 'Choose another exercise'
        : 'Swap for this workout';
    // Two exercises on the page: say which one.
    final which = _isSuperset ? 'Swap ${lane.name}' : once;
    if (gym == null || lane.missing) {
      return AppIconButton(
        icon: swapIcon,
        tooltip: which,
        onPress: () => _swap(lane),
      );
    }
    return AppMenu(
      icon: swapIcon,
      tooltip: 'Swap exercise',
      maxWidth: _isSuperset ? _namingMenuWidth : null,
      actions: [
        MenuAction(icon: swapIcon, label: which, onPress: () => _swap(lane)),
        MenuAction(
          icon: missingIcon,
          label: 'Not at ${gym.name}',
          onPress: () => _markMissing(lane, gym.id),
        ),
      ],
    );
  }

  Widget _menu(_Lane lane) {
    final gym = lane.atGym?.gym;
    return AppMenu(
      tooltip: 'Exercise options',
      maxWidth: _isSuperset ? _namingMenuWidth : null,
      actions: [
        if (_inOrder) ...[
          MenuAction(
            icon: FLucideIcons.plus,
            label: 'Add round',
            onPress: () => _lanes.forEach(_addRow),
          ),
          if (gym != null &&
              lane.atGym!.isMachine &&
              lane.atGym!.setupNote == null)
            MenuAction(
              icon: FLucideIcons.slidersHorizontal,
              label: 'Add machine setup',
              onPress: () => showMachineSetupSheet(
                context,
                gymId: gym.id,
                gymName: gym.name,
                exerciseId: lane.exerciseId,
                exerciseName: lane.name,
                machine: lane.atGym?.machine,
              ),
            ),
        ],
        if (lane.atGym case final atGym? when atGym.isMachine) ...[
          if (!atGym.hasVariants)
            MenuAction(
              icon: FLucideIcons.plus,
              label: _isSuperset
                  ? 'New variant of ${lane.name}'
                  : 'New variant',
              onPress: () => _pickVariant(lane),
            ),
          if (atGym.hasVariants ? !atGym.asksVariant : atGym.machines.isEmpty)
            MenuAction(
              icon: machineIcon,
              label: _isSuperset
                  ? 'Another machine for ${lane.name}'
                  : 'On a different machine',
              onPress: () => _addMachine(lane),
            ),
        ],
        if (_isSuperset)
          MenuAction(
            icon: FLucideIcons.unlink2,
            label: 'Do separately today',
            onPress: _doSeparately,
          ),
        MenuAction.destructive(
          label: _isSuperset ? 'Remove ${lane.name}' : 'Remove from workout',
          onPress: () => _removeExercise(lane),
        ),
      ],
    );
  }

  /// The exercise planned here that this one replaces, or that the gym does
  /// not have this one.
  List<Widget> _swapNotice(BuildContext context, _Lane lane) {
    final planned = lane.entry.exercise.swappedFrom;
    final gym = lane.atGym?.gym;
    final Widget notice;
    if (lane.missing && lane.canSwap && gym != null) {
      notice = SwapNotice(
        icon: missingIcon,
        text: _inOrder
            ? '${lane.name} is not at ${gym.name}'
            : 'Not at ${gym.name}',
        action: 'Swap',
        onPress: () => _swap(lane),
      );
    } else if (planned != null) {
      notice = SwapNotice(
        icon: swapIcon,
        text: _inOrder
            ? '${lane.name} instead of ${planned.name}'
            : 'Instead of ${planned.name}',
        action: 'Put back',
        onPress: lane.canSwap ? () => _putBack(lane, planned) : null,
      );
    } else {
      return const [];
    }
    return <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: notice,
      ),
    ];
  }

  /// Which of the exercise's machines or variants the next sets are on, and
  /// what is known of it.
  List<Widget> _machine(BuildContext context, _Lane lane) {
    final atGym = lane.atGym;
    final exercise = atGym?.exercise;
    final machine = atGym?.machine;
    if (atGym == null ||
        exercise == null ||
        (machine == null && !atGym.hasVariants)) {
      return const [];
    }
    final label = machine == null
        ? 'Which variant is this?'
        : machineLabel(exercise, machine);
    final planned = !atGym.hasVariants || atGym.asksVariant
        ? null
        : variantById(exercise, lane.entry.exercise.plannedVariant);
    final hint = atGym.hasVariants ? _variantHint(context, lane, atGym) : null;
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SwapNotice(
              icon: machineIcon,
              text: _inOrder ? '${lane.name}: $label' : label,
              action: atGym.asksVariant ? 'Choose' : 'Change',
              onPress: () =>
                  atGym.hasVariants ? _pickVariant(lane) : _pickMachine(lane),
            ),
            if (planned != null && planned.id != atGym.variant?.id)
              SwapNotice(
                icon: FLucideIcons.calendar,
                text: 'Your split plans ${planned.name}',
                action: 'Put back',
                onPress: () => _putVariantBack(lane, planned.id),
              ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(23, 0, 0, 6),
                child: Text(
                  hint,
                  style: context.theme.typography.body.xs.copyWith(
                    color: context.theme.colors.mutedForeground,
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  /// Why no weight is suggested on the variant the next sets are on; null
  /// when one is.
  String? _variantHint(BuildContext context, _Lane lane, ExerciseAtGym atGym) {
    final gym = atGym.gym?.name;
    final logged = atGym.logged;
    final firstTime = gym == null ? 'First time here' : 'First time at $gym';
    // Inside a block "first" would only be the first of the block.
    final everything = currentBlockIn(context) == null;
    if (atGym.asksVariant) {
      const choose = 'You can log first and choose later.';
      return logged != null
          ? choose
          : everything
          ? '$firstTime, so nothing is suggested. $choose'
          : 'Nothing is suggested until then. $choose';
    }
    if (logged == null) {
      return everything
          ? 'First time on this variant, so no weight is suggested.'
          : null;
    }
    final top = logged.topSet(timed: lane.timed);
    if (atGym.previous != null || top == null) return null;
    final from = atGym.conversion?.from.phrase;
    return [
      if (everything) '$firstTime.',
      'Last ${setLabel(context, top.weight, top.reps, timed: lane.timed)}'
          '${from == null ? '' : ' $from'}.',
    ].join(' ');
  }

  /// Asks which variant the next sets are on. Those logged before anyone
  /// said were done on the one chosen now.
  Future<void> _pickVariant(_Lane lane) async {
    final atGym = lane.atGym;
    final exercise = atGym?.exercise;
    if (atGym == null || exercise == null) return;
    _unfocus();
    final id = await showVariantPicker(
      context,
      exercise: exercise,
      gymId: atGym.gym?.id,
      gymName: atGym.gym?.name,
      selectedId: atGym.machine?.id,
      planned: lane.entry.exercise.plannedVariant,
    );
    if (id == null || !mounted) return;
    // Its first variant is what it was done on so far, a new one is not.
    if (!atGym.hasVariants) await _claimUnnamed(lane, exercise.id, atGym);
    if (mounted) {
      _cubit.pickMachine(lane.exerciseId, id, claimsUnnamed: atGym.asksVariant);
    }
  }

  /// Puts the sets of this workout logged before [exerciseId] had variants on
  /// its first one, where nothing else at the gym says so.
  Future<void> _claimUnnamed(
    _Lane lane,
    int exerciseId,
    ExerciseAtGym atGym,
  ) async {
    if (lane.liveSets.every((set) => set.machineId != null)) return;
    final repo = RepositoryScope.maybeOf(context);
    final now = await repo?.exercises.getById(exerciseId);
    final gymId = atGym.gym?.id;
    if (repo == null ||
        now == null ||
        now.variants.isEmpty ||
        now.machines.any((m) => m.earlier && m.gymId == gymId)) {
      return;
    }
    final first = await repo.exercises.placeVariant(
      exerciseId,
      now.variants.first.id,
      gymId,
    );
    if (first != null && mounted) {
      _cubit.pickMachine(lane.exerciseId, first, claimsUnnamed: true);
    }
  }

  Future<void> _putVariantBack(_Lane lane, int variantId) async {
    final id = await RepositoryScope.maybeOf(context)?.exercises
        .placeVariant(lane.exerciseId, variantId, lane.atGym?.gym?.id);
    if (id != null && mounted) _cubit.pickMachine(lane.exerciseId, id);
  }

  /// Asks which machine the next sets are on.
  Future<void> _pickMachine(_Lane lane) async {
    final atGym = lane.atGym;
    final exercise = atGym?.exercise;
    if (atGym == null || exercise == null) return;
    _unfocus();
    final id = await showMachinePicker(
      context,
      exercise: exercise,
      // The gym may be one deleted since the workout started.
      gymId: atGym.gym?.id,
      selectedId: atGym.machine?.id,
      last: atGym.logged,
      loggedEarlier: lane.liveSets.any((set) => set.machineId == null),
    );
    if (id != null && mounted) _cubit.pickMachine(lane.exerciseId, id);
  }

  /// Asks for the name of another machine the next sets are on: another one
  /// of the same variant, when there are some.
  Future<void> _addMachine(_Lane lane) async {
    final atGym = lane.atGym;
    final exercise = atGym?.exercise;
    if (atGym == null || exercise == null) return;
    _unfocus();
    final id = await showAddMachineSheet(
      context,
      exercise: exercise,
      gymId: atGym.gym?.id,
      loggedEarlier: lane.liveSets.any((set) => set.machineId == null),
      variantId: atGym.variant?.id,
    );
    if (id != null && mounted) _cubit.pickMachine(lane.exerciseId, id);
  }

  /// Last time's weights converted from another machine.
  List<Widget> _conversion(BuildContext context, _Lane lane) {
    final atGym = lane.atGym;
    final conversion = atGym?.conversion;
    final logged = atGym?.logged;
    final top = logged?.topSet(timed: lane.timed);
    if (atGym == null ||
        !atGym.isMachine ||
        conversion == null ||
        !conversion.isKnown ||
        logged == null ||
        top == null) {
      return const [];
    }
    return <Widget>[
      if (_inOrder)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 4),
          child: Text(
            lane.name,
            style: context.theme.typography.body.xs.copyWith(
              color: context.theme.colors.mutedForeground,
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: GymConversionCard(
          top: top,
          date: logged.date,
          conversion: conversion,
          carryOverPercent: logged.carryOverPercent,
        ),
      ),
    ];
  }

  /// How the machine is set up at this gym.
  List<Widget> _machineSetup(BuildContext context, _Lane lane) {
    final atGym = lane.atGym;
    final gym = atGym?.gym;
    if (atGym == null || gym == null || !atGym.isMachine) return const [];
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: MachineSetupLine(
          gymId: gym.id,
          gymName: gym.name,
          exerciseId: lane.exerciseId,
          exerciseName: lane.name,
          machine: atGym.machine,
          note: atGym.setupNote,
          showsName: _inOrder,
        ),
      ),
    ];
  }

  /// Names a carried-over placeholder where the small last-time values sit
  /// under the numbers: they are a previous block's sets scaled, not a date
  /// to point at. A converted machine's card already says it.
  List<Widget> _carryOverNote(BuildContext context, _Lane lane) {
    final label = carryOverLabel(lane.previous);
    if (label == null || lane.atGym?.conversion != null) return const [];
    final theme = context.theme;
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 16, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
        ),
      ),
    ];
  }

  /// "exercise 2 of 5", or "exercises 2 and 3 of 5" for a superset in one
  /// list.
  String _place() {
    final of = widget.entries.length;
    if (_inOrder) {
      final (:start, :end) = (start: widget.run.start, end: widget.run.end);
      return 'exercises ${start + 1} ${end - start == 2 ? 'and' : 'to'} $end '
          'of $of';
    }
    final id = _lanes[_at].exerciseId;
    final index = widget.entries.indexWhere((e) => e.exercise.exerciseId == id);
    return 'exercise ${index + 1} of $of';
  }

  /// Where this exercise sits in the workout: the day, its place, the
  /// workout clock and one segment per exercise. A tap goes back to the list.
  Widget _position(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final entries = widget.entries;
    return Semantics(
      button: true,
      hint: 'Back to the workout list',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${widget.title}, ${_place()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElapsedClock(
                    start: widget.startTime,
                    keepsEnd: widget.keepsEnd,
                    end: widget.endTime,
                    style: theme.typography.body.xs.copyWith(
                      color: accents.live,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              PlanBar(
                segments: planSegments(entries, current: widget.run.start),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Last session's value for the row at [index], small under the number:
  /// null when there is none, or when [ghost] already shows it as the
  /// placeholder.
  String? _lastValue(_Lane lane, int index, _Kind kind, {SetGhost? ghost}) {
    final set = lane.lastAt(index);
    if (set == null) return null;
    // A timed set held without weight has none to recall.
    if (kind == _Kind.weight && lane.timed && set.weight == 0) return null;
    final value = kind == _Kind.weight
        ? formatDecimal(displayWeightOf(context, set.weight))
        : formatSetCount(set.reps, timed: lane.timed);
    if (ghost != null) {
      final shown = kind == _Kind.weight
          ? (ghost.weight == null
                ? null
                : formatDecimal(displayWeightOf(context, ghost.weight!)))
          : (ghost.reps == null
                ? null
                : formatSetCount(ghost.reps!, timed: lane.timed));
      if (shown == value) return null;
    }
    return value;
  }

  TextStyle _lastStyle(BuildContext context) =>
      context.theme.typography.body.xs3.copyWith(
        color: context.theme.colors.mutedForeground,
        fontWeight: FontWeight.w500,
        height: 1.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  Widget _columnHeader(BuildContext context) {
    final theme = context.theme;
    final style = theme.typography.body.xs3.copyWith(
      color: theme.colors.mutedForeground,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Row(
        children: <Widget>[
          SizedBox(width: 28, child: Text('Set', style: style)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              weightUnitOf(context).symbol,
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Text('Reps', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: _effortWidth,
            child: Text(
              widget.effort.label,
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  /// Shows [value] from the next frame on: this one is being built.
  void _setSoon(ValueNotifier<String> hint, String value) {
    if (hint.value == value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => hint.value = value);
  }

  /// The parts of the open look, and the fields both looks have.
  static bool _staysWhileFolding(Object part) => switch (part) {
    'instructions' || 'rating' || 'note' || 'labels' || 'comparison' => true,
    ('field' || 'caption', _) || ('caption' || 'step', _, _) => true,
    _ => false,
  };

  /// [row], tied to the sets above and below it in a superset's one list
  /// ([tiedAbove], [tiedBelow]), with [gap] under it.
  Widget _rowFrame(
    BuildContext context,
    _Row row,
    _LaneView view, {
    required bool isCurrent,
    bool tiedAbove = false,
    bool tiedBelow = false,
    double gap = _rowGap,
  }) {
    // The row just logged, then the one that opens; the others follow once
    // what is around them is built, one a frame.
    final waits =
        _justFolded != null &&
        !identical(row, _justFolded) &&
        !(isCurrent && _logStep > 0);
    if (waits && _logStep <= 4) {
      if (row.built case final built?) {
        _rowWaits = true;
        return built.$2;
      }
    }
    final lane = row.lane;
    final index = row.index;
    final (:sets, :ghosts, :badges) = view;
    final colors = context.theme.colors;
    final warmup = _isWarmup(lane, index, sets, ghosts);
    final ghost = ghosts[index];
    final comparison = isCurrent && !lane.timed
        ? _comparison(lane, index, ghost, warmup: warmup)
        : null;
    final record =
        row.weightError == null &&
        row.repsError == null &&
        _recordIndex(lane, sets) == index;
    final weightHint = _hint(lane, _Kind.weight, ghost);
    final repsHint = _hint(lane, _Kind.reps, ghost);
    final planned = lane.plannedAt(index);
    // A row only builds again once something it shows changes. Its fields
    // show their own text, and [_shareStep] keeps the rest up to date while
    // the value is stepped.
    final look = (
      (lane.name, lane.timed, _entryModeOf(lane), widget.effort),
      (index, isCurrent, index < sets.length, badges[index], warmup),
      (_inOrder, tiedAbove, tiedBelow, gap),
      (_rpeAt(lane, index, sets), _variantAt(lane, index, sets)),
      (_noteAt(lane, index, sets), lane.lastNotes[index]),
      (comparison != null, record, lane.bestAt(index)),
      (
        _lastValue(lane, index, _Kind.weight),
        _lastValue(lane, index, _Kind.reps),
      ),
      (row.weightError, row.repsError),
      (row.weightFocus.hasFocus, row.repsFocus.hasFocus),
      (
        _canDelete(lane, index),
        planned?.minReps,
        planned?.maxReps,
        planned?.instructions,
      ),
      !lane.timed
          ? null
          : (
              identical(row, lane.holdRow) ? lane.hold : null,
              row.weight.text,
              row.reps.text,
              ghost.weight,
              ghost.reps,
              _comparison(lane, index, ghost, warmup: warmup),
            ),
    );
    // What changes in the rows around the set just logged: last time's values
    // under the numbers, where the placeholders are not them already, and the
    // offer to add a note.
    final small = (
      _justLogged(index, sets),
      index < sets.length
          ? null
          : (
              _lastValue(lane, index, _Kind.weight, ghost: ghost),
              _lastValue(lane, index, _Kind.reps, ghost: ghost),
            ),
    );
    final built = row.built;
    final same =
        built != null &&
        built.$1 == look &&
        (comparison == null || row.comparison.value == comparison);
    if (same) {
      _setSoon(row.weightHint, weightHint);
      _setSoon(row.repsHint, repsHint);
      if (row.small == small) return built.$2;
    }
    if (built != null && waits && _rowBuilt) {
      _rowWaits = true;
      return built.$2;
    }
    _rowBuilt = true;
    final opens = built != null && isCurrent && !row.wasOpen;
    final kept = KeptParts();
    if (same) {
      // The parts that show what changed are made again by themselves.
      kept.takeFrom(row.kept, (_) => true);
    } else {
      row.weightHint = ValueNotifier(weightHint);
      row.repsHint = ValueNotifier(repsHint);
      if (comparison != null) row.comparison = ValueNotifier(comparison);
      // A row that folds keeps what it leaves as it was, and its fields.
      if (row.wasOpen && !isCurrent) {
        kept.takeFrom(row.kept, _staysWhileFolding);
      }
    }
    row
      ..small = small
      ..wasOpen = isCurrent
      ..kept = kept;
    final frame = Focus(
      // A logged set saves its edits when focus leaves the row's fields (a
      // pending one only keeps what was typed); the wrapper must not capture focus or join traversal.
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) _commitRow(row);
      },
      child: SwipeToDelete(
        canDelete: _canDelete(lane, index),
        onDelete: () => _onDeleted(row),
        // The page color under the row's own rounded tint: the delete
        // background never shows at rest, the corners stay round.
        surface: colors.background,
        // The gap to the next row folds away with a deleted row.
        padding: EdgeInsets.only(bottom: gap),
        // Switching the set being done folds one row and opens the other in
        // one motion: the frame, the numbers and the labels each move from
        // one look to the other. The fields keep their keys, so they never
        // jump or lose their focus.
        child: SetRowMotion(
          open: isCurrent,
          logged: index < sets.length,
          comparing: comparison != null,
          record: record,
          best: lane.bestAt(index),
          still: _still,
          onOpening: _followOpening,
          builder: (context, motion, looks) => _setRow(
            context,
            row,
            view,
            open: isCurrent,
            motion: motion,
            looks: looks,
            kept: kept,
            opens: opens && !Motion.reduced(context),
            tiedAbove: tiedAbove,
            tiedBelow: tiedBelow,
          ),
        ),
      ),
    );
    row.built = (look, frame);
    return frame;
  }

  /// The row at [index], [motion] of the way between its folded look (a
  /// line: badge, weight × reps, rating, tick) and its open one (the set
  /// being done: outlined in blue, its set and target on the outline,
  /// bigger numbers, the rating strip under them). Both share the line, so
  /// the numbers glide into place while the badge, rating and tick fold
  /// away to the sides and the rest grows in under them.
  ///
  /// In a superset's one list the folded row is the exercise's name over the
  /// set, and closes as the open one grows.
  ///
  /// It is built as a look comes or goes, not on the frames of the motion: what
  /// moves reads [motion] itself (`set_row_motion.dart`), and what is there
  /// either way is [kept].
  Widget _setRow(
    BuildContext context,
    _Row row,
    _LaneView view, {
    required bool open,
    required SetMotion motion,
    required SetLooks looks,
    required KeptParts kept,
    required bool opens,
    required bool tiedAbove,
    required bool tiedBelow,
  }) {
    final lane = row.lane;
    final index = row.index;
    final (:sets, :ghosts, :badges) = view;
    final named = _inOrder;
    final logged = index < sets.length;
    final accents = TrackerAccents.of(context);
    final theme = context.theme;
    final colors = theme.colors;
    final ghost = ghosts[index];
    final badge = badges[index];
    final warmup = _isWarmup(lane, index, sets, ghosts);
    final rpe = _rpeAt(lane, index, sets);
    final note = _noteAt(lane, index, sets);
    final set = warmup ? 'warm-up' : 'set $badge';
    final who = named ? '${lane.name}, $set' : set;
    // Each look's own parts are there while it is, or on its way.
    final (open: shown, folded: closed, :comparing, record: _) = looks;
    final planned = lane.plannedAt(index);
    final instructions = planned?.instructions ?? '';

    final opened = motion.opened;
    Widget cell(_Kind kind) => _valueCell(
      context,
      row,
      kind,
      ghost: ghost,
      logged: logged,
      open: open,
      motion: named ? opened : motion,
      looks: named
          ? (open: true, folded: false, comparing: false, record: false)
          : looks,
      kept: kept,
    );

    Widget times() => kept.part(
      'times',
      const [],
      () => SetMotionPart(
        motion: named ? opened : motion,
        from: (motion) => [motion.litAt(0.41)],
        builder: (context) =>
            _times(context, lit: named ? 0 : motion.litAt(0.41)),
      ),
    );

    // What of the line only a folded row has: its rating and tick, laid out
    // once.
    Widget end() => kept.part(
      'end',
      const [],
      () => RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(width: 6),
            // A waiting set has nothing to rate or tick yet.
            if (logged || rpe != null)
              SetMotionPart(
                motion: motion,
                from: (motion) => [motion.litAt(0.77)],
                builder: (context) => _effortCell(
                  context,
                  row,
                  rpe: rpe,
                  badge: badge,
                  logged: logged,
                  lit: motion.litAt(0.77),
                ),
              )
            else
              const SizedBox(width: _effortWidth),
            const SizedBox(width: 8),
            SizedBox(
              width: 40,
              height: 40,
              child: logged
                  ? _tick(context, row, badge, motion)
                  : instructions.isEmpty
                  ? null
                  : _instructionsMark(context),
            ),
          ],
        ),
      ),
    );

    final line = lane.timed
        ? null
        : named
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: cell(_Kind.weight)),
              SizedBox(height: 52, child: Center(child: times())),
              Expanded(child: cell(_Kind.reps)),
            ],
          )
        : SetLine(
            motion: motion,
            badge: closed
                ? _leaving(
                    open,
                    kept.part(
                      'badge',
                      const [],
                      () => RepaintBoundary(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            SetMotionPart(
                              motion: motion,
                              from: (motion) => [motion.litAt(0.06)],
                              builder: (context) => _badge(
                                context,
                                row,
                                badge,
                                warmup,
                                lit: motion.litAt(0.06),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  )
                : null,
            weight: cell(_Kind.weight),
            times: times(),
            reps: cell(_Kind.reps),
            end: closed && (logged || rpe != null || instructions.isNotEmpty)
                ? _leaving(open, end())
                : null,
          );
    // A timed set's parts follow its hold too.
    Widget held(SetMotion motion) => SetMotionPart(
      motion: motion,
      from: (motion) => [motion.open, motion.logged, motion.record],
      builder: (context) => _holdSet(
        context,
        row,
        ghost: ghost,
        badge: badge,
        warmup: warmup,
        logged: logged,
        rpe: rpe,
        open: open,
        motion: motion,
        hasInstructions: instructions.isNotEmpty,
      ),
    );

    // A set reads its state from its row: a waiting one is outlined in grey,
    // the one being done in blue (the open row), a logged one filled in.
    final hasError = row.weightError != null || row.repsError != null;
    final rest = hasError ? colors.error : colors.border;
    // The parts of the open look are as wide as they are once it is open: the
    // outline getting thicker lays none of them out again.
    Widget opening(Widget child) => _leaving(
      !open,
      SetRoom.open(
        motion: motion,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: child,
        ),
      ),
    );
    // What is under the numbers has no room yet in the row's first frame.
    Widget later(Widget child) =>
        LaterFrame(arriving: opens, frames: opens ? 1 : 0, child: child);
    Widget folding(Widget child) =>
        _leaving(open, SetRoom.folded(motion: motion, child: child));
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (named && closed)
          folding(
            kept.part(
              'name',
              const [],
              () => SetMotionPart(
                motion: motion,
                from: (motion) => [for (final x in _namedLit) motion.litAt(x)],
                builder: (context) => _namedLine(
                  context,
                  row,
                  badge: badge,
                  warmup: warmup,
                  logged: logged,
                  rpe: rpe,
                  motion: motion,
                  hasInstructions: instructions.isNotEmpty,
                ),
              ),
            ),
          ),
        if (shown)
          opening(
            // A hold running takes the row for its clock.
            kept.part(
              'instructions',
              [identical(row, _holding)],
              () => AnimatedReveal(
                child: instructions.isEmpty || identical(row, _holding)
                    ? null
                    : _instructions(context, instructions),
              ),
            ),
          ),
        // A named row's fields stay there while it is folded, out of sight:
        // the keypad moves on to them before the row opens.
        if (named) opening(line ?? held(opened)) else line ?? held(motion),
        if (shown && line != null)
          opening(
            kept.part(
              'rating',
              const [],
              () => later(
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _effortStrip(context, row, rpe: rpe, badge: badge),
                ),
              ),
            ),
          ),
        // The note is under the rating while open, under the numbers when
        // folded, where the set just logged offers to add one.
        if (shown)
          opening(
            kept.part(
              'note',
              [identical(row, _holding)],
              () => later(
                AnimatedReveal(
                  child: identical(row, _holding)
                      ? null
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (lane.lastNotes[index] case final last?)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: LastNote(last),
                              ),
                            SetNoteLine(
                              note: note,
                              who: who,
                              onTap: () => _editNote(row),
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        if (closed)
          if (_variantAt(lane, index, sets) case final variant?)
            folding(
              kept.part(
                'variant',
                const [],
                () => SetMotionPart(
                  motion: motion,
                  from: (motion) => [motion.litAt(0.24)],
                  builder: (context) => Container(
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.fromLTRB(36, 0, 6, 6),
                    child: Text(
                      variant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs.copyWith(
                        color: _onFill(
                          context,
                          colors.mutedForeground,
                          motion.litAt(0.24),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        if (closed)
          folding(
            kept.part(
              'folded note',
              [_justLogged(index, sets)],
              () => AnimatedReveal(
                child: note == null && !_justLogged(index, sets)
                    ? null
                    : SetMotionPart(
                        motion: motion,
                        from: (motion) => [
                          motion.record == 0 ? 0 : 1,
                          motion.litAt(0.24),
                        ],
                        builder: (context) => SetNoteLine(
                          note: note,
                          who: who,
                          onTap: () => _editNote(row),
                          accent: accents.live,
                          ink: motion.record == 0
                              ? null
                              : Color.lerp(
                                  note == null
                                      ? accents.live
                                      : colors.foreground,
                                  accents.liveForeground,
                                  motion.litAt(0.24),
                                ),
                          padding: const EdgeInsets.fromLTRB(36, 5, 6, 7),
                        ),
                      ),
              ),
            ),
          ),
      ],
    );

    final target = planned == null ? null : SetTarget.fromPlanned(planned);
    final goal = target == null
        ? null
        : lane.timed
        ? target.timeLabel
        : '${target.label} ${target.unit}';
    final aim = logged
        ? 'Logged'
        : goal == null
        ? null
        : 'Aim for $goal';
    final aimStyle = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
    );
    final label = theme.typography.body.xs.copyWith(
      fontWeight: FontWeight.w700,
      color: accents.live,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // A folded row is a target as a whole: a tap anywhere makes it the set
      // being done. The badge, the rating and the fields keep their own taps.
      onTap: open ? null : () => _onRowTap(row),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          SetFrame(
            key: row.frameKey,
            motion: motion,
            colors: (
              background: colors.background,
              done: accents.liveSoft,
              live: accents.live,
              rest: rest,
            ),
            content: content,
            labels: shown
                ? _leaving(
                    !open,
                    kept.part(
                      'labels',
                      const [],
                      () => RepaintBoundary(
                        child: LayoutBuilder(
                          builder: (context, room) {
                            // On a small screen or in large text the set's name
                            // needs the words' room more than they do.
                            final short =
                                !logged &&
                                goal != null &&
                                _widthOf(context, who, label) +
                                        _widthOf(context, aim!, aimStyle) +
                                        32 >
                                    room.maxWidth;
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Flexible(
                                  child: Semantics(
                                    button: true,
                                    label: _spoken(
                                      row,
                                      warmup
                                          ? 'Warm-up set, tap for a working set'
                                          : 'Set $badge, tap for a warm-up',
                                    ),
                                    excludeSemantics: true,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _toggleWarmup(row),
                                      child: _legend(
                                        named
                                            ? Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: <Widget>[
                                                  Flexible(
                                                    child: Text(
                                                      lane.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: label,
                                                    ),
                                                  ),
                                                  Text(', $set', style: label),
                                                ],
                                              )
                                            : Text(
                                                warmup
                                                    ? 'Warm-up'
                                                    : 'Set $badge',
                                                style: label,
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (aim != null)
                                  _legend(
                                    Text(
                                      short ? goal : aim,
                                      maxLines: 1,
                                      style: aimStyle,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  )
                : null,
            comparison: shown && comparing
                ? _leaving(
                    !open,
                    kept.part(
                      'comparison',
                      const [],
                      () => RepaintBoundary(
                        child: Center(
                          child: IntrinsicWidth(
                            child: _legend(
                              ValueListenableBuilder(
                                valueListenable: row.comparison,
                                builder: (context, comparison, _) => Text(
                                  comparison?.text ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.body.xs.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: comparison?.isAhead ?? false
                                        ? accents.live
                                        : colors.mutedForeground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
          if (tiedAbove || tiedBelow)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ThreadPainter(
                    motion: motion,
                    color: _threadColor(context),
                    lit: accents.liveForeground.withValues(alpha: 0.65),
                    labelRoom: SetFrame.labelHeight(context) / 2,
                    above: tiedAbove,
                    below: tiedBelow,
                  ),
                ),
              ),
            ),
          if (identical(row, _holding))
            Positioned(
              top: 10,
              right: 4,
              child: HoldSizeButton(
                icon: FLucideIcons.maximize2,
                label: 'Full screen',
                color: colors.foreground,
                onTap: () => _fillScreen(row),
              ),
            ),
        ],
      ),
    );
  }

  /// How wide [text] is on one line.
  static double _widthOf(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// A tap on a folded row makes it the set being done. While a field is
  /// typed in, the keypad (or keyboard) stays up and moves on to the row's
  /// weight; the row left keeps what was typed.
  void _onRowTap(_Row row) {
    if (_holding != null) return;
    if (_focused != null) {
      _show(row);
      row.focusOf(row.lane.firstField).requestFocus();
      return;
    }
    _select(row);
  }

  /// What is wrong with a value, under it.
  Widget? _errorLine(BuildContext context, String? error) => error == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: context.theme.typography.body.xs3.copyWith(
              color: context.theme.colors.error,
              height: 1.3,
            ),
          ),
        );

  static const _effortWidth = 38.0;

  /// [label], naming the exercise first where the list has more than one.
  String _spoken(_Row row, String label) => _inOrder
      ? '${row.lane.name}, ${label[0].toLowerCase()}${label.substring(1)}'
      : label;

  String _effortSemantics(_Row row, String badge, double? rpe) {
    final who = _spoken(row, badge == 'W' ? 'Warm-up' : 'Set $badge');
    final scale = widget.effort;
    return rpe == null
        ? '$who ${scale.label}, not rated'
        : '$who ${effortLabel(scale, rpe)}';
  }

  /// Where [_namedLine] turns as a PR's fill passes.
  static const _namedLit = [0.06, 0.26, 0.77, 0.9];

  /// A superset's folded row in the one list: the exercise's name over its
  /// set, between the badge and the rating and tick every folded row has.
  Widget _namedLine(
    BuildContext context,
    _Row row, {
    required String badge,
    required bool warmup,
    required bool logged,
    required double? rpe,
    required SetMotion motion,
    required bool hasInstructions,
  }) {
    final theme = context.theme;
    final colors = theme.colors;
    final error = row.weightError ?? row.repsError;
    final best = row.lane.bestAt(row.index);
    final lit = motion.litAt(0.26);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _badge(context, row, badge, warmup, lit: motion.litAt(0.06)),
        const SizedBox(width: 8),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  row.lane.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.xs.copyWith(
                    height: 1.25,
                    color: _onFill(context, colors.mutedForeground, lit),
                  ),
                ),
                // It follows what the rows above it are typed and stepped to.
                ListenableBuilder(
                  listenable: Listenable.merge([
                    row.weight,
                    row.reps,
                    row.weightHint,
                    row.repsHint,
                  ]),
                  builder: (context, _) => Text.rich(
                    TextSpan(
                      text: _foldedLabel(row),
                      children: [
                        // A PR names what it beat.
                        if (lit > 0 && best != null)
                          TextSpan(
                            text: '  was ${personalBestLabel(context, best)}',
                            style: theme.typography.body.xs.copyWith(
                              fontWeight: FontWeight.w500,
                              color: TrackerAccents.of(context).liveForeground
                                  .withValues(alpha: lit),
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: _onFill(
                        context,
                        logged || row.hasText
                            ? colors.foreground
                            : colors.mutedForeground,
                        lit,
                      ),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (error != null)
                  Text(
                    error,
                    style: theme.typography.body.xs3.copyWith(
                      color: colors.error,
                      height: 1.3,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        // A waiting set has nothing to rate or tick yet.
        if (logged || rpe != null)
          _effortCell(
            context,
            row,
            rpe: rpe,
            badge: badge,
            logged: logged,
            lit: motion.litAt(0.77),
          )
        else
          const SizedBox(width: _effortWidth),
        const SizedBox(width: 8),
        SizedBox(
          width: 40,
          height: 40,
          child: logged
              ? _tick(context, row, badge, motion)
              : hasInstructions
              ? _instructionsMark(context)
              : null,
        ),
      ],
    );
  }

  /// What [row] holds, in words: "14 kg × 12", "0:45 with 10 kg", or what it
  /// aims for while nothing says more.
  String _foldedLabel(_Row row) {
    final lane = row.lane;
    final index = row.index;
    if (index < 0) return '';
    final (:weight, :reps) = _valuesAt(lane, index, _ghostAt(lane, index));
    if (weight != null && reps != null) {
      return shownSetLabel(context, weight, reps, timed: lane.timed);
    }
    if (lane.plannedAt(index) case final planned?) {
      final target = SetTarget.fromPlanned(planned);
      return lane.timed ? target.timeLabel : '${target.label} ${target.unit}';
    }
    return '${weightUnitOf(context).symbol} × reps';
  }

  /// How to do the open set, over its numbers.
  Widget _instructions(BuildContext context, String text) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            FLucideIcons.clipboardList,
            size: 18,
            color: TrackerAccents.of(context).live,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Instructions',
                  style: theme.typography.body.xs.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: theme.typography.body.sm.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// On a waiting set's folded row: it has instructions.
  Widget _instructionsMark(BuildContext context) => Icon(
    FLucideIcons.clipboardList,
    size: 18,
    color: context.theme.colors.mutedForeground,
    semanticLabel: 'Has instructions',
  );

  /// The set's rating in its own column: a tap opens the picker.
  Widget _effortCell(
    BuildContext context,
    _Row row, {
    required double? rpe,
    required String badge,
    required bool logged,
    double lit = 0,
  }) {
    final theme = context.theme;
    final style = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
      color: _onFill(
        context,
        rpe == null ? theme.colors.mutedForeground : theme.colors.foreground,
        lit,
      ),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      button: true,
      label: _effortSemantics(row, badge, rpe),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pickEffort(row),
        child: Container(
          width: _effortWidth,
          height: 40,
          alignment: Alignment.center,
          decoration: logged
              ? null
              : BoxDecoration(
                  color: theme.colors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.colors.border),
                ),
          child: Text(
            rpe == null ? '-' : formatEffort(widget.effort, rpe),
            style: style,
          ),
        ),
      ),
    );
  }

  /// [child] taking [factor] of its height and fading with that room, so it
  /// never opens empty.
  Widget _opening(double factor, Widget child, {required bool gone}) =>
      _leaving(
        gone,
        ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: factor,
            child: Opacity(
              opacity: ((factor - 0.3) / 0.7).clamp(0.0, 1.0),
              child: child,
            ),
          ),
        ),
      );

  /// What a timed set's row holds. Folded, a line: badge, time, the weight
  /// added, rating, tick. Open, the time as one big number between its
  /// steppers, with the weight and the rating below. While it is held, the
  /// clock grows over all of that with the progress to the target under it.
  /// The number moves and grows from look to look.
  Widget _holdSet(
    BuildContext context,
    _Row row, {
    required SetGhost ghost,
    required String badge,
    required bool warmup,
    required bool logged,
    required double? rpe,
    required bool open,
    required SetMotion motion,
    required bool hasInstructions,
  }) {
    final lane = row.lane;
    final index = row.index;
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    final hold = identical(row, lane.holdRow) ? lane.hold : null;
    final holding = hold?.isRunning ?? false;
    final t = motion.open;
    final lit = motion.litAt(0.26);
    final best = lane.bestAt(index);
    final shown = open || t > 0;
    final hasTime = logged || row.reps.text.isNotEmpty;
    final last = _lastValue(lane, index, _Kind.reps);
    final quiet = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    // The weight on the folded line: what is logged or typed, or on a
    // waiting set the one it takes.
    final typedWeight = parseDecimal(row.weight.text, allowNegative: true);
    final weight = typedWeight == null
        ? (logged ? 0.0 : ghost.weight ?? 0.0)
        : kilogramsFromDisplay(context, typedWeight);
    final caption = _holdCaption(
      context,
      row,
      ghost,
      warmup: warmup,
      hasTime: hasTime,
      last: last,
      style: quiet,
    );

    return RowMotion(
      open: holding,
      // The clock takes more room than the set did: keep it clear of the
      // dock.
      onOpening: _followOpening,
      builder: (context, held) => HoldTicker(
        hold: hold,
        builder: (context, reading) {
          final h = held.open;
          final size = _lerp(_lerp(16, 54, t), 96, h);
          final number = holding && reading != null
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    holdClockLabel(reading),
                    maxLines: 1,
                    style: holdNumberStyle(context, size),
                  ),
                )
              : HoldTimeField(
                  fieldKey: row.repsKey,
                  controller: row.reps,
                  focusNode: row.repsFocus,
                  hint: row.repsHint,
                  size: size,
                  accent: accents.live,
                  color: _onFill(context, colors.foreground, lit),
                  enabled: open,
                  onChanged: _onTyped,
                );
          Widget stepper(int direction) => _fold(
            t * (1 - h),
            direction < 0
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            _leaving(
              !open || holding,
              HoldStepButton(
                direction: direction,
                onStep: (steps) => _pressStep(row, _Kind.reps, steps),
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Room for the full screen arrows over the clock.
              SizedBox(height: 26 * h),
              SizedBox(
                height: _lerp(_lerp(40, 66, t), 106, h),
                child: Row(
                  children: <Widget>[
                    _fold(
                      1 - t,
                      AlignmentDirectional.centerEnd,
                      _leaving(
                        open,
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 12),
                          child: _badge(
                            context,
                            row,
                            badge,
                            warmup,
                            lit: motion.litAt(0.06),
                          ),
                        ),
                      ),
                    ),
                    if (shown) stepper(-1),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional(t - 1, 0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(child: number),
                            if (weight != 0)
                              _fold(
                                1 - t,
                                AlignmentDirectional.centerStart,
                                _leaving(
                                  open,
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      start: 10,
                                    ),
                                    child: Text(
                                      addedWeightLabel(context, weight),
                                      maxLines: 1,
                                      style: quiet.copyWith(
                                        color: _onFill(
                                          context,
                                          colors.mutedForeground,
                                          lit,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (lit > 0 && best != null)
                              _fold(
                                lit,
                                AlignmentDirectional.centerStart,
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 10,
                                  ),
                                  child: Text(
                                    'was ${personalBestLabel(context, best)}',
                                    maxLines: 1,
                                    style: quiet.copyWith(
                                      color: accents.liveForeground,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (shown) stepper(1),
                    _fold(
                      1 - t,
                      AlignmentDirectional.centerStart,
                      _leaving(
                        open,
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (logged || rpe != null)
                              _effortCell(
                                context,
                                row,
                                rpe: rpe,
                                badge: badge,
                                logged: logged,
                                lit: motion.litAt(0.77),
                              ),
                            const SizedBox(width: 8),
                            if (logged)
                              SizedBox(
                                width: 40,
                                height: 40,
                                child: _tick(context, row, badge, motion),
                              )
                            else if (hasInstructions)
                              SizedBox(
                                width: 40,
                                height: 40,
                                child: _instructionsMark(context),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (shown && h < 1)
                _opening(
                  t * (1 - h),
                  gone: !open || holding,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SizedBox(height: 4),
                      Center(child: caption),
                      const SizedBox(height: 6),
                      Center(
                        child: AddedWeightField(
                          fieldKey: row.weightKey,
                          controller: row.weight,
                          focusNode: row.weightFocus,
                          accent: accents.live,
                          ghost: logged || ghost.weight == null
                              ? null
                              : displayWeightOf(context, ghost.weight!),
                          onChanged: _onTyped,
                        ),
                      ),
                      // There is nothing to rate before the hold is done.
                      AnimatedReveal(
                        child: !hasTime
                            ? null
                            : Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: _effortStrip(
                                  context,
                                  row,
                                  rpe: rpe,
                                  badge: badge,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              if (h > 0 && reading != null)
                _opening(
                  h,
                  gone: !holding,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        HoldProgress(
                          reading: reading,
                          color: accents.live,
                          track: accents.liveSoft,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          holdStatus(reading, last: last),
                          textAlign: TextAlign.center,
                          style: theme.typography.body.sm.copyWith(
                            color: colors.mutedForeground,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The line under a timed set's number: what is wrong with it, how it
  /// compares with last time, or before there is one what it did last time.
  Widget _holdCaption(
    BuildContext context,
    _Row row,
    SetGhost ghost, {
    required bool warmup,
    required bool hasTime,
    required String? last,
    required TextStyle style,
  }) {
    final lane = row.lane;
    final index = row.index;
    Widget line(String text, [TextStyle? own]) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: own ?? style,
    );
    final error = row.repsError ?? row.weightError;
    if (error != null) {
      return line(error, style.copyWith(color: context.theme.colors.error));
    }
    if (!hasTime) {
      return line(last == null ? 'tap to type' : 'last $last, tap to type');
    }
    final comparison = _comparison(lane, index, ghost, warmup: warmup);
    if (comparison == null) {
      return line(
        last == null || _isLastWarmup(lane, index) != warmup
            ? 'tap to change'
            : 'same as last time',
      );
    }
    return line(
      comparison.text,
      style.copyWith(
        fontWeight: FontWeight.w600,
        color: comparison.isAhead ? TrackerAccents.of(context).live : null,
      ),
    );
  }

  bool _isLastWarmup(_Lane lane, int index) {
    return lane.lastAt(index)?.isWarmup ?? false;
  }

  void _onTyped() {
    setState(() {});
    _overlay?.markNeedsBuild();
  }

  /// The open row's rating in one tap (see [EffortStrip]).
  Widget _effortStrip(
    BuildContext context,
    _Row row, {
    required double? rpe,
    required String badge,
  }) => EffortStrip(
    scale: widget.effort,
    rpe: rpe,
    who: _spoken(row, badge == 'W' ? 'warm-up' : 'set $badge'),
    onRate: (rpe) => _rate(row, rpe),
    onMore: () => _pickEffort(row),
  );

  /// The values of the set at [index], the weight in the unit shown: what is
  /// typed, else its placeholder's.
  ({double? weight, double? reps}) _valuesAt(
    _Lane lane,
    int index,
    SetGhost ghost,
  ) => (
    weight:
        parseDecimal(lane.rows[index].weight.text, allowNegative: true) ??
        (ghost.weight == null
            ? (lane.timed ? 0.0 : null)
            : displayWeightOf(context, ghost.weight!)),
    reps: lane.parseCount(lane.rows[index].reps.text) ?? ghost.reps,
  );

  /// How the open row at [index] compares with the same set last time, from
  /// what is typed or prefilled, or with the best ever once it is more than
  /// that. Null when there is no such set, when it was of the other kind
  /// (warm-up against working), or nothing differs.
  SetComparison? _comparison(
    _Lane lane,
    int index,
    SetGhost ghost, {
    required bool warmup,
  }) {
    final (:weight, :reps) = _valuesAt(lane, index, ghost);
    if (weight == null || reps == null) return null;
    if (!warmup) {
      final best = _bestFor(lane, index, lane.liveSets);
      if (best != null &&
          best.isBeatenBy(
            weight: kilogramsFromDisplay(context, weight),
            reps: reps,
          )) {
        return compareWithBest(
          value: best.timed ? reps : weight,
          best: best.timed ? best.value : displayWeightOf(context, best.value),
          unit: weightUnitOf(context).symbol,
          timed: best.timed,
          about: best.converted,
        );
      }
    }
    final last = lane.lastAt(index);
    if (last == null) return null;
    if (last.isWarmup != warmup) return null;
    return compareWithLast(
      timed: lane.timed,
      weight: weight,
      reps: reps,
      lastWeight: displayWeightOf(context, last.weight),
      lastReps: last.reps,
      unit: weightUnitOf(context).symbol,
      carryOverPercent: lane.previous?.carryOverPercent,
    );
  }

  /// A label sitting on the open row's outline.
  Widget _legend(Widget child) => Builder(
    builder: (context) => Container(
      height: SetFrame.labelHeight(context),
      color: context.theme.colors.background,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      // As wide as its words, however much room there is.
      child: Center(widthFactor: 1, child: child),
    ),
  );

  /// [color] on a row filled in for a PR, [lit] of the way.
  Color _onFill(BuildContext context, Color color, double lit) =>
      Color.lerp(color, TrackerAccents.of(context).liveForeground, lit)!;

  Widget _times(BuildContext context, {double lit = 0}) => SizedBox(
    width: 18,
    child: Text(
      '×',
      textAlign: TextAlign.center,
      style: context.theme.typography.body.xs.copyWith(
        color: _onFill(context, context.theme.colors.mutedForeground, lit),
      ),
    ),
  );

  /// [child] at [factor] of its width, clipped and faded with it: the parts
  /// of a row that come and go as it opens or folds.
  Widget _fold(double factor, AlignmentGeometry alignment, Widget child) {
    if (factor <= 0) return const SizedBox.shrink();
    if (factor >= 1) return child;
    return ClipRect(
      child: Align(
        alignment: alignment,
        widthFactor: factor,
        child: Opacity(opacity: factor, child: child),
      ),
    );
  }

  /// [child] while it is on its way out ([gone]): no taps, no semantics.
  Widget _leaving(bool gone, Widget child) => IgnorePointer(
    ignoring: gone,
    child: ExcludeSemantics(excluding: gone, child: child),
  );

  /// The [kind] value of the row at [index], [motion] of the way from its folded
  /// look (the number alone, last time's under a waiting one when the
  /// placeholder is not it already) to its open one (outlined and bigger, last time's value
  /// or the unit under it, and with the phone keyboard, steppers on either
  /// side). It is one field throughout, so the number moves into place
  /// instead of being swapped, and keeps its focus.
  Widget _valueCell(
    BuildContext context,
    _Row row,
    _Kind kind, {
    required SetGhost ghost,
    required bool logged,
    required bool open,
    required SetMotion motion,
    required SetLooks looks,
    required KeptParts kept,
  }) {
    final lane = row.lane;
    final index = row.index;
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    // With the steppers in the keypad the box is the number alone, outlined
    // while the keypad types into it.
    final bare = _entryModeOf(lane).usesKeypad;
    final error = kind == _Kind.weight ? row.weightError : row.repsError;
    final large = looks.open;

    final style = _lastStyle(context);
    Widget line(String text, [Color? color]) => kept.part(
      ('caption', kind, text),
      const [],
      () => RepaintBoundary(
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: color == null ? style : style.copyWith(color: color),
        ),
      ),
    );
    // A logged set is done with last time's values, and a waiting row's
    // placeholder usually shows them already.
    final folded = logged ? null : _lastValue(lane, index, kind, ghost: ghost);
    final last = _lastValue(lane, index, kind);
    final opened = last == null
        ? (kind == _Kind.weight ? weightUnitOf(context).symbol : 'reps')
        : 'last $last';
    final best = lane.bestAt(index);

    Widget? stepper(int direction) => bare || !large
        ? null
        : _leaving(
            !open,
            kept.part(
              ('step', kind, direction),
              const [],
              () => RepaintBoundary(child: _stepButton(row, kind, direction)),
            ),
          );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: open && bare ? () => row.focusOf(kind).requestFocus() : null,
      child: SetNumber(
        motion: motion,
        large: large,
        smallHeight: MediaQuery.textScalerOf(context).scale(_foldedSize) * 1.15,
        smallScale: _foldedSize / _openSize,
        background: colors.background,
        outline: error != null
            ? colors.error
            : bare && row.focusOf(kind).hasFocus
            ? accents.live
            : colors.border,
        lit: kind == _Kind.weight ? 0.26 : 0.56,
        field: kept.part(
          ('field', kind),
          [large],
          () => RepaintBoundary(
            child: SetMotionPart(
              motion: motion,
              from: (motion) => [
                motion.litAt(kind == _Kind.weight ? 0.26 : 0.56),
              ],
              builder: (context) => _valueField(
                context,
                row,
                kind,
                large: large,
                lit: motion.litAt(kind == _Kind.weight ? 0.26 : 0.56),
              ),
            ),
          ),
        ),
        less: stepper(-1),
        more: stepper(1),
        folded: folded != null && looks.folded ? line(folded) : null,
        opened: large ? line(opened) : null,
        // A PR names the weight it beat, where last time's stood.
        record: kind == _Kind.weight && best != null && looks.record
            ? line(
                'was ${personalBestLabel(context, best, symbol: false)}',
                accents.liveForeground,
              )
            : null,
        error: _errorLine(context, error),
      ),
    );
  }

  /// How big a set's numbers are, in the folded row and in the open one.
  double get _foldedSize => context.theme.typography.body.sm.fontSize ?? 14;
  static const _openSize = 22.0;

  Widget _stepButton(_Row row, _Kind kind, int direction) => StepButton(
    what: kind == _Kind.weight ? 'weight' : 'reps',
    direction: direction,
    onStep: (direction) => _pressStep(row, kind, direction),
  );

  /// What an empty [kind] field shows: its placeholder, else what goes there.
  String _hint(_Lane lane, _Kind kind, SetGhost ghost) => kind == _Kind.weight
      ? (ghost.weight == null || (lane.timed && ghost.weight == 0)
            ? weightUnitOf(context).symbol
            : formatDecimal(displayWeightOf(context, ghost.weight!)))
      : (ghost.reps == null
            ? (lane.timed ? formatDuration(0) : 'Reps')
            : lane.formatCount(ghost.reps!));

  Widget _valueField(
    BuildContext context,
    _Row row,
    _Kind kind, {
    required bool large,
    required double lit,
  }) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final isWeight = kind == _Kind.weight;
    final controller = row.controllerOf(kind);
    // Large text grows the open number only as far as its room is high.
    final openSize = math.min(
      _openSize,
      _openSize *
          SetNumber.openHeight /
          (MediaQuery.textScalerOf(context).scale(_openSize) * 1.15),
    );
    final textStyle =
        (large
                ? theme.typography.body.xl.copyWith(fontSize: openSize)
                : theme.typography.body.sm)
            .copyWith(
              fontWeight: large ? FontWeight.w700 : FontWeight.w600,
              height: 1.15,
              color: _onFill(context, theme.colors.foreground, lit),
              fontFeatures: const [FontFeature.tabularFigures()],
            );
    // On the Material style the field puts its own text on.
    final hintStyle = Theme.of(context).textTheme.bodyLarge!
        .merge(textStyle)
        .copyWith(color: theme.colors.mutedForeground);

    // The open number stands in the middle of its room, which is taller.
    final above = large
        ? math.max(
            0.0,
            (SetNumber.openHeight -
                    MediaQuery.textScalerOf(context).scale(_openSize) * 1.15) /
                2,
          )
        : 0.0;

    final entryMode = _entryModeOf(row.lane);
    final keypad = entryMode.usesKeypad;
    final hint = ValueListenableBuilder(
      valueListenable: row.hintOf(kind),
      builder: (context, hint, _) =>
          Text(hint, textAlign: TextAlign.center, style: hintStyle),
    );
    final field = FieldRoom(
      keypad: keypad
          ? NumberKeypad.heightOf(
              entryMode,
              screen: MediaQuery.heightOf(context),
            )
          : null,
      focusNode: row.focusOf(kind),
      builder: (scrollPadding) => TextField(
        key: isWeight ? row.weightKey : row.repsKey,
        controller: controller,
        focusNode: row.focusOf(kind),
        keyboardType: keypad
            ? TextInputType.none
            : TextInputType.numberWithOptions(decimal: true, signed: isWeight),
        inputFormatters: [DecimalInputFormatter(allowNegative: isWeight)],
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        style: textStyle,
        cursorColor: accents.live,
        showCursor: true,
        // The rows sit inside the swipe-to-delete wrapper: no selection
        // handles, so a horizontal swipe never drags a selection instead.
        enableInteractiveSelection: false,
        // Without it the field puts its handles in the app's overlay, though
        // nobody sees them, and everything in the overlay builds again.
        contextMenuBuilder: null,
        textInputAction: isWeight ? TextInputAction.next : TextInputAction.done,
        onSubmitted: (_) => isWeight
            ? row.repsFocus.requestFocus()
            : FocusScope.of(context).unfocus(),
        onChanged: (_) {
          setState(() {});
          _overlay?.markNeedsBuild();
        },
        scrollPadding: scrollPadding,
        // Desktop's compact density moves a collapsed field's text 4 px down.
        decoration: InputDecoration.collapsed(hintText: null, hint: hint)
            .copyWith(
              visualDensity: VisualDensity.standard,
              contentPadding: EdgeInsets.symmetric(vertical: above),
            ),
      ),
    );
    final place = _allRows.takeWhile((other) => !identical(other, row)).length;
    return ValueListenableBuilder(
      valueListenable: _fieldRows,
      builder: (context, rows, field) =>
          rows == null || place < rows || row.hasFocus
          ? field!
          : controller.text.isEmpty
          ? hint
          : Text(
              controller.text,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: hintStyle.copyWith(color: textStyle.color),
            ),
      child: field,
    );
  }

  Widget _badge(
    BuildContext context,
    _Row row,
    String label,
    bool warmup, {
    double lit = 0,
  }) {
    final theme = context.theme;
    final onFill = TrackerAccents.of(context).liveForeground;
    return Semantics(
      button: true,
      label: _spoken(
        row,
        warmup
            ? 'Warm-up set, tap for a working set'
            : 'Set $label, tap for a warm-up',
      ),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _toggleWarmup(row),
        child: SizedBox(
          width: 28,
          height: 40,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color.lerp(
                  theme.colors.muted,
                  onFill.withValues(alpha: 0.18),
                  lit,
                ),
              ),
              child: Text(
                label,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _onFill(
                    context,
                    warmup
                        ? theme.colors.mutedForeground
                        : theme.colors.foreground,
                    lit,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The mark of a logged set, which grows in as it is logged.
  Widget _tick(
    BuildContext context,
    _Row row,
    String badge,
    SetMotion motion,
  ) => SetTick(
    motion: motion,
    child: SetMotionPart(
      motion: motion,
      from: (motion) => [motion.litAt(0.9)],
      builder: (context) =>
          _loggedMark(context, row, badge, lit: motion.litAt(0.9)),
    ),
  );

  /// A logged set's tick, or PR. Only the dock logs, so a stray tap on a
  /// waiting row never saves it.
  Widget _loggedMark(
    BuildContext context,
    _Row row,
    String label, {
    required double lit,
  }) {
    final best = row.lane.bestAt(row.index);
    final logged = _spoken(
      row,
      label == 'W' ? 'Warm-up logged' : 'Set $label logged',
    );
    return Semantics(
      label: lit == 0 || best == null
          ? logged
          : '$logged, a PR, your best was ${personalBestLabel(context, best)}',
      excludeSemantics: true,
      child: Center(
        child: LoggedMark(size: 28, record: lit, lit: lit),
      ),
    );
  }

  /// The dock of a timed set walks through it: Start hold, then Stop, then
  /// Log, with the other way on beside it.
  Widget _holdDock(BuildContext context, _Row row, _LaneView view) {
    final lane = row.lane;
    final index = row.index;
    final (sets: _, :ghosts, :badges) = view;
    final hold = identical(row, lane.holdRow) ? lane.hold : null;
    final holding = hold?.isRunning ?? false;
    final hasTime = row.reps.text.isNotEmpty;
    final lastTime = ghosts[index].reps;
    final lastSetAt = widget.lastSetAt;
    final Widget step;
    if (holding) {
      step = HoldTicker(
        hold: hold,
        builder: (context, reading) => HoldStopButton(reading: reading!),
      );
    } else if (hasTime) {
      step = Row(
        children: <Widget>[
          _SecondAction(
            label: hold == null ? 'Start hold' : 'Redo',
            onPress: () => _startHold(row),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AccentButton(
              large: true,
              label: _logLabel(lane, index, ghosts, badges),
              onPress: () => _logRow(row),
            ),
          ),
        ],
      );
    } else {
      step = Row(
        children: <Widget>[
          Expanded(
            child: AccentButton(
              large: true,
              label: 'Start hold',
              onPress: () => _startHold(row),
            ),
          ),
          if (lastTime != null) ...[
            const SizedBox(width: 8),
            _SecondAction(
              label: 'Log ${formatDuration(lastTime)}',
              onPress: () => _logRow(row),
            ),
          ],
        ],
      );
    }
    return WorkoutDock(
      leading: holding || hasTime || lastSetAt == null
          ? null
          : RestTime(since: lastSetAt, rest: widget.rest),
      child: AnimatedSwap(
        child: KeyedSubtree(key: ValueKey((holding, hasTime)), child: step),
      ),
    );
  }

  Widget _dock(BuildContext context, _Row? current, _LaneView view) {
    final (:sets, :ghosts, :badges) = view;
    final lastSetAt = widget.lastSetAt;
    final pending = current != null && current.index >= sets.length;
    final Widget button;
    if (pending && current.lane.timed) {
      return _holdDock(context, current, view);
    }
    if (pending) {
      final rating = current.rpe;
      final label = _logLabel(current.lane, current.index, ghosts, badges);
      // The page builds often while a set waits to be logged.
      return _kept.part(
        'dock',
        [current, label, rating, widget.effort, lastSetAt, widget.rest],
        () => _dockOf(
          AccentButton(
            large: true,
            // The rest clock takes its share of the row: the label keeps the
            // room.
            prefix: lastSetAt == null ? FLucideIcons.check : null,
            label: label,
            // A new set crossfades the label; typing updates it in place.
            labelKey: ('log', current),
            // The rating rides along on the side: weight and reps lead.
            trailing: rating == null
                ? null
                : effortLabel(widget.effort, rating),
            onPress: () => _logRow(current),
          ),
        ),
      );
    } else if (current != null) {
      button = AccentButton(
        large: true,
        label: 'Done',
        labelKey: ('done', current),
        onPress: _unfocus,
      );
    } else if (_nextDue()?.lane case final lane?) {
      // The tab that shows is done, another exercise of the superset is not.
      button = AccentButton(
        large: true,
        label: 'Next: ${lane.name}',
        labelKey: ('next', lane.exerciseId),
        suffix: FLucideIcons.chevronRight,
        onPress: () => _showLane(_lanes.indexOf(lane)),
      );
    } else if (widget.next case final next?) {
      button = AccentButton(
        large: true,
        label: 'Next: ${next.exercise.name}',
        labelKey: ('next', next.exercise.exerciseId),
        suffix: FLucideIcons.chevronRight,
        onPress: () => replaceWith<void>(
          context,
          workoutRowPage(_cubit.state, next.exercise.exerciseId),
        ),
      );
    } else if (widget.isPlan) {
      button = AccentButton(
        large: true,
        label: 'Finish workout',
        labelKey: 'finish',
        // An open exercise picked in the sheet takes this page's place.
        onPress: () => finishWorkout(
          context,
          openExercise: (id) {
            final at = _lanes.indexWhere((lane) => lane.exerciseId == id);
            at < 0
                ? replaceWith<void>(context, workoutRowPage(_cubit.state, id))
                : _showLane(at);
          },
        ),
      );
    } else {
      // A free workout grows one exercise at a time from its list.
      button = AccentButton(
        large: true,
        label: 'Back to workout',
        labelKey: 'back',
        onPress: () => Navigator.of(context).maybePop(),
      );
    }
    return _dockOf(button);
  }

  /// [button] beside the rest clock.
  Widget _dockOf(Widget button) => WorkoutDock(
    leading: widget.lastSetAt == null
        ? null
        : RestTime(since: widget.lastSetAt!, rest: widget.rest),
    child: button,
  );
}

/// The quieter of two buttons in the dock, as tall as the other one.
class _SecondAction extends StatelessWidget {
  const _SecondAction({required this.label, required this.onPress});

  final String label;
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
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: theme.colors.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.colors.border),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

bool _sameKg(double stored, double committed) =>
    (stored - committed).abs() < 1e-9;

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// How far from a set row's leading edge the middle of its badge is: the
/// thread through a superset's round runs there.
const _threadX = 23.0;

void _paintThread(Canvas canvas, Color color, double from, double to) {
  if (to <= from) return;
  canvas.drawRect(
    Rect.fromLTRB(_threadX - 1, from, _threadX + 1, to),
    Paint()..color = color,
  );
}

/// The thread through a superset's round on one of its rows: from the top
/// edge to the badge, and from the badge on down. On an open row, which has
/// no badge, it meets the outline.
class _ThreadPainter extends CustomPainter {
  _ThreadPainter({
    required this.motion,
    required this.color,
    required this.lit,
    required this.labelRoom,
    required this.above,
    required this.below,
  }) : super(repaint: motion);

  final SetMotion motion;

  /// How far an open row's labels stand out over its outline.
  final double labelRoom;

  /// On the page, and on a row filled in for a PR.
  final Color color;
  final Color lit;
  final bool above;
  final bool below;

  /// Where a folded row's badge starts and ends.
  static const _badgeTop = 14.0;
  static const _badgeBottom = 42.0;

  @override
  void paint(Canvas canvas, Size size) {
    final open = motion.open;
    final color = Color.lerp(this.color, lit, motion.litAt(0.06))!;
    if (above) {
      _paintThread(canvas, color, 0, _lerp(_badgeTop, labelRoom, open));
    }
    if (below) {
      _paintThread(
        canvas,
        color,
        // The outline ends above the comparison's midline.
        _lerp(
          _badgeBottom,
          size.height - labelRoom * open * motion.compare,
          open,
        ),
        size.height,
      );
    }
  }

  @override
  bool shouldRepaint(_ThreadPainter old) =>
      !identical(motion, old.motion) ||
      color != old.color ||
      lit != old.lit ||
      labelRoom != old.labelRoom ||
      above != old.above ||
      below != old.below;
}

/// The thread through the gap under a row: behind the row, so a swipe slides
/// the row and not the gap.
class _ThreadGapPainter extends CustomPainter {
  const _ThreadGapPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _paintThread(
    canvas,
    color,
    size.height - _ExerciseBodyState._rowGap,
    size.height,
  );

  @override
  bool shouldRepaint(_ThreadGapPainter old) => color != old.color;
}
