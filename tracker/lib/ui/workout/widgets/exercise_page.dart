import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/domain/services/set_prefill.dart';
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
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/set_note.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/slide_up_panel.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/weight_confirmation.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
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
import 'machine_setup.dart';
import 'personal_best.dart';
import 'plan_bar.dart';
import 'rest_time.dart';
import 'set_comparison.dart';
import 'swap_exercise.dart';
import 'swap_parts.dart';
import 'workout_dock.dart';
import 'workout_entries.dart';

/// One exercise of the running workout on its own page: where it sits in the
/// workout, a row per set with weight and reps side by side (last time's
/// values small under each), the set being done opened up with steppers and
/// its rating, and the next step docked in thumb reach: Log, then Next, then
/// Finish.
class ExercisePage extends StatefulWidget {
  const ExercisePage({super.key, required this.exerciseId});

  final int exerciseId;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  bool _closing = false;

  /// The exercise shown: [ExercisePage.exerciseId] until it is swapped for
  /// another one, which the page then turns into.
  late int _exerciseId = widget.exerciseId;

  /// The exercise left the workout, or the workout ended: leave its page.
  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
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
        // Last time's sets come as they read at this workout's gym.
        Widget page(SettingsState settings) => WithExerciseAtGym(
          key: ValueKey(_exerciseId),
          exerciseId: _exerciseId,
          gymId: state.gymId,
          builder: (context, loaded) => WithPersonalBest(
            exerciseId: _exerciseId,
            builder: (context, best) {
              final atGym = loaded?.beside(entries[index].exercise);
              return _ExerciseBody(
                entry: entries[index],
                index: index,
                entries: entries,
                next: nextEntryAfter(entries, index),
                title: state.name,
                isPlan: state.planTitle != null,
                startTime: state.startTime ?? DateTime.now(),
                lastSetAt: state.lastSetAt,
                hold: state.hold?.exerciseId == _exerciseId ? state.hold : null,
                rest: restTimerLength(state, settings),
                previous: atGym?.previous,
                best: best,
                atGym: atGym,
                prefill: settings.prefillSets,
                entryMode: settings.numberEntry,
                effort: settings.effortScale,
                onSwapped: (id) => setState(() => _exerciseId = id),
              );
            },
          ),
        );
        // A swap turns the page into the other exercise's.
        Widget body(SettingsState settings) => AnimatedSwitcher(
          duration: Motion.of(context, Motion.state),
          switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
          switchOutCurve: const Interval(0.7, 1),
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: <Widget>[
              for (final page in previous)
                IgnorePointer(child: ExcludeSemantics(child: page)),
              ?current,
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

enum _Kind { weight, reps }

class _Row {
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
    required this.entry,
    required this.index,
    required this.entries,
    required this.next,
    required this.title,
    required this.isPlan,
    required this.startTime,
    required this.lastSetAt,
    required this.hold,
    required this.rest,
    required this.previous,
    required this.best,
    required this.atGym,
    required this.prefill,
    required this.entryMode,
    required this.effort,
    required this.onSwapped,
  });

  final WorkoutEntry entry;

  /// [entry]'s place in [entries], the running workout's exercises.
  final int index;
  final List<WorkoutEntry> entries;

  /// The exercise to move on to: the next one with sets left.
  final WorkoutEntry? next;

  /// The day's name ("Free workout" without a plan).
  final String title;
  final bool isPlan;
  final DateTime startTime;

  /// When the workout's last set was logged: the rest clock counts from it.
  final DateTime? lastSetAt;

  /// This exercise's set being held, or stopped and not logged yet.
  final ActiveHold? hold;

  /// The rest the timer counts down from [lastSetAt]; null while the rest
  /// clock is a stopwatch.
  final Duration? rest;

  /// Last time's sets as they read at this workout's gym.
  final PreviousPerformance? previous;

  /// The best ever before this workout, which a PR beats.
  final PersonalBest? best;

  /// The gym's side of things: how [previous] was converted, the machine's
  /// setup there.
  final ExerciseAtGym? atGym;
  final bool prefill;
  final NumberEntry entryMode;
  final EffortScale effort;

  /// This exercise was swapped for the one with the id given.
  final ValueChanged<int> onSwapped;

  @override
  State<_ExerciseBody> createState() => _ExerciseBodyState();
}

class _ExerciseBodyState extends State<_ExerciseBody> {
  final List<_Row> _rows = [];

  /// The unit the rows' weights are typed in.
  WeightUnit? _unit;

  /// Rows added with Add set to an exercise without a plan (a planned one
  /// gets the set in its plan).
  int _extraRows = 0;

  /// Kept for the writes that outlive the page's context.
  late WorkoutCubit _cubit;

  /// What was typed here before and waits for its row: rows come as last
  /// time's sets load.
  late final List<TypedSet> _toRestore = [...widget.entry.exercise.typed];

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
  Timer? _repeat;

  /// The field to lift above the keypad once the page has made room.
  GlobalKey? _pendingReveal;

  /// The dock: an opening row keeps clear of it.
  final _dockKey = GlobalKey(debugLabel: 'exercise dock');

  int get _exerciseId => widget.entry.exercise.exerciseId;

  /// Held for a time (a plank): the second field is a time ("1:30"), and
  /// the weight is optional.
  bool get _timed => widget.atGym?.exercise?.timed ?? _timedAtFirst;

  /// [_timed] until the exercise has loaded, so a plank never opens as a
  /// weight and reps.
  bool _timedAtFirst = false;

  /// How the values are typed: a timed set always on the keypad, whose keys
  /// are made for a time.
  NumberEntry get _entryMode =>
      _timed ? NumberEntry.keypadSteppers : widget.entryMode;

  /// The row being held, or whose time waits to be logged, and the hold it
  /// last followed.
  _Row? _holdRow;
  ActiveHold? _followedHold;

  /// The row whose hold runs.
  _Row? get _holding => widget.hold?.isRunning ?? false ? _holdRow : null;

  /// The count typed in a row's second field: reps, or seconds held.
  double? _parseCount(String text) =>
      _timed ? parseDuration(text) : parseDecimal(text);

  /// A count as its field shows it: "8", or "1:30" held.
  String _formatCount(double count) =>
      _timed ? formatDuration(count) : formatDecimal(count);

  /// A weight as its field shows it; a timed set without one shows none.
  String _formatWeightField(double kilograms) => _timed && kilograms == 0
      ? ''
      : formatDecimal(displayWeightOf(context, kilograms));

  /// The exercise's sets as the cubit holds them right now. Handlers read
  /// these rather than the widget's: the blur a tap causes can log a set
  /// before this page is rebuilt with it.
  List<ActiveSet> get _liveSets =>
      context.read<WorkoutCubit>().state.setsByExercise[_exerciseId] ??
      const [];

  List<PlannedSet> get _plan => widget.entry.exercise.sets;

  /// Rows ahead of the first planned one (see [leadingWarmupRows]).
  int get _lead =>
      widget.entry.exercise.leadOver(widget.prefill ? widget.previous : null);

  PlannedSet? _plannedAt(int index) => plannedForRow(index, _plan, lead: _lead);

  /// Rows the page starts with: one per planned set, warm-ups included (plus
  /// last session's opening warm-ups when prefilling a plan without any); a
  /// free exercise gets last session's row count, or one blank row.
  int get _baseRows {
    if (_plan.isNotEmpty) return _plan.length + _lead;
    final previous = widget.prefill ? widget.previous : null;
    final count = previous?.sets.length ?? 0;
    return count > 0 ? count : 1;
  }

  int _rowCountFor(int logged) => math.max(_baseRows, logged) + _extraRows;

  /// Changes the workout's plan along with the rows: [edit] gets the planned
  /// set of every row (none without a plan) and the places of last time's
  /// sets beside them.
  void _editPlan(void Function(List<PlannedSet> sets, List<int> last) edit) {
    final cubit = context.read<WorkoutCubit>();
    // Read live: an edit may follow another before the page is rebuilt.
    final exercise = cubit.state.plan
        .where((e) => e.exerciseId == _exerciseId)
        .firstOrNull;
    if (exercise == null) return;
    final previous = widget.previous?.sets ?? const <WorkoutSet>[];
    final lead = exercise.leadOver(widget.prefill ? widget.previous : null);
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
    cubit.setPlannedSets(_exerciseId, [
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
  void _movePlanned(int from, int to) {
    if (from == to) return;
    _editPlan((sets, last) {
      if (math.max(from, to) < sets.length) {
        sets.insert(to, sets.removeAt(from));
      }
      if (math.max(from, to) < last.length) {
        last.insert(to, last.removeAt(from));
      }
    });
  }

  /// What no typed value changes, kept between builds: a step of the number
  /// entry's ruler rebuilds the page on every frame of a drag, so it must
  /// only build what it changes. New data, a new theme or a new screen size
  /// drop them ([_forget]), like the rows ([_Row.built]).
  Widget? _appBar;
  Widget? _head;

  void _forget() {
    _appBar = null;
    _head = null;
    for (final row in _rows) {
      row.built = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cubit = context.read<WorkoutCubit>();
    _timedAtFirst = isTimedExercise(context, _exerciseId);
    _followUnit();
    _forget();
    if (_rows.isEmpty) {
      _reconcile();
      _followHold();
      // Back on a hold already running: its clock may open under the dock.
      if (_holding case final row?) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final frame = row.frameKey.currentContext;
          if (frame != null) _followOpening(frame, 1);
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant _ExerciseBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _followUnit();
    _forget();
    _reconcile();
    _followHold();
  }

  /// Settings switched units: the weights in the fields are the same weights
  /// in the new one. Left as they were, leaving a logged row would save its
  /// old number in the new unit.
  void _followUnit() {
    final unit = weightUnitOf(context);
    final from = _unit;
    _unit = unit;
    if (from == null || from == unit) return;
    for (final row in _rows) {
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
  void _followHold() {
    final hold = widget.hold;
    if (hold == _followedHold) return;
    _followedHold = hold;
    if (hold == null) {
      _holdRow = null;
      return;
    }
    final logged = widget.entry.sets.length;
    var row = _holdRow;
    if (row == null || _rows.indexOf(row) < logged) {
      if (_rows.length <= logged) {
        _extraRows++;
        _rows.add(_newRow());
      }
      row = _rows[logged];
    }
    _holdRow = row;
    _selected = row;
    if (hold.weight != 0 && row.weight.text.isEmpty) {
      row.weight.text = _formatWeightField(hold.weight);
    }
    if (hold.held case final held?) {
      row.reps.text = _formatCount(held.toDouble());
      row.repsError = null;
    }
  }

  @override
  void dispose() {
    _repeat?.cancel();
    if (_typing?.isActive ?? false) _keepTyped();
    _removeOverlay();
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  _Row _newRow() {
    final row = _Row();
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
    final logged = _cubit.state.setsByExercise[_exerciseId]?.length ?? 0;
    _cubit.setTyped(_exerciseId, [
      for (var i = logged; i < _rows.length; i++) ?_typedIn(_rows[i], i),
      for (final typed in _toRestore)
        if (typed.place >= math.max(logged, _rows.length)) typed,
    ]);
  }

  TypedSet? _typedIn(_Row row, int place) {
    final weight = parseDecimal(row.weight.text, allowNegative: true);
    final reps = _parseCount(row.reps.text);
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
  void _restoreTyped() {
    if (_toRestore.isEmpty) return;
    // Once last time's sets have loaded, a row still missing was added by
    // hand.
    if (widget.atGym != null) {
      while (_rows.length <= _toRestore.last.place) {
        _extraRows++;
        _rows.add(_newRow());
      }
    }
    final logged = widget.entry.sets.length;
    _toRestore.removeWhere((typed) {
      if (typed.place >= _rows.length) return false;
      final row = _rows[typed.place];
      if (typed.place < logged || row.hasText) return true;
      if (typed.weight case final weight?) {
        row.weight.text = _formatWeightField(weight);
      }
      if (typed.reps case final reps?) row.reps.text = _formatCount(reps);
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

  void _reconcile() {
    final sets = widget.entry.sets;
    final count = _rowCountFor(sets.length);
    while (_rows.length < count) {
      _rows.add(_newRow());
    }
    while (_rows.length > count) {
      final removed = _rows.removeLast();
      if (identical(removed, _selected)) _selected = null;
      _disposeLater(removed);
    }
    for (var i = 0; i < _rows.length && i < sets.length; i++) {
      final row = _rows[i];
      final set = sets[i];
      final untouched =
          row.lastWeightKg == null ||
          row.lastReps == null ||
          !_sameKg(row.lastWeightKg!, set.weight) ||
          row.lastReps != set.reps;
      if (untouched) {
        row.weight.text = _formatWeightField(set.weight);
        row.reps.text = _formatCount(set.reps);
        row.lastWeightKg = set.weight;
        row.lastReps = set.reps;
      }
    }
    _restoreTyped();
  }

  // Placeholders --------------------------------------------------------

  List<SetGhost> _ghosts(List<ActiveSet> sets) {
    final ghosts = <SetGhost>[];
    final lead = _lead;
    double? previousWeight;
    double? previousReps;
    for (var i = 0; i < _rows.length; i++) {
      if (i < sets.length) {
        ghosts.add(SetGhost.none);
        previousWeight = sets[i].weight;
        previousReps = sets[i].reps;
        continue;
      }
      final row = _rows[i];
      final ghost = widget.prefill
          ? correctedGhost(
              ghostForRow(
                index: i,
                previous: widget.previous,
                planned: _plan,
                lead: lead,
                previousWeight: previousWeight,
                previousReps: previousReps,
              ),
              index: i,
              logged: sets,
              atGym: widget.atGym,
              unit: weightUnitOf(context),
            )
          : SetGhost.none;
      ghosts.add(ghost);
      final typedWeight = parseDecimal(row.weight.text, allowNegative: true);
      previousWeight = typedWeight == null
          ? ghost.weight ?? previousWeight
          : kilogramsFromDisplay(context, typedWeight);
      previousReps = _parseCount(row.reps.text) ?? ghost.reps ?? previousReps;
    }
    return ghosts;
  }

  SetGhost _ghostAt(int index) {
    final ghosts = _ghosts(_liveSets);
    return index >= 0 && index < ghosts.length ? ghosts[index] : SetGhost.none;
  }

  /// A logged set's type; a pending row's toggle, else its planned set's,
  /// else its placeholder's (prefill off: the plan still decides).
  bool _isWarmup(int index, List<ActiveSet> sets, List<SetGhost> ghosts) =>
      index < sets.length
      ? sets[index].isWarmup
      : (_rows[index].warmup ??
            _plannedAt(index)?.isWarmup ??
            ghosts[index].warmup);

  double? _rpeAt(int index, List<ActiveSet> sets) =>
      index < sets.length ? sets[index].rpe : _rows[index].rpe;

  SetNote? _noteAt(int index, List<ActiveSet> sets) =>
      index < sets.length ? sets[index].note : _rows[index].note;

  /// Whether the set at [index] is the workout's latest: right after a set
  /// is when there is something to say about it.
  bool _justLogged(int index, List<ActiveSet> sets) =>
      index < sets.length &&
      context.read<WorkoutCubit>().state.sets.lastOrNull?.order ==
          sets[index].order;

  /// The row holding this workout's PR, or null.
  int? _recordIndex(List<ActiveSet> sets) =>
      widget.best?.recordIn([for (final set in sets) set.toWorkoutSet()]);

  /// What the set at [index] has to beat: the best ever, this workout's
  /// other sets included.
  PersonalBest? _bestFor(int index, List<ActiveSet> sets) {
    final best = widget.best;
    if (best == null) return null;
    final others = [
      for (final (i, set) in sets.indexed)
        if (i != index) set.toWorkoutSet(),
    ];
    final record = best.recordIn(others);
    if (record == null) return best;
    final set = others[record];
    return PersonalBest(best.timed ? set.reps : set.weight, timed: best.timed);
  }

  /// Last time's notes kept for this time, by row. They are read as logged:
  /// a note holds at a gym whose weights do not carry over too.
  List<String?> _lastNotes = const [];

  List<String> _badges(List<ActiveSet> sets, List<SetGhost> ghosts) {
    var working = 0;
    return [
      for (var i = 0; i < _rows.length; i++)
        _isWarmup(i, sets, ghosts) ? 'W' : '${++working}',
    ];
  }

  // Focus and number entry ---------------------------------------------

  ({_Row row, _Kind kind})? get _focused {
    for (final row in _rows) {
      if (row.weightFocus.hasFocus) return (row: row, kind: _Kind.weight);
      if (row.repsFocus.hasFocus) return (row: row, kind: _Kind.reps);
    }
    return null;
  }

  void _onFocusChange() {
    if (!mounted) return;
    for (final row in _rows) {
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
          if (_entryMode.usesKeypad) _pendingReveal = field;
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
    if (_timed) {
      _revealHoldRow();
      return;
    }
    final fieldContext = field.currentContext;
    final box = fieldContext?.findRenderObject();
    if (fieldContext == null || box is! RenderBox || !box.attached) return;
    final scrollable = Scrollable.maybeOf(fieldContext);
    if (scrollable == null) return;
    final media = MediaQuery.of(fieldContext);
    final keypadTop =
        media.size.height -
        NumberKeypad.heightOf(_entryMode) -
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
  Future<void> _revealHoldRow() async {
    await Future<void>.delayed(Motion.of(context, Motion.state));
    if (!mounted) return;
    final frame = _focused?.row.frameKey.currentContext;
    if (frame == null || !frame.mounted) return;
    final box = frame.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final bar = MediaQuery.paddingOf(context).top + _titleBarHeight;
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
    final size = MediaQuery.sizeOf(context);
    if (_focused != null) {
      if (_entryMode.usesKeypad) {
        return size.height -
            NumberKeypad.heightOf(_entryMode) -
            MediaQuery.paddingOf(context).bottom;
      }
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      if (keyboard > 0) return size.height - keyboard - _keyboardBarHeight;
    }
    final dock = _dockKey.currentContext?.findRenderObject();
    if (dock is RenderBox && dock.attached && dock.hasSize) {
      return dock.localToGlobal(Offset.zero).dy;
    }
    return size.height;
  }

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
      }
      _overlay!.markNeedsBuild();
    }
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
    _overlay?.remove();
    _overlay?.dispose();
    _overlay = null;
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final focused = _focused;
    if (focused != null && mounted && !_overlayClosing) {
      _lastPanel = _panel(focused);
    }
    final panel = _lastPanel;
    if (panel == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      // The keyboard bar rides on the phone's keyboard.
      bottom: _entryMode.usesKeypad
          ? 0
          : MediaQuery.viewInsetsOf(overlayContext).bottom,
      child: IgnorePointer(
        ignoring: _overlayClosing,
        child: SlideUpPanel(
          key: _panelKey,
          onDismiss: _entryMode.usesKeypad ? _dismissKeypad : null,
          child: panel,
        ),
      ),
    );
  }

  Widget _panel(({_Row row, _Kind kind}) focused) {
    final sets = _liveSets;
    final index = _rows.indexOf(focused.row);
    final ghosts = _ghosts(sets);
    final badges = _badges(sets, ghosts);
    final logged = index < sets.length;
    // A weight added to a hold is no reason to log it yet.
    final weighing = _timed && !logged && focused.kind == _Kind.weight;
    final logLabel = logged || weighing
        ? 'Done'
        : _logLabel(index, ghosts, badges);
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
    final lastSetAt = context.read<WorkoutCubit>().state.lastSetAt;
    final restClock = lastSetAt == null
        ? null
        : RestTime(since: lastSetAt, rest: widget.rest);
    final restTime = lastSetAt == null
        ? null
        : RestTime(since: lastSetAt, rest: widget.rest, compact: true);
    final isWeight = focused.kind == _Kind.weight;
    if (_entryMode.usesKeypad) {
      final unit = weightUnitOf(context).symbol;
      final who = badges[index] == 'W' ? 'Warm-up' : 'Set ${badges[index]}';
      return NumberKeypad(
        semanticsLabel: isWeight
            ? '$who ${_timed ? 'added weight' : 'weight'}, in $unit'
            : '$who${_timed ? ', time held' : ' reps'}',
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
    final entry = _entryMode;
    if (!entry.usesKeypad) return null;
    final ruler = entry == NumberEntry.keypadRuler;
    final value = _stepBase(field.row, field.kind, ghost);
    void onStep(int steps) => _step(field.row, field.kind, steps);
    final previous = widget.previous?.sets;
    final last = previous == null || index >= previous.length
        ? null
        : previous[index];
    return field.kind == _Kind.weight
        ? KeypadSteps.weight(
            ruler: ruler,
            value: value,
            unit: weightUnitOf(context),
            last: last == null ? null : displayWeightOf(context, last.weight),
            onStep: onStep,
          )
        : _timed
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
          final index = _rows.indexOf(field.row);
          if (index >= 0 && index + 1 < _rows.length) {
            _selected = _rows[index + 1];
            _rows[index + 1].focusOf(_firstField).requestFocus();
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
        if (_timed && field.kind == _Kind.reps) {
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
    if (_rows.indexOf(row) >= _liveSets.length) _selected = row;
    setState(() {});
  }

  // Holding -------------------------------------------------------------

  /// Starts the clock on [row], at the size the last hold was left in.
  void _startHold(_Row row) {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    _unfocus();
    final typed = parseDecimal(row.weight.text, allowNegative: true);
    _holdRow = row;
    _selected = row;
    Haptics.grab();
    context.read<WorkoutCubit>().startHold(
      _exerciseId,
      target: _plannedAt(index)?.minReps,
      weight: typed == null ? 0 : kilogramsFromDisplay(context, typed),
    );
    if (SettingsCubit.maybeOf(context)?.state.holdFullScreen ?? false) {
      _fillScreen(row);
    }
  }

  /// Shows [row]'s hold over the whole screen. The next hold opens at the
  /// size this one is left in.
  void _fillScreen(_Row row) {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    final settings = SettingsCubit.maybeOf(context);
    settings?.setHoldFullScreen(true);
    final sets = _liveSets;
    final badge = _badges(sets, _ghosts(sets))[index];
    showFullScreenHold(
      context,
      title:
          '${widget.entry.exercise.name}, '
          '${badge == 'W' ? 'warm-up' : 'set $badge'}',
      last: _lastValue(index, _Kind.reps),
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

  String _logLabel(int index, List<SetGhost> ghosts, List<String> badges) {
    if (index < 0 || index >= _rows.length) return 'Log set';
    final row = _rows[index];
    final ghost = ghosts[index];
    final weight =
        parseDecimal(row.weight.text, allowNegative: true) ??
        (ghost.weight == null
            ? (_timed ? 0.0 : null)
            : displayWeightOf(context, ghost.weight!));
    final reps = _parseCount(row.reps.text) ?? ghost.reps;
    if (weight == null || reps == null) {
      return badges[index] == 'W' ? 'Log warm-up' : 'Log set ${badges[index]}';
    }
    if (_timed) {
      return weight == 0
          ? 'Log ${formatDuration(reps)}'
          : 'Log ${formatDuration(reps)} with ${formatDecimal(weight)} '
                '${weightUnitOf(context).symbol}';
    }
    return 'Log ${formatDecimal(weight)} ${weightUnitOf(context).symbol} × '
        '${formatDecimal(reps)}';
  }

  Future<void> _logRow(_Row row) async {
    // Logged from the keypad (or the keyboard): it stays up and moves on to
    // the next set's weight, so that set is typed without a tap to bring the
    // keypad back. After the last set it goes down.
    final typing = row.hasFocus;
    await _commitRow(row, explicit: true);
    if (!mounted) return;
    final sets = _liveSets;
    if (_rows.indexOf(row) >= sets.length) return;
    final next = sets.length < _rows.length ? _rows[sets.length] : null;
    if (typing && next != null) {
      _selected = next;
      next.focusOf(_firstField).requestFocus();
      setState(() {});
    } else {
      _unfocus();
    }
  }

  /// The value a set is typed from: its weight, or the time held.
  _Kind get _firstField => _timed ? _Kind.reps : _Kind.weight;

  /// The set at [index] last time, to hold a doubtful value against.
  ConfirmValue? _lastTimeAt(int index) {
    final previous = widget.previous;
    if (previous == null || index >= previous.sets.length) return null;
    final set = previous.sets[index];
    final percent = previous.carryOverPercent;
    return (
      value:
          '${widget.atGym?.converted ?? false ? '≈ ' : ''}'
          '${setLabel(context, set.weight, set.reps, timed: _timed)}',
      label: percent == null ? 'last time' : 'last block, $percent%',
    );
  }

  Future<void> _commitRow(_Row row, {bool explicit = false}) async {
    if (row.busy) return;
    var index = _rows.indexOf(row);
    if (index < 0) return;
    var sets = _liveSets;
    final mapped = index < sets.length ? sets[index] : null;

    if (mapped == null && !explicit) {
      // Only Log logs a set: one left by closing the keypad, or for another
      // row, keeps what was typed and waits. An error Log showed goes once
      // its value is fixed or cleared.
      final seconds = _timed ? parseDuration(row.reps.text) : null;
      final weight = row.weight.text.trim();
      final reps = row.reps.text.trim();
      setState(() {
        if (weight.isEmpty || requiredWeight(weight) == null) {
          row.weightError = null;
        }
        if (reps.isEmpty ||
            (_timed ? requiredDuration(reps) : requiredReps(reps)) == null) {
          row.repsError = null;
        }
        if (seconds != null) row.reps.text = _formatCount(seconds);
      });
      return;
    }

    var weightText = row.weight.text.trim();
    var repsText = row.reps.text.trim();
    if (mapped != null && weightText.isEmpty && repsText.isEmpty) {
      row.weightError = null;
      row.repsError = null;
      _removeLoggedSet(index, sets, mapped);
      return;
    }

    if (mapped == null) {
      // Blanks take the row's placeholder, as the Log button spells out.
      final ghost = _ghostAt(index);
      if (weightText.isEmpty && ghost.weight != null) {
        row.weight.text = _formatWeightField(ghost.weight!);
        weightText = row.weight.text;
      }
      if (repsText.isEmpty && ghost.reps != null) {
        row.reps.text = _formatCount(ghost.reps!);
        repsText = row.reps.text;
      }
    }

    // Values keep the typed digits (never rounded): the input formatter caps
    // both fields at two decimal places, and the parse truncates pasted or
    // hand-set values the same way.
    // A timed set without a weight holds none: 0.
    final weightless = _timed && weightText.isEmpty;
    final weightDisplay = weightless
        ? 0.0
        : parseDecimal(weightText, allowNegative: true);
    final reps = _parseCount(repsText);
    final weightError = weightless ? null : requiredWeight(weightText);
    final repsError = _timed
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

    final warmup = _isWarmup(index, sets, _ghosts(sets));
    row.busy = true;
    // An edit to a logged set is used, not logged again.
    final live = mapped == null;
    final reference = _lastTimeAt(index);
    var asked = _Kind.weight;
    var answer = await confirmWeightEntry(
      context,
      weightDisplay,
      reps: reps,
      reference: reference,
      live: live,
    );
    if (!mounted) return;
    if (answer == EntryAnswer.use && !_timed && mapped?.reps != reps) {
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
    if (answer == EntryAnswer.change && _rows.contains(row)) {
      // Straight back to the number, selected, so typing replaces it.
      _selected = row;
      row.focusOf(asked).requestFocus();
    }
    if (answer != EntryAnswer.use) return;

    // The modal blocks other edits, but the session may still have been
    // ended or restored underneath: re-read the mapping before writing.
    index = _rows.indexOf(row);
    if (index < 0) return;
    final cubit = context.read<WorkoutCubit>();
    sets = _liveSets;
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
        _rows.insert(sets.length, _rows.removeAt(index));
        _movePlanned(index, sets.length);
      }
      final rowsBefore = _rowCountFor(sets.length);
      final isRecord =
          !warmup &&
          (_bestFor(
                sets.length,
                sets,
              )?.isBeatenBy(weight: kilograms, reps: reps) ??
              false);
      cubit.logSet(
        exerciseId: _exerciseId,
        exerciseName: widget.entry.exercise.name,
        weight: kilograms,
        reps: reps,
        type: warmup ? SetType.warmup : SetType.working,
        rpe: row.rpe,
        note: row.note,
      );
      isRecord ? Haptics.record() : Haptics.success();
      // Logging into a row past the base rows keeps the row count.
      if (_rowCountFor(sets.length + 1) > rowsBefore && _extraRows > 0) {
        _extraRows--;
      }
      row.warmup = null;
      row.rpe = null;
      row.note = null;
      if (identical(_selected, row)) _selected = null;
    }
    // Remember the committed values so the next reconcile keeps the typed
    // text (kg is exact; in lb the display rounds to the stored value).
    row.weightError = null;
    row.repsError = null;
    // A time typed as 0:90 reads 1:30 once it is kept.
    if (_timed) row.reps.text = _formatCount(reps);
    row.lastWeightKg = kilograms;
    row.lastReps = reps;
    _keepTyped();
    setState(() {});
    _overlay?.markNeedsBuild();
  }

  /// Rows map to sets by position, so removing a logged set shifts every
  /// later set up one row. Clear the rows from [index] on, so the next
  /// reconcile refills them from the shifted sets instead of leaving the
  /// last one behind as a stale copy of the set it held. Its planned set is
  /// the next one to do.
  void _removeLoggedSet(int index, List<ActiveSet> sets, ActiveSet mapped) {
    for (var j = index; j < sets.length && j < _rows.length; j++) {
      _rows[j].clear();
    }
    context.read<WorkoutCubit>().removeSet(mapped.order);
    _movePlanned(index, sets.length - 1);
    _keepTyped();
    setState(() {});
  }

  // Row actions ---------------------------------------------------------

  void _toggleWarmup(_Row row) {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    final sets = _liveSets;
    final warmup = !_isWarmup(index, sets, _ghosts(sets));
    if (index < sets.length) {
      context.read<WorkoutCubit>().updateSet(
        sets[index].order,
        type: warmup ? SetType.warmup : SetType.working,
      );
    }
    if (_plan.isNotEmpty) {
      // The plan asks for as many working sets as there are working rows.
      _editPlan((sets, _) {
        if (index < sets.length) {
          sets[index] = _plannedSet(sets[index], isWarmup: warmup);
        }
      });
    } else if (index >= sets.length) {
      setState(() => row.warmup = warmup);
      _keepTyped();
    }
  }

  Future<void> _pickEffort(_Row row) async {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    final sets = _liveSets;
    final badge = _badges(sets, _ghosts(sets))[index];
    final choice = await showEffortSheet(
      context,
      title: badge == 'W' ? 'Warm-up effort' : 'Set $badge effort',
      scale: widget.effort,
      rpe: _rpeAt(index, sets),
    );
    if (choice == null || !mounted) return;
    _rate(row, choice.rpe);
  }

  /// Rates [row]'s set ([rpe] null clears it). It may have been
  /// logged since the sheet opened: re-read where the rating goes.
  void _rate(_Row row, double? rpe) {
    final at = _rows.indexOf(row);
    if (at < 0) return;
    final live = _liveSets;
    if (at < live.length) {
      context.read<WorkoutCubit>().setRpe(live[at].order, rpe);
    } else {
      setState(() => row.rpe = rpe);
      _keepTyped();
      _overlay?.markNeedsBuild();
    }
  }

  /// Writes the note of [row]'s set.
  Future<void> _editNote(_Row row) async {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    if (_focused?.row case final typing?) _putKeypadAway(typing);
    final sets = _liveSets;
    final badge = _badges(sets, _ghosts(sets))[index];
    final name = widget.entry.exercise.name;
    final set = index < sets.length ? sets[index] : null;
    final edit = await showSetNoteSheet(
      context,
      title: badge == 'W' ? 'Note for the warm-up' : 'Note for set $badge',
      description: set == null
          ? name
          : '$name, ${setLabel(context, set.weight, set.reps, timed: _timed)}',
      note: _noteAt(index, sets),
      recent: distinctNotes([
        for (final set in context.read<WorkoutCubit>().state.sets.reversed)
          ?set.note?.text,
        ...?RepositoryScope.maybeOf(context)?.sessions.getRecentNotesSync(),
      ]),
    );
    if (edit == null || !mounted) return;
    // It may have been logged or removed since the sheet opened.
    final at = _rows.indexOf(row);
    if (at < 0) return;
    final live = _liveSets;
    if (at < live.length) {
      context.read<WorkoutCubit>().setNote(live[at].order, edit.note);
    } else {
      setState(() => row.note = edit.note);
      _keepTyped();
    }
  }

  void _addRow() {
    if (_plan.isNotEmpty) {
      // One more working set to do, like the last one planned.
      _editPlan((sets, _) {
        final like = sets.lastWhere(
          (set) => !set.isWarmup,
          orElse: () => sets.last,
        );
        // Its instructions were for that one set.
        sets.add(_plannedSet(like, isWarmup: false)..instructions = null);
      });
      return;
    }
    setState(() {
      _extraRows++;
      // Materialize the row now: build() walks _rows, so without this the
      // blank row would only appear on the next cubit emission.
      _rows.add(_newRow());
    });
  }

  bool _canDelete(int index) {
    if (index < widget.entry.sets.length) return true;
    return _rows[index].hasText || _rows.length > 1;
  }

  /// The row's second swipe (or its Delete tap) removes it; the first only
  /// slid it open, so no dialog asks again.
  void _onDeleted(_Row row) {
    final index = _rows.indexOf(row);
    // A stale gesture must not remove a row that can no longer go.
    if (index < 0 || !_canDelete(index)) return;
    final sets = _liveSets;
    if (index < sets.length) {
      _removeLoggedSet(index, sets, sets[index]);
      return;
    }
    if (identical(_holdRow, row)) {
      _holdRow = null;
      context.read<WorkoutCubit>().clearHold();
    }
    if (_rows.length == 1) {
      // An exercise keeps a row: only what was typed goes.
      setState(row.clear);
      _keepTyped();
      return;
    }
    setState(() {
      _rows.removeAt(index);
      if (identical(_selected, row)) _selected = null;
      _disposeLater(row);
      if (index < _baseRows && _baseRows > 1) {
        // The page is rebuilt with a row less.
        _editPlan((sets, last) {
          if (index < sets.length) sets.removeAt(index);
          if (index < last.length) last.removeAt(index);
        });
      } else {
        if (_extraRows > 0) _extraRows--;
        _reconcile();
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
      : _parseCount(row.reps.text) ?? ghost.reps ?? 0;

  /// Moves the [kind] value of [row] by [steps], down when negative.
  void _step(_Row row, _Kind kind, int steps) {
    final index = _rows.indexOf(row);
    if (index < 0) return;
    final current = _stepBase(row, kind, _ghostAt(index));
    final String text;
    if (kind == _Kind.weight) {
      final step = weightUnitOf(context) == WeightUnit.kilograms ? 2.5 : 5.0;
      final next = (current + step * steps).clamp(minimumWeight, maximumWeight);
      text = formatDecimal(next.toDouble());
    } else if (_timed) {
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
    if (_entryMode.usesKeypad && row.focusOf(kind).hasFocus) {
      // The next key typed starts the value over, as after focusing.
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    } else {
      controller.text = text;
    }
    if (_timed && kind == _Kind.reps) row.repsError = null;
    _shareStep();
    setState(() {});
    _overlay?.markNeedsBuild();
    // A logged set saves right away; or once its row is left when a
    // field holds the focus; a pending one waits for Log.
    if (index < _liveSets.length && !row.hasFocus) _commitRow(row);
  }

  /// Passes a stepped value on to what follows it in the rows already
  /// built: the placeholders under it and the open row's comparison.
  void _shareStep() {
    final sets = _liveSets;
    final ghosts = _ghosts(sets);
    final current = _currentIndex(sets);
    for (final (index, row) in _rows.indexed) {
      final ghost = ghosts[index];
      row.weightHint.value = _hint(_Kind.weight, ghost);
      row.repsHint.value = _hint(_Kind.reps, ghost);
      if (index != current) continue;
      final comparison = _comparison(
        index,
        ghost,
        warmup: _isWarmup(index, sets, ghosts),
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

  void _startRepeat(_Row row, _Kind kind, int direction) {
    _repeat?.cancel();
    _repeat = Timer.periodic(
      const Duration(milliseconds: 120),
      (_) => _pressStep(row, kind, direction),
    );
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  void _select(_Row row) {
    if (identical(_selected, row)) return;
    setState(() => _selected = row);
  }

  Future<void> _removeExercise() async {
    final cubit = context.read<WorkoutCubit>();
    final sets = widget.entry.sets;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Remove ${widget.entry.exercise.name}?',
      message: sets.isEmpty
          ? 'This will remove it from this workout.'
          : 'This will delete its ${plural('set', sets.length)} from this '
                'workout.',
      confirmLabel: 'Remove exercise',
      cancelLabel: 'Keep exercise',
      tone: ConfirmTone.destructive,
    );
    if (!confirmed || !mounted) return;
    cubit.removeExercise(_exerciseId);
  }

  // Swapping ------------------------------------------------------------

  /// Until a set is logged the exercise can be swapped for another one.
  bool get _canSwap => widget.entry.listed && widget.entry.sets.isEmpty;

  /// The workout's gym does not have this exercise.
  bool get _missing =>
      widget.atGym?.gym?.unavailableExercises.contains(_exerciseId) ?? false;

  /// Opens the choice of what to do instead.
  void _swap() {
    _unfocus();
    replaceWith<void>(context, ChooseExercisePage(slotId: _exerciseId));
  }

  /// The gym does not have it: remembers that, then goes on to the choice.
  Future<void> _markMissing(int gymId) async {
    await setExerciseAvailable(
      context,
      gymId: gymId,
      exerciseId: _exerciseId,
      available: false,
    );
    if (mounted) _swap();
  }

  /// Back to the exercise the day plans, which the gym then has again.
  Future<void> _putBack(({int id, String name}) planned) async {
    final cubit = context.read<WorkoutCubit>();
    final gym = widget.atGym?.gym;
    if (gym != null && gym.unavailableExercises.contains(planned.id)) {
      await RepositoryScope.maybeOf(context)?.gyms
          .setExerciseAvailable(gym.id, planned.id, available: true);
      if (!mounted) return;
      showFToast(
        context: context,
        title: Text('${planned.name} is back at ${gym.name}'),
        duration: const Duration(seconds: 3),
      );
    }
    final swapped = cubit.swapExercise(
      _exerciseId,
      exerciseId: planned.id,
      name: planned.name,
    );
    if (swapped) widget.onSwapped(planned.id);
  }

  // Build ---------------------------------------------------------------

  int? _currentIndex(List<ActiveSet> sets) {
    // A set being held stays open: its clock is on it.
    final holding = _holding == null ? -1 : _rows.indexOf(_holding!);
    if (holding >= 0) return holding;
    for (var i = 0; i < _rows.length; i++) {
      if (_rows[i].hasFocus) return i;
    }
    final selected = _selected == null ? -1 : _rows.indexOf(_selected!);
    if (selected >= 0) return selected;
    return sets.length < _rows.length ? sets.length : null;
  }

  @override
  Widget build(BuildContext context) {
    if (!TabVisibilityScope.isActiveOf(context) && _focused != null) {
      // Another tab is showing: put the keypad away with the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) => _unfocus());
    }
    final sets = widget.entry.sets;
    final ghosts = _ghosts(sets);
    final badges = _badges(sets, ghosts);
    final current = _currentIndex(sets);
    _lastNotes = notesForRows(
      widget.atGym?.logged?.sets ?? const [],
      rows: _rows.length,
      order: widget.entry.exercise.lastOrder,
    );
    final keypadOpen = _entryMode.usesKeypad && _focused != null;
    final reveal = _pendingReveal;
    if (keypadOpen && reveal != null) {
      _pendingReveal = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealAboveKeypad(reveal),
      );
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottomRoom = keypadOpen
        ? NumberKeypad.heightOf(_entryMode) + 24
        : keyboard > 0
        ? keyboard + 80
        : 96.0;

    // The value fields are Material text fields; the page paints nothing.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              _appBar ??= CustomAppBar(
                context,
                title: widget.entry.exercise.name,
                scrollTitle: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (_canSwap) _swapButton(context),
                    _menu(),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: AnimatedPadding(
                    // The room for the keypad opens at once, so the focused
                    // row can be scrolled above it, and closes as the keypad
                    // slides away, so rows scrolled to the end settle down
                    // instead of jumping.
                    duration:
                        keypadOpen ||
                            keyboard > 0 ||
                            MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : Motion.keypadOut,
                    curve: Motion.leave,
                    padding: EdgeInsets.only(bottom: bottomRoom),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _head ??= Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _position(context),
                            ..._swapNotice(context),
                            ..._atGym(context),
                            ..._carryOverNote(context),
                            if (!_timed) _columnHeader(context),
                          ],
                        ),
                        for (var i = 0; i < _rows.length; i++)
                          KeyedSubtree(
                            // Keyed by the row itself: a commit can move its
                            // row up to the slot the new set lands in, and the
                            // fields (focus included) must move along with it.
                            key: ObjectKey(_rows[i]),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: _rowFrame(
                                context,
                                i,
                                sets: sets,
                                ghosts: ghosts,
                                badges: badges,
                                isCurrent: i == current,
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: FButton(
                              variant: .ghost,
                              mainAxisSize: .min,
                              onPress: _addRow,
                              prefix: const Icon(FLucideIcons.plus),
                              child: const Text('Add set'),
                            ),
                          ),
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
              child: _dock(context, sets, ghosts, badges, current),
            ),
          ),
        ],
      ),
    );
  }

  /// Swaps the exercise. Where the workout's gym is known, a small menu
  /// first asks why: it is taken, or this gym does not have it.
  Widget _swapButton(BuildContext context) {
    final gym = widget.atGym?.gym;
    final open = widget.entry.exercise.pattern != null;
    final once = open ? 'Choose another exercise' : 'Swap for this workout';
    if (gym == null || _missing) {
      return AppIconButton(icon: swapIcon, tooltip: once, onPress: _swap);
    }
    return AppMenu(
      icon: swapIcon,
      tooltip: 'Swap exercise',
      actions: [
        MenuAction(icon: swapIcon, label: once, onPress: _swap),
        MenuAction(
          icon: missingIcon,
          label: 'Not at ${gym.name}',
          onPress: () => _markMissing(gym.id),
        ),
      ],
    );
  }

  Widget _menu() => AppMenu(
    tooltip: 'Exercise options',
    actions: [
      MenuAction.destructive(
        label: 'Remove from workout',
        onPress: _removeExercise,
      ),
    ],
  );

  /// The exercise planned here that this one replaces, or that the gym does
  /// not have this one.
  List<Widget> _swapNotice(BuildContext context) {
    final planned = widget.entry.exercise.swappedFrom;
    final gym = widget.atGym?.gym;
    final Widget notice;
    if (_missing && _canSwap && gym != null) {
      notice = SwapNotice(
        icon: missingIcon,
        text: 'Not at ${gym.name}',
        action: 'Replace',
        onPress: _swap,
      );
    } else if (planned != null) {
      notice = SwapNotice(
        icon: swapIcon,
        text: 'Instead of ${planned.name}',
        action: 'Put back',
        onPress: _canSwap ? () => _putBack(planned) : null,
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

  /// What this gym changes: last time's weights converted from another
  /// gym's machine and how the machine is set up here.
  List<Widget> _atGym(BuildContext context) {
    final atGym = widget.atGym;
    final gym = atGym?.gym;
    if (atGym == null || gym == null || !atGym.isMachine) return const [];
    final conversion = atGym.conversion;
    final logged = atGym.logged;
    final top = logged?.topSet;
    final name = widget.entry.exercise.name;
    return <Widget>[
      if (conversion != null &&
          conversion.isKnown &&
          logged != null &&
          top != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: GymConversionCard(
            exerciseId: _exerciseId,
            exerciseName: name,
            top: top,
            date: logged.date,
            conversion: conversion,
            homeName: atGym.home?.name,
            carryOverPercent: logged.carryOverPercent,
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: MachineSetupLine(
          gymId: gym.id,
          gymName: gym.name,
          exerciseId: _exerciseId,
          exerciseName: name,
          note: atGym.setupNote,
        ),
      ),
    ];
  }

  /// Names a carried-over placeholder where the small last-time values sit
  /// under the numbers: they are a previous block's sets scaled, not a date
  /// to point at. A converted machine's card already says it.
  List<Widget> _carryOverNote(BuildContext context) {
    final label = carryOverLabel(widget.previous);
    if (label == null || widget.atGym?.conversion != null) return const [];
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
                      '${widget.title}, exercise ${widget.index + 1} of '
                      '${entries.length}',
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
                    style: theme.typography.body.xs.copyWith(
                      color: accents.live,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              PlanBar(segments: planSegments(entries, current: widget.index)),
            ],
          ),
        ),
      ),
    );
  }

  /// Last session's value for the row at [index], small under the number:
  /// null when there is none, or when [ghost] already shows it as the
  /// placeholder.
  String? _lastValue(int index, _Kind kind, {SetGhost? ghost}) {
    final sets = widget.previous?.sets;
    if (sets == null || index >= sets.length) return null;
    final set = sets[index];
    // A timed set held without weight has none to recall.
    if (kind == _Kind.weight && _timed && set.weight == 0) return null;
    final value = kind == _Kind.weight
        ? formatDecimal(displayWeightOf(context, set.weight))
        : formatSetCount(set.reps, timed: _timed);
    if (ghost != null) {
      final shown = kind == _Kind.weight
          ? (ghost.weight == null
                ? null
                : formatDecimal(displayWeightOf(context, ghost.weight!)))
          : (ghost.reps == null
                ? null
                : formatSetCount(ghost.reps!, timed: _timed));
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

  Widget _rowFrame(
    BuildContext context,
    int index, {
    required List<ActiveSet> sets,
    required List<SetGhost> ghosts,
    required List<String> badges,
    required bool isCurrent,
  }) {
    final row = _rows[index];
    final colors = context.theme.colors;
    final warmup = _isWarmup(index, sets, ghosts);
    final ghost = ghosts[index];
    final comparison = isCurrent && !_timed
        ? _comparison(index, ghost, warmup: warmup)
        : null;
    final record =
        row.weightError == null &&
        row.repsError == null &&
        _recordIndex(sets) == index;
    final weightHint = _hint(_Kind.weight, ghost);
    final repsHint = _hint(_Kind.reps, ghost);
    // A row only builds again once something it shows changes. Its fields
    // show their own text, and [_shareStep] keeps the rest up to date while
    // the value is stepped.
    final look = (
      (index, isCurrent, index < sets.length, badges[index], warmup),
      _rpeAt(index, sets),
      (_noteAt(index, sets), _justLogged(index, sets), _lastNotes[index]),
      (comparison != null, record, widget.best),
      (
        _lastValue(index, _Kind.weight, ghost: ghost),
        _lastValue(index, _Kind.reps, ghost: ghost),
      ),
      (row.weightError, row.repsError),
      (row.weightFocus.hasFocus, row.repsFocus.hasFocus),
      (_canDelete(index), _plannedAt(index)?.instructions),
      !_timed
          ? null
          : (
              identical(row, _holdRow) ? widget.hold : null,
              row.weight.text,
              row.reps.text,
              ghost.weight,
              ghost.reps,
            ),
    );
    final built = row.built;
    if (built != null &&
        built.$1 == look &&
        row.weightHint.value == weightHint &&
        row.repsHint.value == repsHint &&
        (comparison == null || row.comparison.value == comparison)) {
      return built.$2;
    }
    row.weightHint = ValueNotifier(weightHint);
    row.repsHint = ValueNotifier(repsHint);
    if (comparison != null) row.comparison = ValueNotifier(comparison);
    final frame = Focus(
      // A logged set saves its edits when focus leaves the row's fields (a
      // pending one only keeps what was typed); the wrapper must not capture focus or join traversal.
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) _commitRow(row);
      },
      child: SwipeToDelete(
        canDelete: _canDelete(index),
        onDelete: () => _onDeleted(row),
        // The page color under the row's own rounded tint: the delete
        // background never shows at rest, the corners stay round.
        surface: colors.background,
        // The gap to the next row folds away with a deleted row.
        padding: const EdgeInsets.only(bottom: 6),
        // Switching the set being done folds one row and opens the other in
        // one motion: the frame, the numbers and the labels each move from
        // one look to the other. The fields keep their keys, so they never
        // jump or lose their focus.
        child: _RowMotion(
          open: isCurrent,
          logged: index < sets.length,
          comparing: comparison != null,
          record: record,
          best: widget.best,
          onOpening: _followOpening,
          builder: (context, motion) => _setRow(
            context,
            index,
            sets: sets,
            ghosts: ghosts,
            badges: badges,
            open: isCurrent,
            motion: motion,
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
  Widget _setRow(
    BuildContext context,
    int index, {
    required List<ActiveSet> sets,
    required List<SetGhost> ghosts,
    required List<String> badges,
    required bool open,
    required _RowMotionValues motion,
  }) {
    final row = _rows[index];
    final logged = index < sets.length;
    final accents = TrackerAccents.of(context);
    final theme = context.theme;
    final colors = theme.colors;
    final ghost = ghosts[index];
    final badge = badges[index];
    final warmup = _isWarmup(index, sets, ghosts);
    final rpe = _rpeAt(index, sets);
    final note = _noteAt(index, sets);
    final who = warmup ? 'warm-up' : 'set $badge';
    final t = motion.open;
    // The open row's own parts are there while it is open or on its way.
    final shown = open || t > 0;
    final compare = motion.compare;
    final planned = _plannedAt(index);
    final instructions = planned?.instructions ?? '';

    Widget cell(_Kind kind) => _withError(
      context,
      _valueCell(
        context,
        index,
        kind,
        ghost: ghost,
        logged: logged,
        open: open,
        t: t,
        motion: motion,
      ),
      kind == _Kind.weight ? row.weightError : row.repsError,
    );

    final line = _timed
        ? null
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _fold(
                1 - t,
                AlignmentDirectional.centerEnd,
                _leaving(
                  open,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _badge(
                        context,
                        row,
                        badge,
                        warmup,
                        lit: motion.litAt(0.06),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              Expanded(child: cell(_Kind.weight)),
              _times(
                context,
                height: _lerp(40, 52, t),
                lit: motion.litAt(0.41),
              ),
              Expanded(child: cell(_Kind.reps)),
              _fold(
                1 - t,
                AlignmentDirectional.centerStart,
                _leaving(
                  open,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                        // The tick grows in as the set is logged.
                        child: logged
                            ? Opacity(
                                opacity: motion.logged,
                                child: Transform.scale(
                                  scale: 0.6 + 0.4 * motion.logged,
                                  child: _loggedMark(
                                    context,
                                    badge,
                                    lit: motion.litAt(0.9),
                                  ),
                                ),
                              )
                            : instructions.isEmpty
                            ? null
                            : _instructionsMark(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );

    // A set reads its state from its row: a waiting one is outlined in grey,
    // the one being done in blue (the open row), a logged one filled in.
    final hasError = row.weightError != null || row.repsError != null;
    final rest = hasError ? colors.error : colors.border;
    final foldedBorder = rest.withValues(alpha: rest.a * (1 - motion.logged));
    final tint = Color.lerp(
      colors.background,
      accents.liveSoft,
      motion.logged,
    )!;
    final fill = Color.lerp(tint, accents.live, 1 - t)!;
    final filled = motion.record;
    final frame = Container(
      key: row.frameKey,
      constraints: const BoxConstraints(minHeight: 54),
      // The outline starts below the labels' midline, and ends above the
      // comparison's.
      margin: EdgeInsets.only(top: 8 * t, bottom: 8 * t * compare),
      padding: EdgeInsets.fromLTRB(
        8,
        _lerp(7, 16, t),
        8,
        _lerp(7, 8 + 4 * compare, t),
      ),
      decoration: BoxDecoration(
        color: tint,
        // A PR fills its row from the start, as the plan bar fills.
        gradient: filled == 0
            ? null
            : LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [fill, fill, tint, tint],
                stops: [0, filled, filled, 1],
              ),
        borderRadius: BorderRadius.circular(_lerp(12, 14, t)),
        border: Border.all(
          color: Color.lerp(foldedBorder, accents.live, t)!,
          width: _lerp(1, 2, t),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (shown)
            _opening(
              t,
              gone: !open,
              // A hold running takes the row for its clock.
              AnimatedReveal(
                child: instructions.isEmpty || identical(row, _holding)
                    ? null
                    : _instructions(context, instructions),
              ),
            ),
          if (line == null)
            _holdSet(
              context,
              index,
              ghost: ghost,
              badge: badge,
              warmup: warmup,
              logged: logged,
              rpe: rpe,
              open: open,
              motion: motion,
              hasInstructions: instructions.isNotEmpty,
            )
          else ...[
            line,
            if (shown)
              _opening(
                t,
                gone: !open,
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _effortStrip(context, row, rpe: rpe, badge: badge),
                ),
              ),
          ],
          // The note is under the rating while open, under the numbers when
          // folded, where the set just logged offers to add one.
          if (shown)
            _opening(
              t,
              gone: !open,
              AnimatedReveal(
                child: identical(row, _holding)
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (_lastNotes[index] case final last?)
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
          if (t < 1)
            _opening(
              1 - t,
              gone: open,
              AnimatedReveal(
                child: note == null && !_justLogged(index, sets)
                    ? null
                    : SetNoteLine(
                        note: note,
                        who: who,
                        onTap: () => _editNote(row),
                        accent: accents.live,
                        ink: motion.record == 0
                            ? null
                            : Color.lerp(
                                note == null ? accents.live : colors.foreground,
                                accents.liveForeground,
                                motion.litAt(0.24),
                              ),
                        padding: const EdgeInsets.fromLTRB(36, 5, 6, 7),
                      ),
              ),
            ),
        ],
      ),
    );

    final target = planned == null ? null : SetTarget.fromPlanned(planned);
    final aim = logged
        ? 'Logged'
        : target != null
        ? 'Aim for ${_timed ? target.timeLabel : '${target.label} ${target.unit}'}'
        : null;
    final label = theme.typography.body.xs.copyWith(
      fontWeight: FontWeight.w700,
      color: accents.live,
    );
    // The labels ride on the outline as it moves, and rise the last 4px
    // into place as they fade in.
    final rise = 4 * (1 - motion.labels);
    final top = 8 * t - 8 + rise;
    Widget legend(Widget child, {double opacity = 1}) => Opacity(
      opacity: motion.labels * opacity,
      child: _legend(context, child),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // A folded row is a target as a whole: a tap anywhere makes it the set
      // being done. The badge, the rating and the fields keep their own taps.
      onTap: open ? null : () => _onRowTap(row),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          frame,
          if (shown)
            Positioned(
              top: top,
              left: 12,
              child: _leaving(
                !open,
                Semantics(
                  button: true,
                  label: warmup
                      ? 'Warm-up set, tap for a working set'
                      : 'Set $badge, tap for a warm-up',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleWarmup(row),
                    child: legend(
                      Text(warmup ? 'Warm-up' : 'Set $badge', style: label),
                    ),
                  ),
                ),
              ),
            ),
          if (shown && aim != null)
            Positioned(
              top: top,
              right: 12,
              child: _leaving(
                !open,
                legend(
                  Text(
                    aim,
                    maxLines: 1,
                    style: theme.typography.body.xs.copyWith(
                      color: colors.mutedForeground,
                    ),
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
          if (shown && (motion.comparing || compare > 0))
            Positioned(
              left: 12,
              right: 12,
              bottom: 8 * t * compare - 8 - rise,
              child: _leaving(
                !open,
                Center(
                  child: IntrinsicWidth(
                    child: legend(
                      opacity: compare,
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
        ],
      ),
    );
  }

  /// A tap on a folded row makes it the set being done. While a field is
  /// typed in, the keypad (or keyboard) stays up and moves on to the row's
  /// weight; the row left keeps what was typed.
  void _onRowTap(_Row row) {
    if (_holding != null) return;
    if (_focused != null) {
      _selected = row;
      row.focusOf(_firstField).requestFocus();
      return;
    }
    _select(row);
  }

  /// [field] with its error right under it, in its own column.
  Widget _withError(BuildContext context, Widget field, String? error) {
    if (error == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        field,
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: context.theme.typography.body.xs3.copyWith(
              color: context.theme.colors.error,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  static const _effortWidth = 38.0;

  String _effortSemantics(String badge, double? rpe) {
    final who = badge == 'W' ? 'Warm-up' : 'Set $badge';
    final scale = widget.effort;
    return rpe == null
        ? '$who ${scale.label}, not rated'
        : '$who ${effortLabel(scale, rpe)}';
  }

  /// The set's rating in its own column: a tap opens the picker.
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
      label: _effortSemantics(badge, rpe),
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
    int index, {
    required SetGhost ghost,
    required String badge,
    required bool warmup,
    required bool logged,
    required double? rpe,
    required bool open,
    required _RowMotionValues motion,
    required bool hasInstructions,
  }) {
    final row = _rows[index];
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    final hold = identical(row, _holdRow) ? widget.hold : null;
    final holding = hold?.isRunning ?? false;
    final t = motion.open;
    final lit = motion.litAt(0.26);
    final best = widget.best;
    final shown = open || t > 0;
    final hasTime = logged || row.reps.text.isNotEmpty;
    final last = _lastValue(index, _Kind.reps);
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
      index,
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
                                child: Opacity(
                                  opacity: motion.logged,
                                  child: Transform.scale(
                                    scale: 0.6 + 0.4 * motion.logged,
                                    child: _loggedMark(
                                      context,
                                      badge,
                                      lit: motion.litAt(0.9),
                                    ),
                                  ),
                                ),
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
    int index,
    SetGhost ghost, {
    required bool warmup,
    required bool hasTime,
    required String? last,
    required TextStyle style,
  }) {
    final row = _rows[index];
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
    final comparison = _comparison(index, ghost, warmup: warmup);
    if (comparison == null) {
      return line(
        last == null || _isLastWarmup(index) != warmup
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

  bool _isLastWarmup(int index) {
    final sets = widget.previous?.sets;
    return sets != null && index < sets.length && sets[index].isWarmup;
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
    who: badge == 'W' ? 'warm-up' : 'set $badge',
    onRate: (rpe) => _rate(row, rpe),
    onMore: () => _pickEffort(row),
  );

  /// A label sitting on the open row's outline.
  /// How the open row at [index] compares with the same set last time, from
  /// what is typed or prefilled, or with the best ever once it is more than
  /// that. Null when there is no such set, when it was
  /// of the other kind (warm-up against working), or nothing differs.
  SetComparison? _comparison(
    int index,
    SetGhost ghost, {
    required bool warmup,
  }) {
    final row = _rows[index];
    final weight =
        parseDecimal(row.weight.text, allowNegative: true) ??
        (ghost.weight == null
            ? (_timed ? 0.0 : null)
            : displayWeightOf(context, ghost.weight!));
    final reps = _parseCount(row.reps.text) ?? ghost.reps;
    if (weight == null || reps == null) return null;
    if (!warmup) {
      final best = _bestFor(index, _liveSets);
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
    final sets = widget.previous?.sets;
    if (sets == null || index >= sets.length) return null;
    final last = sets[index];
    if (last.isWarmup != warmup) return null;
    return compareWithLast(
      timed: _timed,
      weight: weight,
      reps: reps,
      lastWeight: displayWeightOf(context, last.weight),
      lastReps: last.reps,
      unit: weightUnitOf(context).symbol,
      carryOverPercent: widget.previous?.carryOverPercent,
    );
  }

  Widget _legend(BuildContext context, Widget child) => Container(
    height: 16,
    color: context.theme.colors.background,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    child: child,
  );

  /// [color] on a row filled in for a PR, [lit] of the way.
  Color _onFill(BuildContext context, Color color, double lit) =>
      Color.lerp(color, TrackerAccents.of(context).liveForeground, lit)!;

  Widget _times(BuildContext context, {double height = 40, double lit = 0}) =>
      SizedBox(
        width: 18,
        height: height,
        child: Center(
          child: Text(
            '×',
            textAlign: TextAlign.center,
            style: context.theme.typography.body.xs.copyWith(
              color: _onFill(
                context,
                context.theme.colors.mutedForeground,
                lit,
              ),
            ),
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

  /// The [kind] value of the row at [index], [t] of the way from its folded
  /// look (the number alone, last time's under a waiting one when the
  /// placeholder is not it already) to its open one (outlined and bigger, last time's value
  /// or the unit under it, and with the phone keyboard, steppers on either
  /// side). It is one field throughout, so the number moves into place
  /// instead of being swapped, and keeps its focus.
  Widget _valueCell(
    BuildContext context,
    int index,
    _Kind kind, {
    required SetGhost ghost,
    required bool logged,
    required bool open,
    required double t,
    required _RowMotionValues motion,
  }) {
    final row = _rows[index];
    final theme = context.theme;
    final colors = theme.colors;
    final record = motion.record;
    final lit = motion.litAt(kind == _Kind.weight ? 0.26 : 0.56);
    // With the steppers in the keypad the box is the number alone, outlined
    // while the keypad types into it.
    final bare = _entryMode.usesKeypad;
    final error = kind == _Kind.weight ? row.weightError : row.repsError;
    final outline = error != null
        ? colors.error
        : bare && row.focusOf(kind).hasFocus
        ? TrackerAccents.of(context).live
        : colors.border;

    final style = _lastStyle(context);
    Text line(String text) =>
        Text(text, textAlign: TextAlign.center, maxLines: 1, style: style);
    // A logged set is done with last time's values, and a waiting row's
    // placeholder usually shows them already.
    final folded = logged ? null : _lastValue(index, kind, ghost: ghost);
    final last = _lastValue(index, kind);
    final opened = last == null
        ? (kind == _Kind.weight ? weightUnitOf(context).symbol : 'reps')
        : 'last $last';
    final best = widget.best;
    final Widget caption;
    if (kind == _Kind.weight && best != null && record > 0) {
      // A PR names the weight it beat, where last time's stood.
      caption = ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: math.max(record, t),
          child: Stack(
            alignment: Alignment.topCenter,
            children: <Widget>[
              Opacity(
                opacity: lit,
                child: Text(
                  'was ${personalBestLabel(context, best, symbol: false)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: style.copyWith(
                    color: TrackerAccents.of(context).liveForeground,
                  ),
                ),
              ),
              if (t > 0) Opacity(opacity: t, child: line(opened)),
            ],
          ),
        ),
      );
    } else if (folded == null) {
      // Nothing under the folded number: the line's room opens with the row.
      caption = t == 0
          ? const SizedBox.shrink()
          : ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: t,
                child: Opacity(opacity: t, child: line(opened)),
              ),
            );
    } else if (t == 0) {
      caption = line(folded);
    } else if (t == 1) {
      caption = line(opened);
    } else {
      caption = Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[
          Opacity(opacity: 1 - t, child: line(folded)),
          Opacity(opacity: t, child: line(opened)),
        ],
      );
    }

    final small = theme.typography.body.sm.fontSize ?? 14;
    final steppers = !bare && (open || t > 0);
    Widget stepper(int direction) => _fold(
      t,
      // Each one comes out from behind the number.
      direction < 0
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      _leaving(!open, _stepButton(context, row, kind, direction)),
    );
    final group = Container(
      constraints: const BoxConstraints(minHeight: 40),
      alignment: Alignment.center,
      padding: EdgeInsets.all(3 * t),
      decoration: BoxDecoration(
        color: colors.background.withValues(alpha: colors.background.a * t),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: outline.withValues(alpha: outline.a * t)),
      ),
      child: Row(
        children: <Widget>[
          if (steppers) stepper(-1),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  // Its own line height folded, 32 open.
                  height: t == 0 ? null : _lerp(small * 1.15, 32, t),
                  child: _valueField(context, row, kind, t: t, lit: lit),
                ),
                caption,
              ],
            ),
          ),
          if (steppers) stepper(1),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: open && bare ? () => row.focusOf(kind).requestFocus() : null,
      child: group,
    );
  }

  Widget _stepButton(
    BuildContext context,
    _Row row,
    _Kind kind,
    int direction,
  ) {
    final theme = context.theme;
    final what = kind == _Kind.weight ? 'weight' : 'reps';
    return Semantics(
      button: true,
      label: direction > 0 ? 'Increase $what' : 'Decrease $what',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pressStep(row, kind, direction),
        onLongPressStart: (_) => _startRepeat(row, kind, direction),
        onLongPressEnd: (_) => _stopRepeat(),
        onLongPressCancel: _stopRepeat,
        child: Container(
          width: 34,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colors.muted,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            direction > 0 ? FLucideIcons.plus : FLucideIcons.minus,
            size: 18,
            color: theme.colors.foreground,
          ),
        ),
      ),
    );
  }

  /// What an empty [kind] field shows: its placeholder, else what goes there.
  String _hint(_Kind kind, SetGhost ghost) => kind == _Kind.weight
      ? (ghost.weight == null || (_timed && ghost.weight == 0)
            ? weightUnitOf(context).symbol
            : formatDecimal(displayWeightOf(context, ghost.weight!)))
      : (ghost.reps == null
            ? (_timed ? formatDuration(0) : 'Reps')
            : _formatCount(ghost.reps!));

  Widget _valueField(
    BuildContext context,
    _Row row,
    _Kind kind, {
    required double t,
    required double lit,
  }) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final isWeight = kind == _Kind.weight;
    final controller = row.controllerOf(kind);
    // [t] of the way from the folded row's number to the open row's.
    final textStyle =
        TextStyle.lerp(
          theme.typography.body.sm,
          theme.typography.body.xl.copyWith(fontSize: 22),
          t,
        )!.copyWith(
          fontWeight: FontWeight.lerp(FontWeight.w600, FontWeight.w700, t),
          height: 1.15,
          color: _onFill(context, theme.colors.foreground, lit),
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    // On the Material style the field puts its own text on.
    final hintStyle = Theme.of(context).textTheme.bodyLarge!
        .merge(textStyle)
        .copyWith(color: theme.colors.mutedForeground);

    final keypad = _entryMode.usesKeypad;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return TextField(
      key: isWeight ? row.weightKey : row.repsKey,
      controller: controller,
      focusNode: row.focusOf(kind),
      keyboardType: keypad
          ? TextInputType.none
          : TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [DecimalInputFormatter(allowNegative: isWeight)],
      textAlign: TextAlign.center,
      textAlignVertical: TextAlignVertical.center,
      style: textStyle,
      cursorColor: accents.live,
      showCursor: true,
      // The rows sit inside the swipe-to-delete wrapper: no selection
      // handles, so a horizontal swipe never drags a selection instead.
      enableInteractiveSelection: false,
      textInputAction: isWeight ? TextInputAction.next : TextInputAction.done,
      onSubmitted: (_) => isWeight
          ? row.repsFocus.requestFocus()
          : FocusScope.of(context).unfocus(),
      onChanged: (_) {
        setState(() {});
        _overlay?.markNeedsBuild();
      },
      scrollPadding: EdgeInsets.only(
        bottom: keypad
            ? NumberKeypad.heightOf(_entryMode) + 40
            : keyboard + 120,
      ),
      decoration: InputDecoration.collapsed(
        hintText: null,
        hint: ValueListenableBuilder(
          valueListenable: row.hintOf(kind),
          builder: (context, hint, _) =>
              Text(hint, textAlign: TextAlign.center, style: hintStyle),
        ),
      ),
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
      label: warmup
          ? 'Warm-up set, tap for a working set'
          : 'Set $label, tap for a warm-up',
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

  /// A logged set's tick, or PR. Only the dock logs, so a stray tap on a
  /// waiting row never saves it.
  Widget _loggedMark(
    BuildContext context,
    String label, {
    required double lit,
  }) {
    final best = widget.best;
    final logged = label == 'W' ? 'Warm-up logged' : 'Set $label logged';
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
  Widget _holdDock(
    BuildContext context,
    _Row row,
    int index,
    List<SetGhost> ghosts,
    List<String> badges,
  ) {
    final hold = identical(row, _holdRow) ? widget.hold : null;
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
              label: _logLabel(index, ghosts, badges),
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

  Widget _dock(
    BuildContext context,
    List<ActiveSet> sets,
    List<SetGhost> ghosts,
    List<String> badges,
    int? current,
  ) {
    final lastSetAt = widget.lastSetAt;
    final Widget button;
    if (_timed && current != null && current >= sets.length) {
      return _holdDock(context, _rows[current], current, ghosts, badges);
    }
    if (current != null && current >= sets.length) {
      final rating = _rows[current].rpe;
      button = AccentButton(
        large: true,
        // The rest clock takes its share of the row: the label keeps the
        // room.
        prefix: lastSetAt == null ? FLucideIcons.check : null,
        label: _logLabel(current, ghosts, badges),
        // A new set crossfades the label; typing updates it in place.
        labelKey: ('log', _rows[current]),
        // The rating rides along on the side: weight and reps lead.
        trailing: rating == null ? null : effortLabel(widget.effort, rating),
        onPress: () => _logRow(_rows[current]),
      );
    } else if (current != null) {
      button = AccentButton(
        large: true,
        label: 'Done',
        labelKey: ('done', _rows[current]),
        onPress: _unfocus,
      );
    } else if (widget.next case final next?) {
      button = AccentButton(
        large: true,
        label: 'Next: ${next.exercise.name}',
        labelKey: ('next', next.exercise.exerciseId),
        suffix: FLucideIcons.chevronRight,
        onPress: () => replaceWith<void>(
          context,
          workoutRowPage(next.exercise.exerciseId),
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
            if (id == widget.entry.exercise.exerciseId) return;
            replaceWith<void>(context, workoutRowPage(id));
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
    return WorkoutDock(
      leading: lastSetAt == null
          ? null
          : RestTime(since: lastSetAt, rest: widget.rest),
      child: button,
    );
  }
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

/// Where a set row's motion stands (see [_RowMotion]).
class _RowMotionValues {
  const _RowMotionValues({
    required this.open,
    required this.labels,
    required this.logged,
    required this.compare,
    required this.comparing,
    required this.record,
  });

  /// 0 folded, 1 open: the frame, the numbers and the room the row takes.
  final double open;

  /// How far the labels on the open row's outline have faded in.
  final double labels;

  /// 0 waiting, 1 logged: the tint and the tick.
  final double logged;

  /// How much of the comparison under the outline is there.
  final double compare;

  /// Whether the row has a comparison now, rather than one on its way out.
  final bool comparing;

  /// 0 a set like any other, 1 the workout's PR: how far the row is filled.
  final double record;

  /// How far what stands at [x], from 0 to 1 across the row, is drawn for the
  /// fill: it turns as the fill's edge passes it. An open PR row is not
  /// filled: it opens as any other.
  double litAt(double x) =>
      ((record - x) / 0.08 + 0.5).clamp(0.0, 1.0) * (1 - open);
}

/// Moves a set row between its looks over 220 ms. Folding mirrors opening
/// (the same curve, backwards), so when the set being done switches, what
/// one row gives up the other takes at every frame and the rows below stay
/// put. The open row's labels go in the first 30 % of its folding and come
/// in over the last 60 % of its opening, so it reads as one set closing,
/// then the next opening. Logging tints the row and grows its tick in over
/// 220 ms. A PR then fills its row; when a heavier set takes it over, one
/// row drains as the other fills. With reduced motion every change is
/// immediate.
class _RowMotion extends StatefulWidget {
  const _RowMotion({
    required this.open,
    required this.logged,
    required this.comparing,
    required this.record,
    required this.best,
    required this.builder,
    this.onOpening,
  });

  final bool open;
  final bool logged;
  final bool comparing;

  /// The set is the workout's PR, over [best].
  final bool record;
  final PersonalBest? best;
  final Widget Function(BuildContext context, _RowMotionValues motion) builder;

  /// Called each frame the row opens, with the row's context and the share
  /// of what was left of the way that frame covered: 1 once it is open, on
  /// the frame after, against the final layout.
  final void Function(BuildContext context, double share)? onOpening;

  @override
  State<_RowMotion> createState() => _RowMotionState();
}

class _RowMotionState extends State<_RowMotion> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.open ? 1 : 0,
  );
  // Each runs backwards on the way back: easing in, backwards, eases out,
  // and easeInCubic is easeOutCubic flipped, so a folding row loses height
  // exactly as fast as an opening one gains it.
  late final CurvedAnimation _openness = CurvedAnimation(
    parent: _open,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final CurvedAnimation _labels = CurvedAnimation(
    parent: _open,
    curve: const Interval(0.4, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.7, 1),
  );
  late final AnimationController _logged = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.logged ? 1 : 0,
  );
  late final CurvedAnimation _loggedness = CurvedAnimation(
    parent: _logged,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final AnimationController _compare = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.comparing ? 1 : 0,
  );
  late final CurvedAnimation _compared = CurvedAnimation(
    parent: _compare,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final AnimationController _record = AnimationController(
    vsync: this,
    duration: Motion.record,
    value: widget.record ? 1 : 0,
  );
  late final CurvedAnimation _filled = CurvedAnimation(
    parent: _record,
    curve: const Interval(0.3, 1, curve: Motion.enter),
    reverseCurve: const Interval(0.3, 1, curve: Motion.exit),
  );
  late final Listenable _all = Listenable.merge([
    _open,
    _logged,
    _compare,
    _record,
  ]);

  /// How open the row was on the last frame [_RowMotion.onOpening] saw.
  double _followed = 0;

  @override
  void initState() {
    super.initState();
    _open
      ..addListener(_onOpenFrame)
      ..addStatusListener(_onOpenStatus);
  }

  void _onOpenFrame() {
    if (_open.status != AnimationStatus.forward) return;
    final now = _openness.value;
    final left = 1 - _followed;
    if (left > 0) {
      widget.onOpening?.call(
        context,
        ((now - _followed) / left).clamp(0.0, 1.0),
      );
    }
    _followed = now;
  }

  void _onOpenStatus(AnimationStatus status) {
    if (status == AnimationStatus.forward) {
      _followed = _openness.value;
    } else if (status == AnimationStatus.completed &&
        widget.onOpening != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) widget.onOpening?.call(context, 1);
      });
    }
  }

  @override
  void didUpdateWidget(_RowMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final instant = Motion.reduced(context);
    if (widget.open != oldWidget.open) _drive(_open, widget.open, instant);
    if (widget.logged != oldWidget.logged) {
      _drive(_logged, widget.logged, instant);
    }
    if (widget.comparing != oldWidget.comparing) {
      _drive(_compare, widget.comparing, instant);
    }
    if (widget.record != oldWidget.record) {
      // The best to beat was only just read, or changed: nothing was lifted
      // now, so there is nothing to watch.
      final read = widget.best != oldWidget.best;
      _drive(_record, widget.record, instant || read);
    }
  }

  void _drive(AnimationController controller, bool on, bool instant) {
    if (instant) {
      controller.value = on ? 1 : 0;
    } else if (on) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  @override
  void dispose() {
    _openness.dispose();
    _labels.dispose();
    _loggedness.dispose();
    _compared.dispose();
    _filled.dispose();
    _open.dispose();
    _logged.dispose();
    _compare.dispose();
    _record.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _all,
    builder: (context, _) => widget.builder(
      context,
      _RowMotionValues(
        open: _openness.value,
        labels: _labels.value,
        logged: _loggedness.value,
        compare: _compared.value,
        comparing: widget.comparing,
        record: _filled.value,
      ),
    ),
  );
}
