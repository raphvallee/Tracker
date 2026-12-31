import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/session_draft.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/domain/services/session_changes.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/decimal_input_formatter.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/draft_tag.dart';
import 'package:tracker/ui/core/ui/draft_undo.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/effort_sheet.dart';
import 'package:tracker/ui/core/ui/effort_strip.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/hold_entry.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/core/ui/set_note.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/slide_up_panel.dart';
import 'package:tracker/ui/core/ui/step_button.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_confirmation.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/widgets/block_previous.dart';
import 'package:tracker/ui/workout/widgets/gym_picker.dart';
import 'package:tracker/ui/workout/widgets/machine_picker.dart';
import 'package:tracker/ui/workout/widgets/past_workouts_gym.dart';
import 'package:tracker/ui/workout/widgets/swap_parts.dart';
import 'package:tracker/ui/workout/widgets/variant_picker.dart';
import 'package:tracker/utils/decimal_input.dart';
import 'package:tracker/utils/duration_input.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// What the edit page hands back when it closes on purpose.
sealed class SessionEditResult {
  const SessionEditResult();
}

/// The edits were saved: [session] is the workout as written.
final class SessionSaved extends SessionEditResult {
  const SessionSaved(this.session);

  final WorkoutSession session;
}

/// The workout was deleted.
final class SessionDeleted extends SessionEditResult {
  const SessionDeleted();
}

/// A past workout opened as a draft: its name, gym and times in a card, and
/// every set under its exercise, edited in place. Nothing is written until
/// Save; an amber bar counts what would change. Delete lives in the menu,
/// behind a confirmation: History keeps everything unless asked twice.
class SessionEditPage extends StatefulWidget {
  const SessionEditPage({super.key, required this.session});

  final WorkoutSession session;

  @override
  State<SessionEditPage> createState() => _SessionEditPageState();
}

enum _Field { weight, reps }

class _SessionEditPageState extends State<SessionEditPage> with DataRefresh {
  /// The saved workout the draft was made from.
  late WorkoutSession _saved = widget.session;
  late SessionDraft _draft = SessionDraft.of(_saved);

  /// A stable id per draft set, in the same order: rows keep their state
  /// while sets are added and removed around them.
  late List<int> _rowIds;
  int _nextRowId = 0;

  /// The last edit and the draft from before it, while it can be undone.
  /// [row] is the set it changed: edits in a row to one set (a held stepper,
  /// its weight, then its reps) are undone as one.
  ({String label, int? row, SessionDraft draft, List<int> rowIds})? _undo;

  /// The set row opened up for editing.
  int? get _openId => _openRowId;
  set _openId(int? id) {
    _openRowId = id;
    if (id == null) _catchUpOnClose();
  }

  int? _openRowId;

  /// A change elsewhere waits for the open row or the edits to go.
  bool _missed = false;

  void _catchUpOnClose() {
    if (!_missed) return;
    // Once the row's values are committed and the frame built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) markStale();
    });
  }

  List<Gym> _gyms = const [];
  Map<int, String> _names = {};

  /// The exercises held for a time: their counts are times ("1:30"), and
  /// their weight is optional.
  Set<int> _timed = {};

  /// The exercises by id, for the machines each is done on.
  Map<int, Exercise> _exercisesById = {};

  /// What each exercise has to beat for a PR in this workout, and the draft
  /// they were read for.
  Map<int, ExerciseBests> _bests = const {};
  Object? _bestsFor;

  /// The places in the draft of its PRs, for the draft and the bests they
  /// were last worked out from.
  (SessionDraft, Map<int, ExerciseBests>, Set<int>)? _records;
  bool _didLoad = false;

  /// Saving or deleting: the page waits on the repository.
  bool _busy = false;

  /// The unit the open row's weight is typed in.
  WeightUnit? _unit;

  // The open row's values, as typed.
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _weightFocus = FocusNode(debugLabel: 'edit set weight');
  final _repsFocus = FocusNode(debugLabel: 'edit set reps');
  bool _hadWeightFocus = false;
  bool _hadRepsFocus = false;
  String? _weightError;
  String? _repsError;

  /// Asking whether to discard: a value still being typed is neither saved
  /// nor asked about meanwhile.
  bool _discarding = false;

  /// A step is asking to confirm its value.
  bool _asking = false;

  OverlayEntry? _overlay;

  /// The keypad is sliding away; its entry goes once it is out of sight.
  bool _overlayClosing = false;
  final _panelKey = GlobalKey<SlideUpPanelState>();
  Widget? _lastPanel;
  // The fields move from row to row with the open one: their keys carry
  // them, focus included, so the keypad can stay up across a switch.
  final _weightFieldKey = GlobalKey(debugLabel: 'edit set weight field');
  final _repsFieldKey = GlobalKey(debugLabel: 'edit set reps field');

  /// The folded rows by row id, as last built and what each was built from:
  /// an edit of the open set, on every frame of a drag along the number
  /// entry's ruler, leaves the others alone.
  final Map<int, (Object, Widget)> _folded = {};

  /// What is around the rows, as last built.
  final KeptParts _kept = KeptParts();

  /// The open row, as last built: the keypad scrolls it into view.
  BuildContext? _openRowContext;

  /// The save bar: an opening row keeps clear of it.
  final _barKey = GlobalKey(debugLabel: 'save bar');
  bool _pendingReveal = false;

  @override
  void initState() {
    super.initState();
    _rowIds = _freshRowIds();
    _weightFocus.addListener(_onFocusChange);
    _repsFocus.addListener(_onFocusChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _folded.clear();
    _followUnit();
    if (!_didLoad) {
      _didLoad = true;
      _readNames();
      // Known already for the PRs the workout has: marked from the start.
      _bests = {
        for (final MapEntry(key: id, value: record) in personalRecordsOf(
          context,
        ).inSession(_saved.id).entries)
          id: record.bests,
      };
    }
    _followBests();
  }

  /// Reads what there is to beat again once the draft's start, gym or
  /// exercises, or the weight unit, are not what it was read for.
  void _followBests() {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final ids = {for (final set in _draft.sets) set.exerciseId};
    final (before, gymId, unit) = (
      _draft.startTime,
      _draft.gymId,
      weightUnitOf(context),
    );
    final key = (before, gymId, unit, (ids.toList()..sort()).join(','));
    if (_bestsFor == key) return;
    _bestsFor = key;
    unawaited(() async {
      try {
        final bests = await readPersonalBests(
          repo,
          ids,
          before: before,
          gymId: gymId,
          unit: unit,
          exceptSessionId: _saved.id,
        );
        if (mounted && _bestsFor == key) setState(() => _bests = bests);
      } catch (error, stackTrace) {
        AppLog.error('history-edit-bests', error, stackTrace);
      }
    }());
  }

  /// Whether the draft's set at [index] is a PR.
  bool _isRecord(int index) {
    var known = _records;
    if (known == null ||
        !identical(known.$1, _draft) ||
        !identical(known.$2, _bests)) {
      final places = <int, List<int>>{};
      for (final (i, set) in _draft.sets.indexed) {
        (places[set.exerciseId] ??= []).add(i);
      }
      known = _records = (
        _draft,
        _bests,
        {
          for (final MapEntry(key: id, value: rows) in places.entries)
            if (_bests[id]?.recordIn([
                  for (final i in rows) _draft.sets[i].toSet(),
                ])
                case final place?)
              rows[place],
        },
      );
    }
    return known.$3.contains(index);
  }

  /// Settings switched units: the weight typed in the open row is the same
  /// weight in the new one.
  void _followUnit() {
    final unit = weightUnitOf(context);
    final from = _unit;
    _unit = unit;
    final index = _openIndex;
    if (from == null || from == unit || index == null) return;
    _weight.text = convertWeightText(
      _weight.text,
      from: from,
      to: unit,
      kilograms: _draft.sets[index].weight,
    );
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  void refreshData() {
    if (_busy) return;
    final fresh = _readSaved();
    if (fresh != null) _followGym(fresh);
    // With nothing edited the page follows; edits are kept, and [_save]
    // says what happened.
    final idle = _openId == null && _changes == 0;
    _missed = !idle && (fresh == null || !sameWorkout(fresh, _saved));
    if (fresh == null) {
      if (idle && (ModalRoute.of(context)?.isCurrent ?? false)) _leaveGone();
      return;
    }
    setState(() {
      if (idle && !sameWorkout(fresh, _saved)) _load(fresh);
      _folded.clear();
      _readNames();
      _bestsFor = null;
      _followBests();
    });
  }

  /// The workout as saved now; null once it was deleted or restored.
  WorkoutSession? _readSaved() {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return _saved;
    return repo.sessions.getByIdsSync([_saved.id]).firstOrNull;
  }

  /// Saving the first gym can give this workout that gym while the page is
  /// open, and Undo can take it off again. When nothing but the gym changed
  /// elsewhere, the page takes it and keeps its edits: a gym untouched here
  /// follows the stored one. One picked here stays, unless the stored one
  /// became yet another gym, which [_save] turns down.
  void _followGym(WorkoutSession fresh) {
    final base = _saved.gymId;
    final stored = fresh.gymId;
    if (base == stored) return;
    fresh.gymId = base;
    final onlyGym = sameWorkout(fresh, _saved);
    fresh.gymId = stored;
    if (!onlyGym) return;
    final draft = _draft.gymId;
    if (draft == base) {
      _draft = _draft.copyWith(gymId: stored);
    } else if (draft != stored && stored != null) {
      return;
    }
    _saved = fresh;
    if (_undo case final undo? when undo.draft.gymId == base) {
      _undo = (
        label: undo.label,
        row: undo.row,
        draft: undo.draft.copyWith(gymId: stored),
        rowIds: undo.rowIds,
      );
    }
  }

  void _load(WorkoutSession session) {
    _saved = session;
    _draft = SessionDraft.of(session);
    _rowIds = _freshRowIds();
    _undo = null;
    _openId = null;
    _weightError = null;
    _repsError = null;
  }

  /// The workout left History elsewhere: saving would bring it back.
  void _leaveGone() {
    showToast(context, 'This workout is no longer in History.');
    Navigator.of(context).pop(const SessionDeleted());
  }

  /// Save of edits to a workout that left History: they are kept until the
  /// person lets go of them.
  Future<void> _turnDownGone() async {
    final discard = await showConfirmSheet(
      context,
      title: 'Workout no longer in History',
      message:
          'It was deleted or restored somewhere else after you opened it, so '
          'these changes cannot be saved.',
      confirmLabel: 'Discard changes',
      cancelLabel: 'Keep reading',
      tone: ConfirmTone.destructive,
    );
    if (discard && mounted) {
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(const SessionDeleted());
    }
  }

  /// Exercises added here and deleted since: saved, they would name nothing.
  Set<int> _deletedSinceAdded(TrackerRepository repo) {
    final added = {for (final set in _draft.sets) set.exerciseId}
      ..removeAll({for (final set in _saved.sets) set.exerciseId});
    return added..removeAll(repo.exercises.getTitlesSync(added).keys);
  }

  /// The workout was changed elsewhere since the draft was made: it is never
  /// written over, so the edits go or the person keeps reading them.
  Future<void> _turnDownStale(WorkoutSession fresh) async {
    final load = await showConfirmSheet(
      context,
      title: 'Workout changed elsewhere',
      message:
          'It was saved somewhere else after you opened it, so these changes '
          'cannot be saved over it.',
      confirmLabel: 'Discard changes',
      cancelLabel: 'Keep reading',
      tone: ConfirmTone.destructive,
    );
    if (load && mounted) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _load(fresh));
      _followBests();
    }
  }

  /// A handful of names and gyms, read at once: the first frame shows them.
  void _readNames() {
    final repo = RepositoryScope.maybeOf(context);
    // Added and removed exercises included: Undo can bring either back.
    final ids = {..._saved.sets.map((set) => set.exerciseId), ..._names.keys};
    _names = {..._names, ...?repo?.exercises.getTitlesSync(ids)};
    _timed = {...?repo?.exercises.getTimedSync(ids)};
    _exercisesById = {...?repo?.exercises.getByIdsSync(ids)};
    try {
      _gyms = repo?.gyms.getAllSync() ?? const [];
    } on Object catch (error, stackTrace) {
      AppLog.error('history-edit', error, stackTrace);
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    _weight.dispose();
    _reps.dispose();
    _weightFocus.dispose();
    _repsFocus.dispose();
    super.dispose();
  }

  List<int> _freshRowIds() => [for (final _ in _draft.sets) _nextRowId++];

  /// How the open set's values are typed: a timed one's always on the
  /// keypad, whose keys are made for a time.
  NumberEntry get _entry => _openTimed
      ? NumberEntry.keypadSteppers
      : settingsOf(context, DisplaySetting.numberEntry)?.numberEntry ??
            NumberEntry.keypadSteppers;

  int get _changes => sessionChangeCount(_saved, _draft);

  String _nameOf(int exerciseId) => _names[exerciseId] ?? unknownExerciseName;

  bool _isTimed(int exerciseId) => _timed.contains(exerciseId);

  /// Whether the open set's exercise is held for a time.
  bool get _openTimed {
    final index = _openIndex;
    return index != null && _isTimed(_draft.sets[index].exerciseId);
  }

  /// A set's count as its field shows it: "8", or "1:30" held.
  String _countText(double reps, {required bool timed}) =>
      timed ? formatDuration(reps) : formatReps(reps);

  /// A weight as its field shows it; a timed set without one shows none.
  String _weightText(double kilograms, {required bool timed}) =>
      timed && kilograms == 0 ? '' : _displayWeight(kilograms);

  String get _gymLabel => _gymNameOf(_draft.gymId);

  String _gymNameOf(int? id) {
    if (id == null) return 'Other gym';
    for (final gym in _gyms) {
      if (gym.id == id) return gym.name;
    }
    return 'Unknown gym';
  }

  int? get _openIndex {
    final id = _openId;
    if (id == null) return null;
    final index = _rowIds.indexOf(id);
    return index < 0 ? null : index;
  }

  String _displayWeight(double kilograms) =>
      formatDecimal(displayWeightOf(context, kilograms));

  /// Changes the draft; the save bar then says [what] happened and offers
  /// to undo it.
  void _change(
    String what,
    SessionDraft Function(SessionDraft draft) change, {
    int? row,
  }) {
    _remember(what, row: row);
    setState(() => _draft = change(_draft));
    _followBests();
  }

  /// Keeps the draft as it is now for Undo, right before an edit.
  void _remember(String label, {int? row}) {
    if (row != null && _undo?.row == row) return;
    _undo = (label: label, row: row, draft: _draft, rowIds: [..._rowIds]);
  }

  void _takeBack() {
    final undo = _undo;
    if (undo == null) return;
    setState(() {
      _undo = null;
      _draft = undo.draft;
      _rowIds = undo.rowIds;
      _weightError = null;
      _repsError = null;
    });
    _followBests();
    final open = _openId;
    if (open == null) return;
    if (_openIndex == null) {
      // The open row was the set just added.
      setState(() => _openId = null);
      _unfocus();
    } else {
      // Its fields show the values that are back, or leaving them would
      // write the old ones again.
      _refill(open);
      _overlay?.markNeedsBuild();
    }
  }

  /// "Set changed, Bench press", for the set of [rowId] at [index].
  void _changeSet(
    int rowId,
    int index,
    SetDraft Function(SetDraft set) change,
  ) => _change(
    'Set changed, ${_nameOf(_draft.sets[index].exerciseId)}',
    (draft) => draft.updateSet(index, change),
    row: rowId,
  );

  // Workout fields ------------------------------------------------------

  Future<void> _editName() async {
    final name = await showEditSheet<String>(
      context,
      builder: (_) => _NameSheet(initial: _draft.title),
    );
    if (!mounted || name == null || name == _draft.title) return;
    _change('Name changed', (draft) => draft.copyWith(title: name));
  }

  Future<void> _pickGym() async {
    final picked = await showGymPicker(
      context,
      _gyms,
      title: 'Which gym?',
      currentId: _draft.gymId,
      includeNoGym: true,
      noGymLabel: 'Other gym',
      live: false,
    );
    if (!mounted || picked == null) return;
    if (picked is Gym && !_gyms.any((gym) => gym.id == picked.id)) {
      // Added from the sheet.
      _gyms = [..._gyms, picked];
    }
    final gymId = picked is Gym ? picked.id : null;
    if (gymId == _draft.gymId) return;
    _change('Gym changed', (draft) => draft.copyWith(gymId: gymId));
  }

  Future<void> _pickStart() async {
    final picked = await showEditSheet<DateTime>(
      context,
      builder: (_) => _TimeSheet(
        title: 'Started',
        initial: _draft.startTime,
        check: (time) {
          final end = _draft.endTime;
          return end != null && time.isAfter(end)
              ? 'It cannot start after it ended, at ${timeLabel(end, dateFormatOf(context))}.'
              : null;
        },
      ),
    );
    if (!mounted || picked == null || picked == _draft.startTime) return;
    _change('Start changed', (draft) => draft.copyWith(startTime: picked));
  }

  Future<void> _pickEnd() async {
    final picked = await showEditSheet<DateTime>(
      context,
      builder: (_) => _TimeSheet(
        title: 'Ended',
        initial: _draft.endTime ?? _draft.startTime,
        check: (time) => time.isBefore(_draft.startTime)
            ? 'It cannot end before it started, at '
                  '${timeLabel(_draft.startTime, dateFormatOf(context))}.'
            : null,
      ),
    );
    if (!mounted || picked == null || picked == _draft.endTime) return;
    _change('End changed', (draft) => draft.copyWith(endTime: picked));
  }

  String get _endLabel => _endLabelOf(_draft.startTime, _draft.endTime);

  String _endLabelOf(DateTime start, DateTime? end) {
    if (end == null) return 'Not set';
    final sameDay =
        end.year == start.year &&
        end.month == start.month &&
        end.day == start.day;
    final format = dateFormatOf(context);
    return sameDay ? timeLabel(end, format) : dateTimeLabel(end, format);
  }

  // Sets ----------------------------------------------------------------

  /// Opens the row of [rowId]: its values move into the fields. Values typed
  /// into the row being left are saved to it first. While a field is typed
  /// in, the keypad (or keyboard) stays up and moves on to the same field
  /// of the new row.
  void _openRow(int rowId) {
    final previous = _openId;
    if (previous == rowId) return;
    if (previous != null) {
      unawaited(
        _commitField(_Field.weight, rowId: previous, text: _weight.text),
      );
      unawaited(_commitField(_Field.reps, rowId: previous, text: _reps.text));
    }
    final typing = _focused;
    if (typing == null) FocusManager.instance.primaryFocus?.unfocus();
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    final set = _draft.sets[index];
    final timed = _isTimed(set.exerciseId);
    setState(() {
      _openId = rowId;
      _weight.text = _weightText(set.weight, timed: timed);
      _reps.text = _countText(set.reps, timed: timed);
      _weightError = null;
      _repsError = null;
    });
    if (typing != null) {
      // Typing replaces the new row's value, as after focusing it.
      final controller = _controllerOf(typing);
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
      _overlay?.markNeedsBuild();
    }
  }

  void _closeRow() {
    final open = _openId;
    if (open == null) return;
    unawaited(_commitField(_Field.weight, rowId: open, text: _weight.text));
    unawaited(_commitField(_Field.reps, rowId: open, text: _reps.text));
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _openId = null);
  }

  void _toggleWarmup(int rowId) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    _changeSet(rowId, index, (set) => set.copyWith(warmup: !set.warmup));
  }

  void _rate(int rowId, double? rpe) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0 || _draft.sets[index].rpe == rpe) return;
    _changeSet(rowId, index, (set) => set.copyWith(rpe: rpe));
  }

  Future<void> _pickEffort(int rowId, String label) async {
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    final choice = await showEffortSheet(
      context,
      title: label == 'W' ? 'Warm-up rating' : 'Set $label rating',
      scale: effortScaleOf(context),
      rpe: _draft.sets[index].rpe,
      live: false,
    );
    if (choice == null || !mounted) return;
    _rate(rowId, choice.rpe);
  }

  Future<void> _editNote(int rowId, String label) async {
    // What is typed in the open row counts first; a wrong value shows.
    if (!await _commitOpen() || !mounted) return;
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    _unfocus();
    final set = _draft.sets[index];
    final edit = await showSetNoteSheet(
      context,
      title: label == 'W' ? 'Note for the warm-up' : 'Note for set $label',
      description:
          '${_nameOf(set.exerciseId)}, '
          '${setLabel(context, set.weight, set.reps, timed: _isTimed(set.exerciseId))}',
      note: set.note,
      recent:
          RepositoryScope.maybeOf(context)?.sessions.getRecentNotesSync() ??
          const [],
    );
    if (edit == null || !mounted) return;
    final at = _rowIds.indexOf(rowId);
    if (at < 0 || _draft.sets[at].note == edit.note) return;
    _changeSet(rowId, at, (set) => set.copyWith(note: edit.note));
  }

  /// [note] in the words of a change, against [other] on its other side.
  static String _noteWords(SetNote? note, SetNote? other) => note == null
      ? 'no note'
      : note.text != other?.text
      ? 'note: ${note.text}'
      : note.nextTime
      ? 'note shows next time'
      : 'note not shown next time';

  void _removeSet(int rowId) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    if (_openId == rowId) {
      FocusManager.instance.primaryFocus?.unfocus();
      _openId = null;
    }
    _remember('Set deleted, ${_nameOf(_draft.sets[index].exerciseId)}');
    setState(() {
      _draft = _draft.removeSet(index);
      _rowIds.removeAt(index);
    });
  }

  void _addSet(
    int exerciseId, {
    double weight = 0,
    double reps = 1,
    int? machineId,
  }) {
    final at = _draft.addedSetIndex(exerciseId);
    final rowId = _nextRowId++;
    final isNew = !_draft.sets.any((set) => set.exerciseId == exerciseId);
    _remember('${isNew ? 'Exercise' : 'Set'} added, ${_nameOf(exerciseId)}');
    setState(() {
      _draft = _draft.addSet(
        exerciseId,
        weight: weight,
        reps: reps,
        machineId: machineId,
      );
      _rowIds.insert(at, rowId);
    });
    _openRow(rowId);
  }

  Future<void> _addExercise() async {
    _closeRow();
    final repo = RepositoryScope.maybeOf(context);
    final settings = SettingsCubit.maybeOf(context)?.state;
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise == null || !mounted) return;
    _names[exercise.id] = exercise.title;
    _exercisesById[exercise.id] = exercise;
    if (_draft.sets.any((set) => set.exerciseId == exercise.id)) {
      _addSet(exercise.id);
      return;
    }
    exercise.timed ? _timed.add(exercise.id) : _timed.remove(exercise.id);
    if (!widget.session.sets.any((set) => set.exerciseId == exercise.id)) {
      _addedKinds[exercise.id] = exercise.timed;
    }
    // Start from last time's top set (inside the current block, or carried
    // over from the last block), so the new set needs a nudge at most.
    final unit = settings?.unit ?? WeightUnit.kilograms;
    final (last, gyms) = repo == null
        ? (const LastTime(), const <Gym>[])
        : await (
            lastTimeAt(
              repo,
              exercise.id,
              exercise: exercise,
              gymId: _draft.gymId,
              block: settings?.currentBlock,
              unit: unit,
            ),
            repo.gyms.getAll(),
          ).wait;
    if (!mounted) return;
    // Another machine's weight counts only as far as it compares with the
    // one of this workout.
    final read = last.readAt(exercise, gyms, unit);
    final top = read.logged?.topSet(timed: exercise.timed);
    _addSet(
      exercise.id,
      weight: read.previous?.topSet(timed: exercise.timed)?.weight ?? 0,
      machineId: last.machine?.id,
      reps:
          top?.reps ??
          (exercise.timed ? 30 : (settings?.defaultReps ?? 8).toDouble()),
    );
  }

  /// Says which machine, or variant, every set of [exercise] was done on.
  Future<void> _pickMachine(Exercise exercise) async {
    _closeRow();
    final sets = _draft.sets.where((set) => set.exerciseId == exercise.id);
    final gymId = _draft.gymId;
    final selectedId = _machineOf(exercise, sets.first.machineId)?.id;
    final id = exercise.variants.isNotEmpty
        ? await showVariantPicker(
            context,
            exercise: exercise,
            gymId: gymId,
            gymName: _gyms.where((gym) => gym.id == gymId).firstOrNull?.name,
            selectedId: selectedId,
            weights: false,
            live: false,
          )
        : await showMachinePicker(
            context,
            exercise: exercise,
            gymId: gymId,
            selectedId: selectedId,
            loggedEarlier: sets.any((set) => set.machineId == null),
            live: false,
          );
    if (id == null || !mounted) return;
    // One just added is not in the exercise as last read.
    setState(_readNames);
    if (sets.every((set) => set.machineId == id)) return;
    _change(
      '${exercise.variants.isEmpty ? 'Machine' : 'Variant'} changed, '
      '${_nameOf(exercise.id)}',
      (draft) => draft.copyWith(
        sets: [
          for (final set in draft.sets)
            set.exerciseId == exercise.id ? set.copyWith(machineId: id) : set,
        ],
      ),
    );
  }

  /// The machine a set naming [machineId] was done on at the draft's gym. Of
  /// an exercise with variants it stays the same one when the gym changes
  /// ([ExerciseRepository.followGym]).
  ExerciseMachine? _machineOf(Exercise exercise, int? machineId) => machineById(
    exercise,
    machineSlotOf(
      exercise,
      machineId: machineId,
      gymId: exercise.variants.isEmpty ? _draft.gymId : _saved.gymId,
    ).machineId,
  );

  /// Which machine an exercise was done on, under its name; nothing while
  /// its machines have no names.
  Widget? _machineLine(int exerciseId, List<int> indices) {
    final exercise = _exercisesById[exerciseId];
    if (exercise == null || !convertsAcrossGyms(exercise)) return null;
    final used = machinesUsedLabel(exercise, [
      for (final i in indices)
        _machineOf(exercise, _draft.sets[i].machineId)?.id,
    ]);
    final asks = used == null && exercise.variants.isNotEmpty;
    if (used == null && !asks && machinesAt(exercise, _draft.gymId).isEmpty) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
      child: SwapNotice(
        icon: machineIcon,
        text: used ?? (asks ? 'Which variant is this?' : 'No machine said'),
        action: asks ? 'Choose' : 'Change',
        onPress: () => _pickMachine(exercise),
      ),
    );
  }

  // Typed values ----------------------------------------------------------

  /// Commits under way, by field: the blur of a field and a Save can both
  /// commit the same value, and must not ask about it twice.
  final Map<_Field, ({int rowId, String text, Future<bool> result})> _commits =
      {};

  /// Writes the typed [text] of [field] to the set of [rowId], once it is a
  /// valid value. A weight or a rep count out of the ordinary asks first, as
  /// in a workout. Completes with false while the text is not a valid value,
  /// or when the value was turned down.
  Future<bool> _commitField(
    _Field field, {
    required int rowId,
    required String text,
  }) {
    final trimmed = text.trim();
    final pending = _commits[field];
    if (pending != null && pending.rowId == rowId && pending.text == trimmed) {
      return pending.result;
    }
    final result = _commit(field, rowId, trimmed);
    _commits[field] = (rowId: rowId, text: trimmed, result: result);
    result.whenComplete(() {
      if (identical(_commits[field]?.result, result)) _commits.remove(field);
    });
    return result;
  }

  Future<bool> _commit(_Field field, int rowId, String text) async {
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return true;
    final set = _draft.sets[index];
    final isOpen = _openId == rowId;
    final timed = _isTimed(set.exerciseId);
    if (field == _Field.weight) {
      // A timed set's weight is optional: none is 0.
      final weightless = timed && text.trim().isEmpty;
      // The stored weight left as shown stays valid: 10000 kg reads just
      // over the pound limit.
      final typed = parseDecimal(text, allowNegative: true);
      final kept =
          typed != null && formatDecimal(typed) == _displayWeight(set.weight);
      final error = weightless || kept
          ? null
          : requiredWeight(text, unit: weightUnitOf(context));
      if (isOpen && error != _weightError) {
        setState(() => _weightError = error);
      }
      if (error != null) return false;
      final displayed = weightless
          ? 0.0
          : parseDecimal(text, allowNegative: true)!;
      if (formatDecimal(displayed) == _displayWeight(set.weight)) return true;
      final answer = await confirmWeightEntry(
        context,
        displayed,
        reps: set.reps,
        timed: timed,
        reference: _referenceOf(set),
      );
      if (!mounted) return false;
      if (answer != EntryAnswer.use) {
        _turnDown(field, rowId, answer);
        return false;
      }
      _setWeight(rowId, displayed);
    } else if (timed) {
      final error = requiredDuration(text);
      if (isOpen) setState(() => _repsError = error);
      if (error != null) return false;
      final seconds = parseDuration(text)!;
      // A time typed as 0:90 reads 1:30 once it is kept.
      if (isOpen) _reps.text = formatDuration(seconds);
      _setReps(rowId, seconds);
    } else {
      final error = requiredReps(text);
      if (isOpen && error != _repsError) setState(() => _repsError = error);
      if (error != null) return false;
      final reps = parseDecimal(text)!;
      if (reps == set.reps) return true;
      final answer = await confirmRepsEntry(
        context,
        reps,
        weight: displayWeightOf(context, set.weight),
        reference: _referenceOf(set),
      );
      if (!mounted) return false;
      if (answer != EntryAnswer.use) {
        _turnDown(field, rowId, answer);
        return false;
      }
      _setReps(rowId, reps);
    }
    return true;
  }

  /// The set as it is before the value asked about.
  ConfirmValue _referenceOf(SetDraft set) => (
    value: setLabel(
      context,
      set.weight,
      set.reps,
      timed: _isTimed(set.exerciseId),
    ),
    label: 'before',
  );

  /// A value that was not used: the set's own is back in its field, which
  /// opens to type another when that was the answer.
  void _turnDown(_Field field, int rowId, EntryAnswer answer) {
    _refill(rowId);
    if (answer == EntryAnswer.change && _openId == rowId) {
      _focusOf(field).requestFocus();
    }
  }

  /// Puts the set's values back in the open row's fields.
  void _refill(int rowId) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0 || _openId != rowId) return;
    final set = _draft.sets[index];
    final timed = _isTimed(set.exerciseId);
    setState(() {
      _weight.text = _weightText(set.weight, timed: timed);
      _reps.text = _countText(set.reps, timed: timed);
    });
  }

  /// Sets [displayed] (in the shown unit) as the weight of [rowId]'s set. The
  /// stored kilograms stay exactly as saved unless the shown value moved
  /// away from them: converting a rounded pounds value back would drift.
  void _setWeight(int rowId, double displayed) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0) return;
    final set = _draft.sets[index];
    final saved = savedSetOf(_saved, set);
    final kilograms =
        saved != null &&
            _displayWeight(saved.weight) == formatDecimal(displayed)
        ? saved.weight
        : kilogramsFromDisplay(context, displayed);
    if (kilograms == set.weight) return;
    _changeSet(rowId, index, (set) => set.copyWith(weight: kilograms));
  }

  void _setReps(int rowId, double reps) {
    final index = _rowIds.indexOf(rowId);
    if (index < 0 || _draft.sets[index].reps == reps) return;
    _changeSet(rowId, index, (set) => set.copyWith(reps: reps));
  }

  /// Saves what the open row's fields hold. False when one is not a valid
  /// value (its error shows and the row stays open) or was turned down.
  Future<bool> _commitOpen() async {
    final open = _openId;
    if (open == null) return true;
    final weight = _weight.text;
    final reps = _reps.text;
    // One after the other: each may ask about its value.
    final weightOk = await _commitField(
      _Field.weight,
      rowId: open,
      text: weight,
    );
    if (!mounted) return false;
    final repsOk = await _commitField(_Field.reps, rowId: open, text: reps);
    return weightOk && repsOk;
  }

  /// The value a step of [field] starts from: what is typed, else the
  /// set's.
  double _stepBase(_Field field) {
    final set = _draft.sets[_openIndex!];
    return field == _Field.weight
        ? parseDecimal(_weight.text, allowNegative: true) ??
              displayWeightOf(context, set.weight)
        : (_openTimed ? parseDuration(_reps.text) : parseDecimal(_reps.text)) ??
              set.reps;
  }

  /// Asks [ask] for a step, keeping the steps after it (a hold, a drag on
  /// the ruler) from asking again meanwhile. What the other field holds is
  /// kept first: its own question must not open under this one, which would
  /// take its focus. False when the step must not happen.
  Future<bool> _confirmStep(
    _Field field,
    int rowId,
    Future<EntryAnswer> Function(SetDraft set) ask,
  ) async {
    _asking = true;
    try {
      final other = field == _Field.weight ? _Field.reps : _Field.weight;
      final kept = await _commitField(
        other,
        rowId: rowId,
        text: _controllerOf(other).text,
      );
      if (!kept || !mounted || _openId != rowId) return false;
      final answer = await ask(_draft.sets[_openIndex!]);
      if (!mounted || _openId != rowId) return false;
      if (answer != EntryAnswer.use) _turnDown(field, rowId, answer);
      return answer == EntryAnswer.use;
    } finally {
      _asking = false;
    }
  }

  /// After a step from the keypad, the next key typed starts over.
  void _selectForKeypad(_Field field) {
    if (!_entry.usesKeypad || !_focusOf(field).hasFocus) return;
    final controller = _controllerOf(field);
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  Future<void> _step(_Field field, int direction) async {
    // The keypad outlives the page by a frame, with its ruler still moving.
    if (!mounted) return;
    final rowId = _openId;
    if (rowId == null || _openIndex == null || _asking) return;
    final current = _stepBase(field);
    if (field == _Field.weight) {
      final unit = weightUnitOf(context);
      final next = (current + unit.weightStep * direction)
          .clamp(unit.lowestWeight, unit.highestWeight)
          .toDouble();
      // Ask once, as the weight crosses into what needs a second look.
      final threshold = unit.heavyWeightThreshold;
      if ((current >= 0 && next < 0) ||
          (current <= threshold && next > threshold)) {
        if (!await _confirmStep(
          field,
          rowId,
          (set) => confirmWeightEntry(
            context,
            next,
            reps: set.reps,
            timed: _openTimed,
            reference: _referenceOf(set),
          ),
        )) {
          return;
        }
      }
      setState(() {
        _weight.text = formatDecimal(next);
        _weightError = null;
      });
      _selectForKeypad(field);
      _setWeight(rowId, next);
    } else if (_openTimed) {
      // Five seconds a step, never under one second.
      final next = (current + KeypadSteps.holdStep * direction)
          .clamp(1.0, maximumHoldSeconds)
          .toDouble();
      setState(() {
        _reps.text = formatDuration(next);
        _repsError = null;
      });
      _selectForKeypad(field);
      _setReps(rowId, next);
    } else {
      // Stepping never goes below one rep, or below a partial rep typed in.
      final next = (current + direction)
          .clamp(math.min(1.0, math.max(current, minimumReps)), maximumReps)
          .toDouble();
      if (current <= highRepsThreshold && next > highRepsThreshold) {
        if (!await _confirmStep(
          field,
          rowId,
          (set) => confirmRepsEntry(
            context,
            next,
            weight: displayWeightOf(context, set.weight),
            reference: _referenceOf(set),
          ),
        )) {
          return;
        }
      }
      setState(() {
        _reps.text = formatReps(next);
        _repsError = null;
      });
      _selectForKeypad(field);
      _setReps(rowId, next);
    }
  }

  /// A step from the buttons beside the value, felt when it moved. The
  /// keypad's steppers tick themselves.
  void _pressStep(_Field field, int direction) {
    final controller = _controllerOf(field);
    final before = controller.text;
    unawaited(_step(field, direction));
    if (controller.text != before) Haptics.tick();
  }

  // Focus and number entry ------------------------------------------------

  TextEditingController _controllerOf(_Field field) =>
      field == _Field.weight ? _weight : _reps;

  FocusNode _focusOf(_Field field) =>
      field == _Field.weight ? _weightFocus : _repsFocus;

  _Field? get _focused => _weightFocus.hasFocus
      ? _Field.weight
      : _repsFocus.hasFocus
      ? _Field.reps
      : null;

  void _onFocusChange() {
    if (!mounted) return;
    for (final field in _Field.values) {
      final focused = _focusOf(field).hasFocus;
      final had = field == _Field.weight ? _hadWeightFocus : _hadRepsFocus;
      if (focused && !had) {
        // Typing replaces the value: select it once the tap that focused the
        // field has placed its caret.
        final controller = _controllerOf(field);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_focusOf(field).hasFocus) return;
          controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: controller.text.length,
          );
        });
        if (_entry.usesKeypad) _pendingReveal = true;
      } else if (!focused && had && _openId != null && !_discarding) {
        unawaited(
          _commitField(field, rowId: _openId!, text: _controllerOf(field).text),
        );
      }
      if (field == _Field.weight) {
        _hadWeightFocus = focused;
      } else {
        _hadRepsFocus = focused;
      }
    }
    setState(() {});
    _syncOverlay();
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
    return OnKeyboard(
      // The keyboard bar rides on the phone's keyboard.
      rides: !_entry.usesKeypad,
      child: IgnorePointer(
        ignoring: _overlayClosing,
        child: SlideUpPanel(
          key: _panelKey,
          onDismiss: _entry.usesKeypad ? _unfocus : null,
          child: panel,
        ),
      ),
    );
  }

  Widget _panel(_Field field) {
    final isWeight = field == _Field.weight;
    final index = _openIndex;
    final label = index == null ? '' : _labelOf(index);
    final who = label == 'W' ? 'Warm-up' : 'Set $label';
    if (_entry.usesKeypad) {
      return NumberKeypad(
        semanticsLabel: isWeight
            ? '$who ${_openTimed ? 'added weight' : 'weight'}, in '
                  '${weightUnitOf(context).symbol}'
            : '$who${_openTimed ? ', time held' : ' reps'}',
        allowSign: isWeight,
        logLabel: 'Done',
        live: false,
        onLog: _unfocus,
        onKey: (key, digit) => _onKey(field, key, digit),
        steps: _keypadSteps(field),
      );
    }
    return KeyboardToolbar(
      onSign: isWeight ? () => _onKey(field, KeypadKey.sign, '') : null,
      onNext: () => _onKey(field, KeypadKey.next, ''),
      logLabel: 'Done',
      live: false,
      onLog: _unfocus,
    );
  }

  /// The keypad's steppers for [field], in the number entries that have
  /// them.
  KeypadSteps? _keypadSteps(_Field field) {
    final entry = _entry;
    if (!entry.usesKeypad || _openIndex == null) return null;
    final ruler = entry == NumberEntry.keypadRuler;
    final value = _stepBase(field);
    void onStep(int direction) => _step(field, direction);
    return field == _Field.weight
        ? KeypadSteps.weight(
            ruler: ruler,
            value: value,
            unit: weightUnitOf(context),
            onStep: onStep,
          )
        : _openTimed
        ? KeypadSteps.time(value: value, onStep: onStep)
        : KeypadSteps.reps(ruler: ruler, value: value, onStep: onStep);
  }

  void _onKey(_Field field, KeypadKey key, String digit) {
    switch (key) {
      case KeypadKey.next:
        if (field == _Field.weight) {
          _repsFocus.requestFocus();
        } else {
          unawaited(_nextSet());
        }
      case KeypadKey.hide:
        _unfocus();
      case KeypadKey.digit:
      case KeypadKey.backspace:
      case KeypadKey.clear:
      case KeypadKey.sign:
        if (_openTimed && field == _Field.reps) {
          applyTimeKey(_reps, key, digit: digit);
        } else {
          applyKeypadKey(
            _controllerOf(field),
            key,
            digit: digit,
            allowNegative: field == _Field.weight,
          );
        }
        setState(() {});
        _overlay?.markNeedsBuild();
    }
  }

  /// Next on the reps: on to the same exercise's next set, as in a workout,
  /// or done after its last. A value that is not valid, or turned down, stays
  /// to be put right.
  Future<void> _nextSet() async {
    final open = _openId;
    final index = _openIndex;
    if (open == null || index == null) return;
    final exerciseId = _draft.sets[index].exerciseId;
    final after = _draft.sets.indexWhere(
      (set) => set.exerciseId == exerciseId,
      index + 1,
    );
    if (after < 0) {
      _unfocus();
      return;
    }
    final next = _rowIds[after];
    if (!await _commitOpen() || !mounted || _openId != open) return;
    _openRow(next);
    (_isTimed(exerciseId) ? _repsFocus : _weightFocus).requestFocus();
  }

  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  /// Where the page stops being seen, in global coordinates: the keypad's
  /// top while it is up, the phone keyboard's bar, else the save bar's top
  /// or the page's own bottom.
  double _visibleBottom() {
    final media = mediaNow(context);
    final size = media.size;
    if (_focused != null) {
      if (_entry.usesKeypad) {
        return size.height -
            NumberKeypad.heightOf(_entry, screen: media.size.height) -
            media.padding.bottom;
      }
      final keyboard = media.viewInsets.bottom;
      if (keyboard > 0) return size.height - keyboard - 56;
    }
    var bottom = size.height;
    final page = context.findRenderObject();
    if (page is RenderBox && page.attached && page.hasSize) {
      bottom = page.localToGlobal(Offset(0, page.size.height)).dy;
    }
    final bar = _barKey.currentContext?.findRenderObject();
    if (bar is RenderBox && bar.attached && bar.hasSize) {
      bottom = math.min(bottom, bar.localToGlobal(Offset.zero).dy);
    }
    return bottom;
  }

  /// Keeps a row that is opening clear of the keypad or the save bar.
  void _followOpening(BuildContext rowContext, double share) {
    if (!mounted) return;
    followOpening(rowContext, share, visibleBottom: _visibleBottom());
  }

  /// The keypad is an overlay the scroll view cannot see: scroll the open
  /// row into the space above it. Runs after the frame that made the room.
  void _revealAboveKeypad() {
    final rowContext = _openRowContext;
    if (_openId == null || rowContext == null || !rowContext.mounted) return;
    final box = rowContext.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final scrollable = Scrollable.maybeOf(rowContext);
    if (scrollable == null) return;
    final media = mediaNow(rowContext);
    final keypadTop =
        media.size.height -
        NumberKeypad.heightOf(_entry, screen: media.size.height) -
        media.padding.bottom;
    final rowBottom = box.localToGlobal(Offset(0, box.size.height)).dy + 12;
    final position = scrollable.position;
    var overlap = rowBottom - keypadTop;
    if (isTightOf(rowContext)) {
      // In large text the row is taller than the room over the keypad. It
      // stops with its top under the title bar: its numbers are what is
      // typed.
      final toTop =
          RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset -
          position.pixels;
      overlap = math.min(overlap, toTop);
    }
    if (overlap <= 0) return;
    final target = (position.pixels + overlap).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (Motion.reduced(rowContext)) {
      position.jumpTo(target);
      return;
    }
    // On the keypad's own clock, so the row rises with it.
    position.animateTo(target, duration: Motion.panelIn, curve: Motion.enter);
  }

  // Saving, discarding, deleting -------------------------------------------

  /// Asks before the draft goes, listing what each change goes back to.
  Future<bool> _confirmDiscard() async {
    final changes = sessionChanges(_saved, _draft);
    _discarding = true;
    try {
      return await showConfirmSheet(
        context,
        title: 'Discard ${plural('change', changes.length)}?',
        message: 'Your workout goes back to:',
        confirmLabel: changes.length == 1
            ? 'Discard change'
            : 'Discard changes',
        cancelLabel: 'Keep editing',
        tone: ConfirmTone.destructive,
        child: ConfirmRows([for (final change in changes) _changeRow(change)]),
      );
    } finally {
      _discarding = false;
    }
  }

  ConfirmRow _changeRow(SessionChange change) {
    final saved = _saved;
    switch (change) {
      case FieldChange(:final field):
        final (title, before, after) = switch (field) {
          SessionField.title => ('Name', _draft.title, saved.title),
          SessionField.gym => ('Gym', _gymLabel, _gymNameOf(saved.gymId)),
          SessionField.start => (
            'Started',
            dateTimeLabel(_draft.startTime, dateFormatOf(context)),
            dateTimeLabel(saved.startTime, dateFormatOf(context)),
          ),
          SessionField.end => (
            'Ended',
            _endLabelOf(_draft.startTime, _draft.endTime),
            _endLabelOf(saved.startTime, saved.endTime),
          ),
        };
        return ConfirmRow(title, before: before, after: after);
      case SetChange(:final exerciseId, :final number, :final draft):
        final was = change.saved;
        final edited = draft != null && was != null;
        // The rating and the type are only named when they are the change.
        final rated = edited && draft.rpe != was.rpe;
        final retyped = edited && draft.warmup != was.isWarmup;
        final noted = edited && draft.note != was.setNote;
        final moved = edited && draft.machineId != was.machineId;
        String label(
          double kilograms,
          double reps,
          double? rpe,
          bool warmup,
          SetNote? note,
          SetNote? other,
          int? machineId,
        ) => [
          setLabel(context, kilograms, reps, timed: _isTimed(exerciseId)),
          if (rated)
            rpe == null
                ? 'not rated'
                : effortLabel(effortScaleOf(context), rpe),
          if (retyped) warmup ? 'warm-up' : 'working set',
          if (noted) _noteWords(note, other),
          if (moved) _onMachine(exerciseId, machineId),
        ].join(', ');
        return ConfirmRow(
          // The number never wraps away from its "set".
          '${_nameOf(exerciseId)}, '
          '${number == null ? 'warm-up' : 'set\u00A0$number'}',
          before: draft == null
              ? 'Deleted'
              : label(
                  draft.weight,
                  draft.reps,
                  draft.rpe,
                  draft.warmup,
                  draft.note,
                  was?.setNote,
                  draft.machineId,
                ),
          after: was == null
              ? 'Deleted'
              : label(
                  was.weight,
                  was.reps,
                  was.rpe,
                  was.isWarmup,
                  was.setNote,
                  draft?.note,
                  was.machineId,
                ),
        );
    }
  }

  /// "on Hammer Strength", for a set whose machine changed.
  String _onMachine(int exerciseId, int? machineId) {
    final exercise = _exercisesById[exerciseId];
    final machine = exercise == null ? null : _machineOf(exercise, machineId);
    if (exercise == null || machine == null) {
      return exercise?.variants.isEmpty ?? true
          ? 'no machine said'
          : 'no variant said';
    }
    return exercise.variants.isEmpty
        ? 'on ${machineNameOf(exercise, machine)}'
        : 'on ${machineLabel(exercise, machine)}';
  }

  Future<void> _askDiscard() async {
    if (await _confirmDiscard() && mounted) _discard();
  }

  void _discard() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _draft = SessionDraft.of(_saved);
      _rowIds = _freshRowIds();
      _undo = null;
      _openId = null;
      _weightError = null;
      _repsError = null;
    });
  }

  /// The kind (timed or not) of each exercise added here, as its sets were
  /// typed. Nothing is logged for it yet, so it can still be switched.
  final Map<int, bool> _addedKinds = {};

  /// The name of an added exercise that was switched between timed and
  /// counted since, which would turn reps into seconds or back.
  Future<String?> _switched(TrackerRepository repo) async {
    final held = {for (final set in _draft.sets) set.exerciseId};
    for (final MapEntry(key: id, value: timed) in _addedKinds.entries) {
      if (!held.contains(id)) continue;
      final now = await repo.exercises.getById(id);
      if (now != null && now.timed != timed) return now.title;
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy) return;
    SwipeToDelete.settle();
    // A value still in its field is part of the draft: commit it first (it
    // may ask about it), and keep the page open while it is not valid.
    if (!await _commitOpen() || !mounted) return;
    final fresh = _readSaved();
    if (fresh == null) return _turnDownGone();
    _followGym(fresh);
    if (!sameWorkout(fresh, _saved)) return _turnDownStale(fresh);
    final repo = RepositoryScope.maybeOf(context);
    if (repo != null) {
      if (_deletedSinceAdded(repo).firstOrNull case final id?) {
        showFailureToast(
          context,
          '${_nameOf(id)} was deleted. Delete its sets to save the workout.',
        );
        return;
      }
    }
    var updated = _draft.applyTo(fresh);
    setState(() => _busy = true);
    try {
      if (repo != null && updated.gymId != fresh.gymId) {
        final moved = await repo.exercises.followGym(
          [for (final set in updated.sets) (set.exerciseId, set.machineId)],
          from: fresh.gymId,
          to: updated.gymId,
        );
        for (final set in updated.sets) {
          set.machineId =
              moved[(set.exerciseId, set.machineId)] ?? set.machineId;
        }
      }
      final switched = repo == null ? null : await _switched(repo);
      if (switched != null) {
        if (!mounted) return;
        setState(() => _busy = false);
        showFailureToast(
          context,
          '$switched changed between timed and counted. Delete its sets '
          'and add it again to save.',
          duration: const Duration(seconds: 6),
        );
        return;
      }
      await repo?.sessions.put(updated);
      // The Undo of the first gym would take back what was just saved.
      endFirstGymUndo();
    } catch (error, stackTrace) {
      AppLog.error('history-edit', error, stackTrace);
      if (!mounted) return;
      setState(() => _busy = false);
      showFailureToast(context, 'Could not save the changes.');
      return;
    }
    if (repo != null) {
      unawaited(_refreshGymFactors(repo));
    }
    if (!mounted) return;
    closeOwnRoute(context, SessionSaved(updated));
  }

  Future<void> _delete() async {
    if (_busy) return;
    final session = _saved;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Delete ${session.title}?',
      message:
          '${timeRangeLabel(session.startTime, session.endTime, dateFormatOf(context))}. This '
          'cannot be undone.',
      confirmLabel: 'Delete workout',
      cancelLabel: 'Keep workout',
      tone: ConfirmTone.destructive,
      child: session.sets.isEmpty
          ? null
          : ConfirmRows([
              for (final group in groupByExercise(session.sets))
                ConfirmRow(
                  _nameOf(group.exerciseId),
                  detail: setCountsLabel(group.workingCount, group.warmupCount),
                ),
            ]),
    );
    if (!confirmed || !mounted) return;
    // Another workout may be under this id by now.
    final fresh = _readSaved();
    if (fresh != null && !sameWorkout(fresh, _saved)) {
      return _turnDownStale(fresh);
    }
    final repo = RepositoryScope.maybeOf(context);
    setState(() => _busy = true);
    try {
      if (repo != null && !await repo.sessions.delete(session.id)) {
        throw StateError('session ${session.id} was not found');
      }
    } catch (error, stackTrace) {
      AppLog.error('history-delete', error, stackTrace);
      if (!mounted) return;
      setState(() => _busy = false);
      showFailureToast(context, 'Could not delete the workout.');
      return;
    }
    if (repo != null) {
      unawaited(_refreshGymFactors(repo));
    }
    if (!mounted) return;
    closeOwnRoute(context, const SessionDeleted());
  }

  // Build -----------------------------------------------------------------

  /// The badge of the set at [index]: its number among its exercise's
  /// working sets, or W.
  String _labelOf(int index) {
    final set = _draft.sets[index];
    if (set.warmup) return 'W';
    var working = 0;
    for (var i = 0; i <= index; i++) {
      final other = _draft.sets[i];
      if (other.exerciseId == set.exerciseId && !other.warmup) working++;
    }
    return '$working';
  }

  @override
  Widget build(BuildContext context) {
    if (!TabVisibilityScope.isActiveOf(context) && _focused != null) {
      // Another tab is showing: put the keypad away with the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) => _unfocus());
    }
    final changes = _changes;
    final keypadOpen = _entry.usesKeypad && _focused != null;
    if (keypadOpen && _pendingReveal) {
      _pendingReveal = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealAboveKeypad());
    }
    return PopScope(
      canPop: changes == 0,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard() && mounted) {
          navigator.pop();
        }
      },
      // The value fields are Material text fields; the page paints nothing.
      child: RowTextScale(
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: <Widget>[
              CustomScrollView(
                slivers: <Widget>[
                  _kept.part(
                    'bar',
                    const [],
                    () => CustomAppBar(
                      context,
                      title: 'Edit workout',
                      actions: [_menu()],
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: MaxWidth(
                      child: EntryRoom(
                        keypad: keypadOpen
                            ? NumberKeypad.heightOf(
                                _entry,
                                screen: MediaQuery.heightOf(context),
                              )
                            : null,
                        gap: kKeyboardRevealGap,
                        atRest: kKeyboardRevealGap,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _kept.part('fields', [
                              _draft.title,
                              _draft.gymId,
                              _gymLabel,
                              _draft.startTime,
                              dateTimeLabel(
                                _draft.startTime,
                                dateFormatOf(context),
                              ),
                              _draft.endTime,
                              _endLabel,
                              _saved,
                              context.theme,
                            ], () => _fieldsCard(context)),
                            ..._exercises(context),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: _kept.part(
                                'add exercise',
                                const [],
                                () => AppButton.quiet(
                                  small: true,
                                  prefix: FLucideIcons.plus,
                                  label: 'Add exercise',
                                  onPress: _addExercise,
                                ),
                              ),
                            ),
                            // Room to scroll clear of the save bar, opening
                            // and closing with it.
                            AnimatedReveal(
                              fade: false,
                              child: changes == 0
                                  ? null
                                  : const SizedBox(height: 76),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // Slides up from the bottom edge while there are unsaved
              // changes, and back down once they are saved or discarded.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedReveal(
                  fade: false,
                  child: changes == 0
                      ? null
                      : _SaveBar(
                          key: _barKey,
                          count: changes,
                          busy: _busy,
                          last: _undo?.label,
                          onUndo: _takeBack,
                          onDiscard: _askDiscard,
                          onSave: _save,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  TitleBarAction _menu() => .menu(
    tooltip: 'Workout options',
    actions: [
      MenuAction.destructive(label: 'Delete workout', onPress: _delete),
    ],
  );

  Widget _fieldsCard(BuildContext context) {
    final saved = _saved;
    return ItemCard(
      divider: .full,
      children: <FItemMixin>[
        _valueRow(
          context,
          title: 'Name',
          value: _draft.title,
          changed: _draft.title.trim() != saved.title,
          onPress: _editName,
        ),
        _valueRow(
          context,
          title: 'Gym',
          value: _gymLabel,
          changed: _draft.gymId != saved.gymId,
          onPress: _pickGym,
        ),
        _valueRow(
          context,
          title: 'Started',
          value: dateTimeLabel(_draft.startTime, dateFormatOf(context)),
          changed: !_draft.startTime.isAtSameMomentAs(saved.startTime),
          onPress: _pickStart,
          // With a year and AM or PM it is wider than a small phone.
          maxLines: 2,
        ),
        _valueRow(
          context,
          title: 'Ended',
          value: _endLabel,
          changed: _draft.endTime != saved.endTime,
          onPress: _pickEnd,
          maxLines: 2,
        ),
      ],
    );
  }

  /// A row with its value and a chevron; a changed value is marked amber.
  FItem _valueRow(
    BuildContext context, {
    required String title,
    required String value,
    required bool changed,
    required VoidCallback onPress,
    int maxLines = 1,
  }) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    // Large text: the value goes under its name, where a date has a line.
    final tight = isTightOf(context);
    final name = <Widget>[
      Text(title),
      if (changed) ...[const SizedBox(width: 8), const DraftDot()],
    ];
    final shown = Text(
      value,
      maxLines: tight ? 3 : maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: tight ? TextAlign.start : TextAlign.end,
      style: TextStyle(color: muted),
    );
    return FItem.raw(
      onPress: onPress,
      child: Row(
        children: <Widget>[
          if (tight)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(mainAxisSize: MainAxisSize.min, children: name),
                  shown,
                ],
              ),
            )
          else ...[
            ...name,
            const SizedBox(width: 12),
            Expanded(child: shown),
          ],
          const SizedBox(width: 4),
          AppIcon(
            FLucideIcons.chevronRight,
            color: muted,
            size: theme.typography.body.md.fontSize,
          ),
        ],
      ),
    );
  }

  /// An exercise's name with its set counts beside it. In large text the
  /// counts go under it, as beside it they leave a name half a word a line.
  static Widget _groupHeader(
    BuildContext context, {
    required Widget name,
    required Widget counts,
  }) => isTightOf(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[name, counts],
        )
      : Row(
          children: <Widget>[
            Expanded(child: name),
            const SizedBox(width: 8),
            counts,
          ],
        );

  List<Widget> _exercises(BuildContext context) {
    final theme = context.theme;
    final inView =
        (MediaQuery.sizeOf(context).height - _overRows) ~/ _rowHeight;
    var place = 0;
    final groups = <int, List<int>>{};
    for (final (i, set) in _draft.sets.indexed) {
      (groups[set.exerciseId] ??= <int>[]).add(i);
    }
    return [
      for (final MapEntry(key: exerciseId, value: indices)
          in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
          child: _groupHeader(
            context,
            name: NameText(
              _nameOf(exerciseId),
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            counts: Text(
              setCountsLabel(
                indices.where((i) => !_draft.sets[i].warmup).length,
                indices.where((i) => _draft.sets[i].warmup).length,
              ),
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
        ),
        ?_machineLine(exerciseId, indices),
        for (final index in indices)
          LaterFrame(
            key: ValueKey('edit-set-${_rowIds[index]}'),
            frames: _frameOf(place++, inView),
            child: _setRow(context, index),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _kept.part(
            ('add set', exerciseId),
            const [],
            () => AppButton.quiet(
              small: true,
              prefix: FLucideIcons.plus,
              label: 'Add set',
              onPress: () {
                _closeRow();
                _addSet(exerciseId);
              },
            ),
          ),
        ),
      ],
    ];
  }

  /// The least room a set's row takes, and what is over the first one.
  static const double _rowHeight = 52;
  static const double _overRows = 280;

  /// The frame the row at [place] on the page is built in as the page opens:
  /// a few in the first, off the screen, what can be in view in the second,
  /// then the rest.
  static int _frameOf(int place, int inView) => place < 5
      ? 0
      : place <= inView
      ? 1
      : 2;

  Widget _setRow(BuildContext context, int index) {
    final rowId = _rowIds[index];
    final set = _draft.sets[index];
    final saved = savedSetOf(_saved, set);
    final edited = saved != null && set.differsFrom(saved);
    final label = _labelOf(index);
    final open = rowId == _openId;
    final isRecord = _isRecord(index);
    final look = (
      set,
      isRecord,
      saved,
      label,
      weightUnitOf(context),
      effortScaleOf(context),
      _entry,
    );
    final folded = _folded[rowId];
    if (!open && folded != null && folded.$1 == look) return folded.$2;
    final tag = set.isNew ? 'New' : (edited ? 'Edited' : null);
    final was = edited ? _wasLine(context, saved, set) : null;
    final row = AnimatedReveal(
      // A set added here grows in; the others are there from the start.
      appear: set.isNew,
      child: SwipeToDelete(
        canDelete: true,
        onDelete: () => _removeSet(rowId),
        surface: context.theme.colors.background,
        padding: const EdgeInsets.only(bottom: 6),
        // Opening one row and folding another is one motion: the frame,
        // the badge, the tag and the "Was" line move from one look to the
        // other, the values give way to the set's name, and the steppers
        // and the rating grow in under them.
        child: RowMotion(
          open: open,
          onOpening: _followOpening,
          builder: (context, motion) {
            if (open) _openRowContext = context;
            return _setRowView(
              context,
              rowId,
              set,
              label,
              tag,
              was,
              isRecord: isRecord,
              open: open,
              motion: motion,
            );
          },
        ),
      ),
    );
    if (open) {
      _folded.remove(rowId);
    } else {
      _folded[rowId] = (look, row);
    }
    return row;
  }

  /// "Was 80 kg × 8, RPE 8.5": the saved set, its values struck through.
  Widget _wasLine(BuildContext context, WorkoutSet saved, SetDraft set) {
    final theme = context.theme;
    final rpe = saved.rpe;
    final type = saved.isWarmup == set.warmup
        ? ''
        : (saved.isWarmup ? ', a warm-up' : ', a working set');
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          const TextSpan(text: 'Was '),
          TextSpan(
            text: setLabel(
              context,
              saved.weight,
              saved.reps,
              timed: _isTimed(saved.exerciseId),
            ),
            style: const TextStyle(decoration: TextDecoration.lineThrough),
          ),
          if (rpe != null)
            TextSpan(text: ', ${effortLabel(effortScaleOf(context), rpe)}'),
          TextSpan(text: type),
          if (saved.setNote != set.note)
            TextSpan(text: ', ${_noteWords(saved.setNote, set.note)}'),
          if (saved.machineId != set.machineId)
            TextSpan(
              text: ', ${_onMachine(saved.exerciseId, saved.machineId)}',
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.typography.body.xs.copyWith(
        color: theme.colors.mutedForeground,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _badge(String label, bool warmup, int rowId) => Semantics(
    // Its own button: merged into the row, its tap takes the place of the
    // row's, and a screen reader cannot open the set.
    container: true,
    button: true,
    label: warmup
        ? 'Warm-up set, tap for a working set'
        : 'Set $label, tap for a warm-up',
    onTap: () => _toggleWarmup(rowId),
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggleWarmup(rowId),
      child: SizedBox.square(
        dimension: AppIcon.sizeOf(context, 32),
        child: Center(
          child: SetBadge(label: label, warmup: warmup),
        ),
      ),
    ),
  );

  /// [child] at [factor] of its width, clipped and faded with it.
  Widget _fold(double factor, Widget child) {
    if (factor <= 0) return const SizedBox.shrink();
    if (factor >= 1) return child;
    return ClipRect(
      child: Align(
        alignment: AlignmentDirectional.centerStart,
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

  /// A set's row, [motion] of the way between its folded look (badge, the
  /// values on one line, tag, rating) and its open one (outlined in ink,
  /// the set's name in the values' place, steppers and the rating strip
  /// under it). The badge, the tag and the "Was" line are shared and glide
  /// to their places.
  Widget _setRowView(
    BuildContext context,
    int rowId,
    SetDraft set,
    String label,
    String? tag,
    Widget? was, {
    required bool isRecord,
    required bool open,
    required RowMotionValues motion,
  }) {
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    const tabular = [FontFeature.tabularFigures()];
    final number = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: tabular,
    );
    final quiet = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
      fontFeatures: tabular,
    );
    final unit = weightUnitOf(context).symbol;
    final timed = _isTimed(set.exerciseId);
    final rpe = set.rpe;
    final t = motion.open;
    // The open look's own parts are there while it is open or on its way.
    final shown = open || t > 0;

    final text = Text.rich(
      TextSpan(
        children: <InlineSpan>[
          if (timed) ...[
            TextSpan(text: formatDuration(set.reps), style: number),
            if (set.weight != 0)
              TextSpan(
                text: '   ${addedWeightLabel(context, set.weight)}',
                style: quiet,
              ),
          ] else if (set.weight == 0) ...[
            TextSpan(text: formatReps(set.reps), style: number),
            TextSpan(text: set.reps == 1 ? ' rep' : ' reps', style: quiet),
          ] else ...[
            TextSpan(text: _displayWeight(set.weight), style: number),
            TextSpan(text: ' $unit × ', style: quiet),
            TextSpan(text: formatReps(set.reps), style: number),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final values = !isRecord
        ? text
        : Row(
            children: <Widget>[
              Flexible(child: text),
              const SizedBox(width: 8),
              const RecordMark(),
            ],
          );
    final name = Text(
      set.warmup ? 'Warm-up' : 'Set $label',
      maxLines: 1,
      style: theme.typography.body.xs.copyWith(fontWeight: FontWeight.w700),
    );
    final header = Row(
      children: <Widget>[
        _badge(label, set.warmup, rowId),
        const SizedBox(width: 6),
        Expanded(
          // Open, the set's name closes it again.
          child: Semantics(
            button: open,
            hint: open ? 'Closes the set' : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open ? _closeRow : null,
              child: SizedBox(
                height: math.max(
                  32,
                  MediaQuery.textScalerOf(context).scale(22),
                ),
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: <Widget>[
                    if (motion.foldedParts > 0)
                      _leaving(
                        open,
                        Opacity(opacity: motion.foldedParts, child: values),
                      ),
                    if (shown)
                      _leaving(
                        !open,
                        Opacity(opacity: motion.openParts, child: name),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (tag != null) ...[const SizedBox(width: 8), DraftTag(tag)],
        if (rpe != null)
          _fold(
            1 - t,
            _leaving(
              open,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const SizedBox(width: 8),
                  Text(effortLabel(effortScaleOf(context), rpe), style: quiet),
                ],
              ),
            ),
          ),
      ],
    );

    final controls = !shown
        ? null
        : _leaving(
            !open,
            ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: t,
                // Fades with the room it takes, so that room never opens
                // empty.
                child: Opacity(
                  opacity: ((t - 0.3) / 0.7).clamp(0.0, 1.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SizedBox(height: 6),
                      if (timed)
                        _holdControls(context, set, live: open)
                      else
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: _withError(
                                  context,
                                  _stepperGroup(
                                    context,
                                    _Field.weight,
                                    unit,
                                    live: open,
                                    set: set,
                                  ),
                                  open ? _weightError : null,
                                ),
                              ),
                              SizedBox(
                                width: 18,
                                height: 22 + _valueHeight(context),
                                child: Center(
                                  child: Text(
                                    '×',
                                    style: theme.typography.body.xs.copyWith(
                                      color: colors.mutedForeground,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _withError(
                                  context,
                                  _stepperGroup(
                                    context,
                                    _Field.reps,
                                    'reps',
                                    live: open,
                                    set: set,
                                  ),
                                  open ? _repsError : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 4),
                        child: EffortStrip(
                          scale: effortScaleOf(context),
                          rpe: set.rpe,
                          who: label == 'W' ? 'warm-up' : 'set $label',
                          live: false,
                          onRate: (rpe) => _rate(rowId, rpe),
                          onMore: () => _pickEffort(rowId, label),
                        ),
                      ),
                      SetNoteLine(
                        note: set.note,
                        who: label == 'W' ? 'warm-up' : 'set $label',
                        onTap: () => _editNote(rowId, label),
                        padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

    final frame = Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: EdgeInsets.fromLTRB(
        6,
        _lerp(6, 4, t),
        _lerp(12, 10, t),
        _lerp(6, 10, t),
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(_lerp(12, 14, t)),
        border: Border.all(
          color: Color.lerp(
            tag == null ? colors.border : accents.draftLine,
            colors.foreground,
            t,
          )!,
          width: _lerp(1, 2, t),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          ?controls,
          if (set.note != null && t < 1)
            _leaving(
              open,
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: 1 - t,
                  child: Opacity(
                    opacity: motion.foldedParts,
                    child: SetNoteLine(
                      note: set.note,
                      padding: const EdgeInsetsDirectional.only(
                        start: 38,
                        bottom: 4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (was != null)
            // Under the values when folded, under the rating when open.
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                _lerp(38, 4, t),
                _lerp(0, 8, t),
                0,
                _lerp(2, 0, t),
              ),
              child: was,
            ),
        ],
      ),
    );
    // Folded, the whole row opens it.
    return Semantics(
      button: !open,
      hint: open ? null : 'Opens the set to edit it',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: open ? null : () => _openRow(rowId),
        child: frame,
      ),
    );
  }

  /// What edits a timed set: its time as a big number between its steppers,
  /// and the weight added to it. The fields are in the open row ([live])
  /// only; one folding away shows its values as text.
  Widget _holdControls(
    BuildContext context,
    SetDraft set, {
    required bool live,
  }) {
    final colors = context.theme.colors;
    final quiet = context.theme.typography.body.xs.copyWith(
      fontWeight: FontWeight.w600,
    );
    final error = live ? _repsError ?? _weightError : null;
    void onChanged() {
      setState(() {
        _weightError = null;
        _repsError = null;
      });
      _overlay?.markNeedsBuild();
    }

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            HoldStepButton(
              direction: -1,
              onStep: (steps) => _pressStep(_Field.reps, steps),
            ),
            Expanded(
              child: SizedBox(
                height: 66,
                child: Center(
                  child: live
                      ? HoldTimeField(
                          fieldKey: _repsFieldKey,
                          controller: _reps,
                          focusNode: _repsFocus,
                          hint: _noTime,
                          size: 54,
                          accent: colors.foreground,
                          onChanged: onChanged,
                        )
                      : Text(
                          formatDuration(set.reps),
                          maxLines: 1,
                          style: holdNumberStyle(context, 54),
                        ),
                ),
              ),
            ),
            HoldStepButton(
              direction: 1,
              onStep: (steps) => _pressStep(_Field.reps, steps),
            ),
          ],
        ),
        if (error != null)
          Text(error, style: quiet.copyWith(color: colors.error)),
        const SizedBox(height: 4),
        SizedBox(
          height: 36,
          child: live
              ? AddedWeightField(
                  fieldKey: _weightFieldKey,
                  controller: _weight,
                  focusNode: _weightFocus,
                  accent: colors.foreground,
                  onChanged: onChanged,
                )
              : Center(
                  child: Text(
                    set.weight == 0
                        ? 'Add weight'
                        : addedWeightLabel(context, set.weight),
                    style: quiet,
                  ),
                ),
        ),
      ],
    );
  }

  /// An emptied time.
  static final _noTime = ValueNotifier(formatDuration(0));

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

  /// [field]'s box: the field itself in the open row ([live]), its value
  /// as text in a row folding away, so the one field never shows twice.
  Widget _stepperGroup(
    BuildContext context,
    _Field field,
    String caption, {
    required bool live,
    required SetDraft set,
  }) {
    final theme = context.theme;
    final error = !live
        ? null
        : field == _Field.weight
        ? _weightError
        : _repsError;
    final focused = live && _focusOf(field).hasFocus;
    // With the steppers in the keypad the box is the number alone.
    final bare = _entry.usesKeypad;
    final value = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: _valueHeight(context),
          child: live
              ? _valueField(context, field)
              : Center(
                  child: Text(
                    field == _Field.weight
                        ? _displayWeight(set.weight)
                        : formatReps(set.reps),
                    maxLines: 1,
                    style: _valueStyle(context),
                  ),
                ),
        ),
        Text(
          caption,
          maxLines: 1,
          style: theme.typography.body.xs3.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.2,
          ),
        ),
      ],
    );
    final group = Container(
      padding: bare ? const EdgeInsets.all(3) : null,
      decoration: BoxDecoration(
        color: theme.colors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: error != null
              ? theme.colors.error
              : focused
              ? theme.colors.foreground
              : theme.colors.border,
        ),
      ),
      child: bare
          ? value
          : StepRow(
              what: field == _Field.weight ? 'weight' : 'reps',
              onStep: (direction) => _pressStep(field, direction),
              child: value,
            ),
    );
    if (!bare || !live) return group;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusOf(field).requestFocus(),
      child: group,
    );
  }

  /// As tall as a value at this text size, or it covers what is under it.
  double _valueHeight(BuildContext context) =>
      math.max(30, MediaQuery.textScalerOf(context).scale(20) * 1.15 + 7);

  TextStyle _valueStyle(BuildContext context) =>
      context.theme.typography.body.xl.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.15,
        color: context.theme.colors.foreground,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  Widget _valueField(BuildContext context, _Field field) {
    final theme = context.theme;
    final isWeight = field == _Field.weight;
    final controller = _controllerOf(field);
    final style = _valueStyle(context);
    final entry = _entry;
    final keypad = entry.usesKeypad;
    return FieldRoom(
      keypad: keypad
          ? NumberKeypad.heightOf(entry, screen: MediaQuery.heightOf(context))
          : null,
      focusNode: _focusOf(field),
      builder: (scrollPadding) => TextField(
        key: isWeight ? _weightFieldKey : _repsFieldKey,
        controller: controller,
        focusNode: _focusOf(field),
        keyboardType: keypad
            ? TextInputType.none
            : TextInputType.numberWithOptions(decimal: true, signed: isWeight),
        inputFormatters: [DecimalInputFormatter(allowNegative: isWeight)],
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        style: style,
        cursorColor: theme.colors.foreground,
        showCursor: true,
        // The rows sit inside the swipe-to-delete wrapper: no selection
        // handles, so a horizontal swipe never drags a selection instead.
        enableInteractiveSelection: false,
        textInputAction: isWeight ? TextInputAction.next : TextInputAction.done,
        onSubmitted: (_) => isWeight ? _repsFocus.requestFocus() : _unfocus(),
        onChanged: (_) {
          setState(() {
            if (isWeight) {
              _weightError = null;
            } else {
              _repsError = null;
            }
          });
          _overlay?.markNeedsBuild();
        },
        scrollPadding: scrollPadding,
        decoration: const InputDecoration.collapsed(hintText: ''),
      ),
    );
  }
}

/// The unsaved edits: how many, Undo for the last one, and Discard or Save,
/// in the unsaved accent.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    super.key,
    required this.count,
    required this.busy,
    required this.last,
    required this.onUndo,
    required this.onDiscard,
    required this.onSave,
  });

  final int count;
  final bool busy;

  /// The edit [onUndo] takes back; null while there is none.
  final String? last;
  final VoidCallback onUndo;
  final VoidCallback onDiscard;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final accents = TrackerAccents.of(context);
    final narrow = isNarrowForUndo(context);
    return PinnedTextScale(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: accents.draftSoft,
          border: Border(top: BorderSide(color: accents.draftLine)),
        ),
        child: MaxWidth(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: DraftBarRow(
              summary: DraftSummary(
                count: count,
                last: last,
                color: accents.draftInk,
                noun: narrow && last != null && !isTightOf(context)
                    ? 'change'
                    : 'unsaved change',
              ),
              actions: <Widget>[
                UndoReveal(
                  shown: last != null,
                  button: narrow
                      ? AppIconButton(
                          icon: FLucideIcons.undo2,
                          tooltip: 'Undo',
                          size: .sm,
                          onPress: busy ? null : onUndo,
                        )
                      : AppButton.secondary(
                          small: true,
                          label: 'Undo',
                          onPress: busy ? null : onUndo,
                        ),
                ),
                DestructiveButton.quiet(
                  label: 'Discard',
                  size: .sm,
                  mainAxisSize: .min,
                  onPress: busy ? null : onDiscard,
                ),
                const SizedBox(width: 6),
                AppButton(
                  small: true,
                  label: 'Save',
                  onPress: busy ? null : onSave,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renames the workout: one field, Save keeps it.
class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.initial});

  final String initial;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final error = requiredText(_name.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_name.text.trim());
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    title: 'Name',
    description: 'What the workout is called in History',
    onAction: _save,
    child: FTextField(
      control: FTextFieldControl.managed(
        controller: _name,
        onChange: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
      inputFormatters: [TextLimitFormatter(maxNameLength)],
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      error: _error == null ? null : Text(_error!),
      onSubmit: (_) => _save(),
    ),
  );
}

/// Moves a start or end time: a date and time picker, checked by [check]
/// before Save keeps it.
class _TimeSheet extends StatefulWidget {
  const _TimeSheet({
    required this.title,
    required this.initial,
    required this.check,
  });

  final String title;
  final DateTime initial;

  /// Why a picked time cannot be kept, or null when it can.
  final String? Function(DateTime time) check;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late DateTime _picked = widget.initial;
  String? _error;

  void _save() {
    final error = widget.check(_picked);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_picked);
  }

  /// A day of the wheel, without its year: "Today", "Mon 9 Nov".
  static String _dayOf(DateTime date, DateTimeFormat format) {
    final now = DateTime.now();
    return calendarDaysBetween(date, now) == 0
        ? 'Today'
        : shortDateLabel(date, format, now: date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final format = dateFormatOf(context);
    return EditSheet(
      title: widget.title,
      onAction: _save,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 200,
            // The wheels do not grow, so their text stops where a day and
            // its time still fit side by side.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: DateFormatLocale(
                format: format,
                child: FDateTimePicker(
                  hour24: format.hour24,
                  // The day's column is half the wheel whatever it says: a
                  // day too long for it shrinks instead of losing its number.
                  dateBuilder: (_, date, _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_dayOf(date, format)),
                  ),
                  control: .managed(
                    initial: widget.initial,
                    onChange: (value) => setState(() {
                      _picked = value;
                      _error = null;
                    }),
                  ),
                ),
              ),
            ),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Machines learn from the change. Best-effort and in the background: the
/// workout is already saved, so neither a failure nor the wait may hold the
/// page.
Future<void> _refreshGymFactors(TrackerRepository repo) async {
  try {
    await refreshGymFactors(repo);
  } catch (error, stackTrace) {
    AppLog.error('history-gym-factors', error, stackTrace);
  }
}
