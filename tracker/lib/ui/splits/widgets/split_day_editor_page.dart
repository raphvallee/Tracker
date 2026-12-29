import 'dart:async';
import 'dart:math' as math;

import 'package:tracker/domain/models/plan_limits.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/split_diff.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/draft_undo.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/rest_sheet.dart';
import 'package:tracker/ui/core/ui/slide_scope.dart';
import 'package:tracker/ui/core/ui/superset_frame.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/exercises/widgets/variant_sheet.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/widgets/rest_time.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

import 'draft_marks.dart';
import 'review_changes_sheet.dart';
import 'set_grid.dart';
import 'set_target_sheet.dart';

/// One day of a split: its name, its exercises in order and each planned
/// set's rep target. Edits land in the split's draft at once.
class SplitDayEditorPage extends StatefulWidget {
  const SplitDayEditorPage({
    super.key,
    required this.splitId,
    required this.dayIndex,
  });

  final int splitId;

  /// Position of the day in the split's draft.
  final int dayIndex;

  /// How many frames it builds itself in before it slides in ([pushTo]).
  static const offScreen = 3;

  @override
  State<SplitDayEditorPage> createState() => _SplitDayEditorPageState();
}

class _SplitDayEditorPageState extends State<SplitDayEditorPage> {
  /// The room the save bar takes at the bottom of the page.
  static const _saveBarRoom = 76.0;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  WorkoutSplit? _saved;
  Map<int, String> _names = const {};

  /// Exercises held for a time: their set targets are seconds.
  Set<int> _timed = const {};

  /// The exercises that come in variants, by id, and what those are called.
  Map<int, Exercise> _varied = const {};
  Map<(int, int), String> _variants = const {};
  final _title = TextEditingController();
  final _description = TextEditingController();
  bool _titleFocused = false;
  bool _descriptionFocused = false;
  bool _didLoad = false;
  bool _closing = false;

  /// The draft is being written: edits made now would be lost with it.
  bool _saving = false;

  /// The day has been on screen: rows that show up from now on (a removed
  /// exercise's) grow in instead of being there.
  bool _shown = false;

  /// Which frame of its opening the page is in; null once it is whole. It
  /// builds its title bar in the first one, its fields in the next two, the
  /// first card in two more, then a card in each: most are under the bottom of
  /// the screen, and the others in before half the page is.
  int? _opening;

  /// Whether the last frame had all of the day's cards.
  bool _allBuilt = false;

  /// The page builds again with every edit, most of which change one card.
  final _kept = KeptParts();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    if (OpeningFrames.isFirst(context)) _opening = 0;
    _subscriptions
      ..add(
        repo.splits.watchChanges().listen((_) {
          if (mounted) setState(() => _readSplit(repo));
        }),
      )
      ..add(
        repo.exercises.watchChanges().listen((_) {
          if (mounted) setState(() => _readExercises(repo));
        }),
      );
    // At once, so the day is there as its page slides in.
    _readSplit(repo);
    _readExercises(repo);
    _syncFields();
  }

  /// Leaves with what it shows once the split is gone.
  void _readSplit(TrackerRepository repo) {
    WorkoutSplit? saved;
    for (final split in repo.splits.getAllSync()) {
      if (split.id == widget.splitId) saved = split;
    }
    saved == null ? _close() : _saved = saved;
  }

  void _readExercises(TrackerRepository repo) {
    final exercises = repo.exercises.getAllSync();
    _names = {for (final exercise in exercises) exercise.id: exercise.title};
    _timed = {
      for (final exercise in exercises)
        if (exercise.timed) exercise.id,
    };
    _varied = {
      for (final exercise in exercises)
        if (exercise.variants.isNotEmpty && convertsAcrossGyms(exercise))
          exercise.id: exercise,
    };
    _variants = variantNamesOf(_varied.values);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  SplitDraft? get _draft {
    final saved = _saved;
    if (saved == null) return null;
    return context.read<SplitDraftsCubit>().draftOf(
      saved,
      fallback: defaultSetTargetOf(context),
    );
  }

  /// The day as it is now, for what is pressed on the page.
  DayDraft? get _day => _draft?.days.elementAtOrNull(widget.dayIndex);

  /// Shows the draft's name and description, unless they are being typed or
  /// [always].
  void _syncFields({bool always = false}) {
    final draft = _draft;
    if (draft == null || widget.dayIndex >= draft.days.length) return;
    final day = draft.days[widget.dayIndex];
    void show(TextEditingController field, String text) {
      if (field.text == text) return;
      field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }

    if (always || !_titleFocused) show(_title, day.title);
    if (always || !_descriptionFocused) show(_description, day.description);
  }

  /// A field left focused shows what was undone in it too: its next letter
  /// would otherwise bring all of it back.
  void _undo() {
    SwipeToDelete.settle();
    context.read<SplitDraftsCubit>().undoDay(widget.splitId, widget.dayIndex);
    _syncFields(always: true);
  }

  void _edit(
    SplitDraft Function(SplitDraft draft) change, {
    required SplitEditNote note,
  }) {
    final saved = _saved;
    if (saved == null || _saving) {
      // A card may already show the edit (a set dropped in the bin): the
      // build that ends the save puts it back.
      _kept.clear();
      return;
    }
    context.read<SplitDraftsCubit>().edit(
      saved,
      change,
      fallback: defaultSetTargetOf(context),
      note: note,
    );
  }

  /// Typing in a field, undone in one go; [what] it did. A field also tells
  /// when only its caret moved, which edits nothing.
  void _type(String what, DayDraft Function(DayDraft day) change) {
    final day = _day;
    if (day == null || change(day) == day) return;
    _edit(
      (draft) => draft.updateDay(widget.dayIndex, change),
      note: SplitEditNote(
        what,
        day.title.trim(),
        day: widget.dayIndex,
        typed: true,
      ),
    );
  }

  /// Changes the day; the save bar then says [what] happened to the row
  /// called [name] and offers to undo it.
  void _editDay(
    String what,
    String name,
    DayDraft Function(DayDraft day) change,
  ) => _edit(
    (draft) => draft.updateDay(widget.dayIndex, change),
    note: SplitEditNote(what, name, day: widget.dayIndex),
  );

  /// [_editDay] for [item], at [index] in the day.
  void _editExercise(
    String what,
    ExerciseDraft item,
    int index,
    ExerciseDraft Function(ExerciseDraft item) change,
  ) => _editDay(
    what,
    item.nameWith(_nameOf),
    (day) => day.updateExercise(_placeOf(day, item, index), change),
  );

  /// Where [item] is in [day], last seen at [index]: while its sheet was open,
  /// one above it may have slid out, or it may have landed elsewhere. -1 once
  /// it is gone itself.
  static int _placeOf(DayDraft day, ExerciseDraft item, int index) {
    // The row itself, while nothing changed it: two new ones can be the same
    // exercise.
    final same = day.exercises.indexWhere((row) => identical(row, item));
    if (same >= 0) return same;
    bool isIt(ExerciseDraft? row) =>
        row?.origin == item.origin &&
        row?.exerciseId == item.exerciseId &&
        row?.pattern == item.pattern;
    return isIt(day.exercises.elementAtOrNull(index))
        ? index
        : day.exercises.indexWhere(isIt);
  }

  /// Asks which variant [item], at [index] in the day, is done on.
  Future<void> _pickVariant(int index, ExerciseDraft item) async {
    final exercise = _varied[item.exerciseId];
    if (exercise == null) return;
    final options = [
      const VariantOption(
        variantId: null,
        title: anyVariantName,
        detail: 'Opens on the one you last used at that gym',
      ),
      ...await variantsWithLastTime(context, exercise),
    ];
    if (!mounted) return;
    final picked = await showVariantSheet(
      context,
      exercise: exercise,
      options: options,
      selected: options.firstWhere(
        (option) =>
            option.variantId == variantById(exercise, item.variantId)?.id,
      ),
    );
    if (picked == null || !mounted) return;
    // A new one is not in what was last read.
    if (RepositoryScope.maybeOf(context) case final repo?) {
      _readExercises(repo);
    }
    if (picked.variantId == item.variantId) return;
    _editExercise(
      'Variant changed',
      item,
      index,
      (item) => item.onVariant(picked.variantId),
    );
  }

  String _nameOf(int id) => _names[id] ?? unknownExerciseName;

  /// Says why nothing more can be added.
  void _full(String what) =>
      showFailureToast(context, what, duration: const Duration(seconds: 5));

  bool _dayIsFull() {
    if (!(_day?.isFull ?? false)) return false;
    _full('A day holds at most $maxDayRows exercises.');
    return true;
  }

  Future<void> _addExercise() async {
    if (_dayIsFull()) return;
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise == null || !mounted) return;
    // A timed exercise starts on half a minute held.
    final targets = exercise.timed
        ? const [timedSetTarget]
        : [defaultSetTargetOf(context)];
    _editDay(
      'Exercise added',
      exercise.title,
      (day) => day.addExercise(exercise.id, targets),
    );
  }

  /// Adds the ticked movements, each with three sets of the default target.
  Future<void> _addMovements() async {
    if (_dayIsFull()) return;
    final target = defaultSetTargetOf(context);
    final patterns = await pushTo<List<MovementPattern>>(
      context,
      MovementPickerPage(
        title: 'Add movements',
        actionLabel: (count) => switch (count) {
          0 => 'Add movements',
          1 => 'Add 1 movement',
          _ => 'Add $count movements',
        },
        note: '3 sets of ${target.description} each',
      ),
    );
    if (patterns == null || !mounted) return;
    final day = _day;
    if (day == null) return;
    final added = day.fitting(patterns);
    if (added.length < patterns.length) {
      _full('A day holds at most $maxDayRows exercises.');
    }
    if (added.isEmpty) return;
    _editDay(
      added.length == 1 ? 'Movement added' : 'Movements added',
      added.map((pattern) => pattern.label).join(', '),
      (day) => day.addMovements(added, [target, target, target]),
    );
  }

  /// What a row is in the words of an undo: "Movement removed".
  static String _kind(ExerciseDraft item) =>
      item.pattern == null ? 'Exercise' : 'Movement';

  void _removeExercise(ExerciseDraft item, int index) {
    // Its row slid out. When one just like it takes its place, only building
    // puts the row back in.
    _kept.drop(('exercise', index));
    _editDay(
      '${_kind(item)} removed',
      item.nameWith(_nameOf),
      (day) => day.removeExercise(index),
    );
  }

  Future<void> _editSet(int exercise, int set) async {
    final day = _day;
    if (day == null || exercise >= day.exercises.length) return;
    final item = day.exercises[exercise];
    final saved = _savedTarget(day, exercise, set);
    final timed = _timed.contains(item.exerciseId);
    final result = await showSetTargetSheet(
      context,
      title: '${item.nameWith(_nameOf)}, ${setNameAt(item.sets, set)}',
      subtitle: saved == null
          ? '${day.title}. A new set.'
          : '${day.title}. Saved as ${saved.describe(timed: timed)}.',
      sets: item.sets,
      index: set,
      timed: timed,
    );
    if (result == null || !mounted) return;
    if (result.delete) {
      _editExercise(
        'Set deleted',
        item,
        exercise,
        (item) => item.removeSet(set),
      );
      return;
    }
    _editExercise(
      result.applyToAll ? 'Sets changed' : 'Set changed',
      item,
      exercise,
      (item) {
        final target = result.target!;
        final edited = item.withSet(set, target);
        return result.applyToAll ? edited.withTargetForType(target) : edited;
      },
    );
  }

  /// The target [set] had in the saved split, when it was there.
  SetTarget? _savedTarget(DayDraft day, int exercise, int set) {
    final saved = _saved;
    final dayOrigin = day.origin;
    final origin = day.exercises[exercise].origin;
    if (saved == null || dayOrigin == null || origin == null) return null;
    final base = context.read<SplitDraftsCubit>().baseOf(
      saved,
      fallback: defaultSetTargetOf(context),
    );
    if (dayOrigin >= base.days.length) return null;
    final sets = base.days[dayOrigin].exercises[origin].sets;
    return set < sets.length ? sets[set] : null;
  }

  /// Gives [exercise] its own rest, or puts it back on the default
  /// ([defaultRest], the rest from Settings). A superset rests as its first
  /// exercise does, so one that joins it never changes its rest.
  Future<void> _editRest(
    int exercise,
    int defaultRest, {
    bool superset = false,
  }) async {
    final day = _day;
    if (day == null || exercise >= day.exercises.length) return;
    final item = day.exercises[exercise];
    final saved = _savedRest(day, exercise);
    final choice = await showRestSheet(
      context,
      title: superset ? 'Superset, rest' : '${item.nameWith(_nameOf)}, rest',
      description: switch (saved) {
        null => '${day.title}. A new ${_kind(item).toLowerCase()}.',
        (seconds: final int seconds) =>
          '${day.title}. Saved as ${restLabel(seconds)}.',
        _ => '${day.title}. Saved with the default rest.',
      },
      initial: ownRest(item.restSeconds),
      defaultRest: defaultRest,
      actionLabel: 'Done',
    );
    if (choice == null || !mounted) return;
    _editExercise(
      'Rest changed',
      item,
      exercise,
      (item) => item.withRest(choice.seconds),
    );
  }

  /// The rest [exercise] had in the saved split (null seconds for the
  /// default), when it was there.
  ({int? seconds})? _savedRest(DayDraft day, int exercise) {
    final saved = _saved;
    final dayOrigin = day.origin;
    final origin = day.exercises[exercise].origin;
    if (saved == null || dayOrigin == null || origin == null) return null;
    final base = context.read<SplitDraftsCubit>().baseOf(
      saved,
      fallback: defaultSetTargetOf(context),
    );
    if (dayOrigin >= base.days.length) return null;
    final exercises = base.days[dayOrigin].exercises;
    if (origin >= exercises.length) return null;
    return (seconds: ownRest(exercises[origin].restSeconds));
  }

  /// [builder] with the default rest while the rest clock is a timer, null
  /// with the stopwatch (exercises then show no rest).
  Widget _withDefaultRest(Widget Function(int? defaultRest) builder) {
    if (SettingsCubit.maybeOf(context) == null) return builder(null);
    return BlocBuilder<SettingsCubit, SettingsState>(
      buildWhen: (a, b) =>
          a.restClock != b.restClock ||
          a.defaultRestSeconds != b.defaultRestSeconds,
      builder: (_, settings) => builder(timerDefaultRest(settings)),
    );
  }

  Future<void> _deleteDay() async {
    final day = _day;
    if (day == null) return;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Delete ${day.title.isEmpty ? 'this day' : day.title}?',
      message:
          'It leaves the split when you save your changes, and can be '
          'restored until then.',
      confirmLabel: 'Delete day',
      cancelLabel: 'Keep day',
      tone: ConfirmTone.destructive,
    );
    if (!confirmed || !mounted) return;
    _closing = true;
    _edit(
      (draft) => draft.removeDay(widget.dayIndex),
      note: SplitEditNote('Day deleted', day.title),
    );
    Navigator.of(context).maybePop();
  }

  /// Saves every unsaved change of the split, other days' included.
  Future<void> _save() async {
    SwipeToDelete.settle();
    ReorderList.settle();
    final draft = _draft;
    if (draft == null || _saving) return;
    final problem = draftProblem(draft);
    if (problem != null) {
      showFailureToast(context, problem, duration: const Duration(seconds: 5));
      return;
    }
    final drafts = context.read<SplitDraftsCubit>();
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await drafts.save(
        widget.splitId,
        onWritten: (saved) {
          if (mounted) setState(() => _saved = saved);
        },
      );
    } catch (error, stackTrace) {
      AppLog.error('split-save', error, stackTrace);
      if (mounted) {
        showFailureToast(
          context,
          'Could not save the changes. They are still here.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved == null) {
      return CustomScrollView(
        slivers: <Widget>[CustomAppBar(context, title: 'Day')],
      );
    }
    if (_opening case final frame?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _opening = _allBuilt ? null : frame + 1);
      });
    } else if (!_shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _shown = true);
    }
    return BlocConsumer<SplitDraftsCubit, SplitDraftsState>(
      listener: (context, _) => _syncFields(),
      builder: (context, state) {
        final drafts = context.read<SplitDraftsCubit>();
        final fallback = defaultSetTargetOf(context);
        final draft = drafts.draftOf(saved, fallback: fallback);
        if (widget.dayIndex >= draft.days.length) {
          _close();
          return const SizedBox.shrink();
        }
        final base = drafts.baseOf(saved, fallback: fallback);
        final diff = diffSplit(
          base,
          draft,
          nameOf: _nameOf,
          timed: _timed,
          variants: _variants,
        );
        final day = draft.days[widget.dayIndex];
        final page = Stack(
          children: <Widget>[
            CustomScrollView(
              slivers: <Widget>[
                _kept.part(
                  'title bar',
                  [day.title],
                  () => CustomAppBar(
                    context,
                    title: day.title.isEmpty ? 'Untitled day' : day.title,
                    trailing: _menu(),
                  ),
                ),
                if (_opening != 0)
                  SliverToBoxAdapter(
                    child: MaxWidth(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _withDefaultRest(
                              (defaultRest) => _content(
                                context,
                                day,
                                base,
                                diff,
                                defaultRest,
                              ),
                            ),
                            // Room to scroll clear of the save bar, opening
                            // and closing with it.
                            AnimatedReveal(
                              fade: false,
                              child: diff.isEmpty
                                  ? null
                                  : const SizedBox(height: _saveBarRoom),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const KeyboardRoom(),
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
                child: diff.isEmpty
                    ? null
                    : _SaveBar(
                        count: diff.count,
                        last: state.entries[saved.id]
                            ?.lastEditOf(widget.dayIndex)
                            ?.label,
                        onUndo: _undo,
                        onSave: _save,
                      ),
              ),
            ),
          ],
        );
        return AbsorbPointer(absorbing: _saving, child: page);
      },
    );
  }

  Widget _menu() => AppMenu(
    tooltip: 'Day options',
    actions: [MenuAction.destructive(label: 'Delete day', onPress: _deleteDay)],
  );

  Widget _content(
    BuildContext context,
    DayDraft day,
    SplitDraft base,
    SplitDiff diff,
    int? defaultRest,
  ) {
    final theme = context.theme;
    final baseDay = day.origin != null && day.origin! < base.days.length
        ? base.days[day.origin!]
        : null;
    final removed = diff.removedExercises[widget.dayIndex] ?? const <int>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _kept.part(
          'fields',
          [day.title.trim().isEmpty],
          () => RepaintBoundary(
            child: _fields(named: day.title.trim().isNotEmpty),
          ),
        ),
        if (day.exercises.isEmpty && removed.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Nothing planned yet. Add a movement to choose its exercise at '
              'each workout, or an exercise to always do the same one.',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
        _exercises(context, day, diff, defaultRest),
        if (baseDay != null && _opening == null)
          for (final origin in removed)
            // Grows in as its exercise goes, instead of popping in below.
            AnimatedReveal(
              key: ValueKey('removed-exercise-$origin'),
              appear: _shown,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RemovedRow(
                  what: 'removed',
                  boxed: true,
                  label: baseDay.exercises[origin].nameWith(_nameOf),
                  onRestore: () {
                    if (_dayIsFull()) return;
                    final gone = baseDay.exercises[origin];
                    final name = gone.nameWith(_nameOf);
                    _editDay(
                      '${_kind(gone)} restored',
                      name,
                      (day) => day.restoreExercise(baseDay, origin),
                    );
                  },
                ),
              ),
            ),
      ],
    );
  }

  /// The day's name and description, and what adds a row to it.
  Widget _fields({required bool named}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => _titleFocused = focused,
        child: FTextField(
          control: FTextFieldControl.managed(
            controller: _title,
            onChange: (value) =>
                _type('Day renamed', (day) => day.copyWith(title: value.text)),
          ),
          label: const Text('Day name'),
          inputFormatters: [TextLimitFormatter(maxNameLength)],
          error: named ? null : const Text('Name the day to save it'),
        ),
      ),
      const SizedBox(height: 12),
      LaterFrame(
        frames: 1,
        height: 66,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => _descriptionFocused = focused,
          child: FTextField(
            control: FTextFieldControl.managed(
              controller: _description,
              onChange: (value) => _type(
                'Description changed',
                (day) => day.copyWith(description: value.text),
              ),
            ),
            label: const Text('Description (optional)'),
            inputFormatters: [TextLimitFormatter(maxDescriptionLength)],
            minLines: 1,
            maxLines: null,
            keyboardType: TextInputType.multiline,
          ),
        ),
      ),
      const SizedBox(height: 20),
      Row(
        children: <Widget>[
          Expanded(
            child: FButton(
              variant: .outline,
              size: .sm,
              onPress: _addMovements,
              prefix: const Icon(FLucideIcons.plus),
              child: const Text('Movement'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FButton(
              variant: .outline,
              size: .sm,
              onPress: _addExercise,
              prefix: const Icon(FLucideIcons.plus),
              child: const Text('Exercise'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
    ],
  );

  /// The day's exercises and supersets, each a card that moves as one.
  Widget _exercises(
    BuildContext context,
    DayDraft day,
    SplitDiff diff,
    int? defaultRest,
  ) {
    final runs = day.exercises.runs;
    final ids = _identities(day.exercises);
    final frame = _opening;
    final cards = switch (frame) {
      null => runs.length,
      < 3 => 0,
      _ => math.max(1, frame - 3),
    };
    _allBuilt = cards >= runs.length;
    String nameOf(int k) => day.exercises[k].nameWith(_nameOf);
    return SlideScope(
      arrangement: [
        for (final run in runs) ids.sublist(run.start, run.end).join('+'),
      ].join('|'),
      child: ReorderList(
        // The save bar, docked over the page.
        bottomCover: diff.isEmpty ? 0 : _saveBarRoom,
        topRoom: SupersetFrame.labelRoom,
        cardRoom: (index) => EdgeInsets.only(
          top: runs[index].isSuperset ? SupersetFrame.labelRoom : 0,
          bottom: _cardGap,
        ),
        onReorderItem: (oldIndex, newIndex) {
          final run = runs[oldIndex];
          _editDay(
            run.isSuperset
                ? 'Superset moved'
                : '${_kind(day.exercises[run.start])} moved',
            run.isSuperset ? '' : nameOf(run.start),
            (day) => day.reorderRun(oldIndex, newIndex),
          );
        },
        children: <Widget>[
          for (final (index, run) in runs.indexed.take(cards))
            if (run.isSuperset)
              _SupersetBlock(
                key: ValueKey('superset-${ids[run.start]}'),
                index: index,
                isEdited: [
                  for (var k = run.start; k < run.end; k++)
                    diff.isNewExercise(widget.dayIndex, k) ||
                        diff.isChangedExercise(widget.dayIndex, k),
                ].contains(true),
                appear: _shown,
                rest: defaultRest == null
                    ? null
                    : _EdgeRest(
                        seconds:
                            ownRest(day.exercises[run.start].restSeconds) ??
                            defaultRest,
                        own:
                            ownRest(day.exercises[run.start].restSeconds) !=
                            null,
                        edited: diff.isChangedRest(widget.dayIndex, run.start),
                        onPress: () =>
                            _editRest(run.start, defaultRest, superset: true),
                      ),
                children: <Widget>[
                  for (var k = run.start; k < run.end; k++)
                    _card(context, day, k, ids[k], diff, runs, null),
                ],
              )
            else
              _card(
                context,
                day,
                run.start,
                ids[run.start],
                diff,
                runs,
                defaultRest,
                index: index,
              ),
        ],
      ),
    );
  }

  /// The exercise at [k], built again only when something it shows changed:
  /// in a card of its own at [index] in the list, or a part of its superset's
  /// card without one. It slides to where it goes as [id]. [defaultRest] is
  /// null to leave its rest out.
  ///
  /// Two swipes left remove it: the first only opens it on Delete. A finger
  /// on a set stays the set's.
  Widget _card(
    BuildContext context,
    DayDraft day,
    int k,
    Object id,
    SplitDiff diff,
    List<RowRun> runs,
    int? defaultRest, {
    int? index,
  }) {
    final exercise = day.exercises[k];
    final name = exercise.nameWith(_nameOf);
    final timed = _timed.contains(exercise.exerciseId);
    final isNew = diff.isNewExercise(widget.dayIndex, k);
    final isEdited = diff.isChangedExercise(widget.dayIndex, k);
    final restEdited = diff.isChangedRest(widget.dayIndex, k);
    final changedSets = [
      for (var set = 0; set < exercise.sets.length; set++)
        diff.isChangedSet(widget.dayIndex, k, set),
    ];
    final superset = _supersetMove(day, k, runs);
    final varied = _varied.containsKey(exercise.exerciseId);
    final variant = _variants[(exercise.exerciseId, exercise.variantId)];
    final surface = context.theme.colors.background;
    // Callbacks only hold what is listed here, and read the rest when they
    // are called.
    return _kept.part(
      ('exercise', k),
      [
        id,
        exercise,
        name,
        timed,
        isNew,
        isEdited,
        restEdited,
        defaultRest,
        index,
        superset,
        varied,
        variant,
        surface,
        ...changedSets,
      ],
      () {
        final plan = _ExercisePlan(
          index: k,
          name: name,
          exercise: exercise,
          timed: timed,
          isNew: isNew,
          isEdited: isEdited,
          changedSet: (set) => changedSets[set],
          defaultRest: defaultRest,
          restEdited: restEdited,
          // The first card is in before the page is seen, in two frames.
          setsLater: k == 0 && _opening != null,
          onRest: defaultRest == null ? null : () => _editRest(k, defaultRest),
          superset: superset == null
              ? null
              : _supersetAction(k, name, superset),
          variant: !varied
              ? null
              : _VariantBadge(
                  variant: variant,
                  onPress: () => _pickVariant(k, exercise),
                ),
          onSet: (set) => _editSet(k, set),
          onAddSet: () => exercise.isFull
              ? _full('An exercise holds at most $maxRowSets sets.')
              : _editExercise(
                  'Set added',
                  exercise,
                  k,
                  (item) => item.addSet(
                    timed ? timedSetTarget : defaultSetTargetOf(this.context),
                  ),
                ),
          onRemove: () => _removeExercise(exercise, k),
          onRemoveSet: (set) => _editExercise(
            'Set deleted',
            exercise,
            k,
            (item) => item.removeSet(set),
          ),
          onMoveSet: (from, to) => _editExercise(
            'Set moved',
            exercise,
            k,
            (item) => item.moveSet(from, to),
          ),
        );
        final card = SwipeToDelete(
          canDelete: true,
          action: 'Remove',
          onDelete: () => _removeExercise(exercise, k),
          surface: surface,
          // Over the grip of a card, a drag reorders instead.
          ignoreFromStart: index == null ? 0 : DragGrip.size,
          padding: EdgeInsets.only(bottom: index == null ? 0 : _cardGap),
          child: index == null
              ? Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 10),
                  child: plan,
                )
              : _ExerciseBlock(
                  index: index,
                  isEdited: isNew || isEdited,
                  child: plan,
                ),
        );
        return SlidePart(
          key: ValueKey(index == null ? id : 'exercise-$id'),
          id: id,
          // One card changes at a time.
          child: RepaintBoundary(child: card),
        );
      },
    );
  }

  /// What the menu of the exercise at [k] offers: a superset with the exercise
  /// after it, or before it for the last one (`other`; `first` is the upper of
  /// the two), and out of the one it is in (no `first`). Null for the only
  /// exercise of the day.
  ({int? first, String other})? _supersetMove(
    DayDraft day,
    int k,
    List<RowRun> runs,
  ) {
    final at = runs.indexWhere((run) => run.contains(k));
    if (runs[at].isSuperset) return (first: null, other: '');
    if (runs.length < 2) return null;
    final first = at + 1 < runs.length ? k : k - 1;
    final other = first == k ? k + 1 : k - 1;
    return (first: first, other: day.exercises[other].nameWith(_nameOf));
  }

  /// The menu's row for [move].
  MenuAction _supersetAction(
    int k,
    String name,
    ({int? first, String other}) move,
  ) => switch (move.first) {
    null => MenuAction(
      icon: FLucideIcons.unlink2,
      label: 'Take out of superset',
      onPress: () =>
          _editDay('Out of the superset', name, (day) => day.leaveSuperset(k)),
    ),
    final first => MenuAction(
      icon: FLucideIcons.link2,
      label: 'Superset with ${move.other}',
      onPress: () =>
          _editDay('Superset made', name, (day) => day.supersetWithNext(first)),
    ),
  };
}

/// A name for each of [exercises] that stays with it wherever it goes.
List<Object> _identities(List<ExerciseDraft> exercises) {
  final seen = <Object, int>{};
  return [
    for (final exercise in exercises)
      if ((exercise.origin, exercise.exerciseId, exercise.pattern)
          case final own)
        (own, seen[own] = (seen[own] ?? 0) + 1),
  ];
}

/// The room under each card.
const _cardGap = 8.0;

/// A card's outline: amber while it holds something unsaved.
Color _outline(BuildContext context, {required bool isEdited}) => isEdited
    ? TrackerAccents.of(context).draftLine
    : context.theme.colors.border;

/// The day's exercise in a card of its own, which its grip or a hold lifts.
class _ExerciseBlock extends StatelessWidget {
  const _ExerciseBlock({
    required this.index,
    required this.isEdited,
    required this.child,
  });

  /// The card's place in the list.
  final int index;
  final bool isEdited;
  final Widget child;

  @override
  Widget build(BuildContext context) => _Liftable(
    index: index,
    child: Container(
      padding: const EdgeInsets.fromLTRB(DragGrip.size, 4, 4, 10),
      decoration: BoxDecoration(
        color: context.theme.colors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _outline(context, isEdited: isEdited)),
      ),
      child: child,
    ),
  );
}

/// A superset: its exercises in one card, one under the other, lifted as
/// one.
class _SupersetBlock extends StatelessWidget {
  const _SupersetBlock({
    super.key,
    required this.index,
    required this.isEdited,
    required this.appear,
    required this.rest,
    required this.children,
  });

  /// The card's place in the list.
  final int index;
  final bool isEdited;
  final bool appear;
  final Widget? rest;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: _cardGap),
    child: _Liftable(
      index: index,
      top: SupersetFrame.labelRoom,
      child: SupersetFrame(
        outline: _outline(context, isEdited: isEdited),
        labelInset: _labelInset,
        end: rest,
        appear: appear,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(DragGrip.size, 0, 4, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final (i, child) in children.indexed) ...[
                if (i > 0)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(right: 8),
                    color: context.theme.colors.border,
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Where "Superset" starts on a card's edge: over the exercises' numbers.
const _labelInset = DragGrip.size - 6;

/// A card that a hold lifts, or its grip as soon as the finger moves.
class _Liftable extends StatelessWidget {
  const _Liftable({required this.index, this.top = 0, required this.child});

  final int index;

  /// Where the card itself starts in [child].
  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      // Held anywhere, the card lifts. A hold on one of several sets lifts
      // that set instead: it is the shorter hold of the two.
      HoldToReorder(index: index, child: child),
      // As tall as the card and beside the hold, not in it: the grip lifts
      // the card as soon as the finger moves.
      Positioned(
        left: 0,
        top: top,
        bottom: 0,
        child: DragGrip(index: index),
      ),
    ],
  );
}

/// An exercise in its card: its name, rest and menu over its planned sets.
class _ExercisePlan extends StatelessWidget {
  const _ExercisePlan({
    required this.index,
    required this.name,
    required this.exercise,
    required this.timed,
    required this.isNew,
    required this.isEdited,
    required this.changedSet,
    required this.defaultRest,
    required this.restEdited,
    required this.setsLater,
    required this.onRest,
    required this.superset,
    required this.variant,
    required this.onSet,
    required this.onAddSet,
    required this.onRemove,
    required this.onRemoveSet,
    required this.onMoveSet,
  });

  /// The exercise's place in the day.
  final int index;
  final String name;
  final ExerciseDraft exercise;

  /// Held for a time: its set targets are seconds.
  final bool timed;
  final bool isNew;
  final bool isEdited;
  final bool Function(int set) changedSet;

  /// The rest exercises follow unless they have their own; null while the
  /// rest clock is a stopwatch, which shows no rest.
  final int? defaultRest;

  /// The rest differs from the saved one.
  final bool restEdited;

  /// Whether its sets come a frame after the rest of it.
  final bool setsLater;
  final VoidCallback? onRest;

  /// Makes a superset of it, or takes it out of one.
  final MenuAction? superset;

  /// Which variant it is done on; null for one that has none.
  final _VariantBadge? variant;
  final void Function(int set) onSet;
  final VoidCallback onAddSet;
  final VoidCallback onRemove;

  /// Removes a set; an exercise keeps at least one.
  final void Function(int set) onRemoveSet;
  final void Function(int from, int to) onMoveSet;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (exercise.pattern case final pattern?)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: MovementFigure(pattern, size: 40),
              ),
            Expanded(
              child: _NameAndRest(
                number: exercise.pattern == null ? index + 1 : null,
                name: name,
                variant: variant,
                isNew: isNew,
                isEdited: isEdited,
                rest: switch ((defaultRest, onRest)) {
                  (final int fallback, final VoidCallback onPress) =>
                    _RestBadge(
                      seconds: ownRest(exercise.restSeconds) ?? fallback,
                      own: ownRest(exercise.restSeconds) != null,
                      edited: restEdited,
                      onPress: onPress,
                    ),
                  _ => null,
                },
              ),
            ),
            AppMenu(
              tooltip: 'Exercise options',
              // "Superset with Triceps Pushdown" on one line.
              maxWidth: 300,
              actions: [
                ?superset,
                MenuAction.destructive(
                  label: exercise.pattern == null
                      ? 'Remove exercise'
                      : 'Remove movement',
                  onPress: onRemove,
                ),
              ],
            ),
          ],
        ),
        Padding(
          // Right: the chips end where the menu's icon does.
          padding: const EdgeInsets.only(top: 4, right: SetGrid.endInset),
          child: LaterFrame(
            arriving: setsLater,
            frames: setsLater ? 1 : 0,
            height: SetGrid.tileHeight,
            child: SetGrid(
              sets: exercise.sets,
              timed: timed,
              changed: changedSet,
              onSet: onSet,
              onAdd: onAddSet,
              onRemove: onRemoveSet,
              onMove: onMoveSet,
            ),
          ),
        ),
      ],
    );
  }
}

/// The variant an exercise is done on, right of its name: grey while any will
/// do, in ink once one is asked for. The tag beside it says a change is not
/// saved. A tap changes it.
class _VariantBadge extends StatelessWidget {
  const _VariantBadge({
    required this.variant,
    required this.onPress,
    this.under = false,
  });

  /// Null for any.
  final String? variant;
  final VoidCallback onPress;

  /// Under the name, whose start its icon lines up with.
  final bool under;

  _VariantBadge underName() =>
      _VariantBadge(variant: variant, onPress: onPress, under: true);

  String get _label => variant ?? 'Any';

  static TextStyle _style(BuildContext context) =>
      context.theme.typography.body.xs.copyWith(fontWeight: FontWeight.w600);

  double fullWidth(
    BuildContext context,
    double Function(String text, TextStyle style) widthOf,
  ) =>
      _RestBadge._padding +
      _RestBadge._iconSize +
      _RestBadge._iconGap +
      widthOf(_label, _style(context));

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return FTappable(
      semanticsLabel: '${variant ?? anyVariantName}, change the variant',
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: _RestBadge._target,
          minHeight: _RestBadge._target,
        ),
        child: Padding(
          padding: EdgeInsets.only(left: under ? 0 : _RestBadge._padding),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                machineIcon,
                size: _RestBadge._iconSize,
                color: colors.mutedForeground,
              ),
              const SizedBox(width: _RestBadge._iconGap),
              Flexible(
                child: Text(
                  _label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(context).copyWith(
                    color: variant == null
                        ? colors.mutedForeground
                        : colors.foreground,
                    fontWeight: variant == null
                        ? FontWeight.w500
                        : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An exercise's number, name, variant and tag, then its rest beside the menu.
/// The number stays on the first line, whatever goes under the name. What
/// does not fit on one line gives way in turn: the rest's time, the tag, and
/// the variant, which goes under a long name.
class _NameAndRest extends StatelessWidget {
  const _NameAndRest({
    required this.number,
    required this.name,
    required this.variant,
    required this.isNew,
    required this.isEdited,
    this.rest,
  });

  /// Null for a movement, which has its figure there.
  final int? number;
  final String name;
  final _VariantBadge? variant;

  /// Only said to a screen reader, like [isEdited]: the card's outline shows
  /// it.
  final bool isNew;
  final bool isEdited;
  final _RestBadge? rest;

  static const _gap = 6.0;
  static const _numberWidth = 20.0;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final nameStyle = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
    );
    final variant = this.variant;
    final rest = this.rest;
    // Centered on the first line, which is as high as the name, or as a
    // variant beside it.
    Widget numbered(Widget child, {double height = 0}) {
      if (number == null) return child;
      final painter = TextPainter(
        text: TextSpan(text: name, style: nameStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      final line = painter.preferredLineHeight;
      painter.dispose();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: _numberWidth,
            height: math.max(line, height),
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '$number',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      );
    }

    Widget line([_VariantBadge? variant]) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: _gap,
      children: <Widget>[
        Text(
          name,
          style: nameStyle,
          semanticsLabel: isNew
              ? '$name, new'
              : isEdited
              ? '$name, edited'
              : null,
        ),
        ?variant,
      ],
    );
    if (rest == null && variant == null) return numbered(line());
    return LayoutBuilder(
      builder: (context, constraints) {
        double widthOf(String text, TextStyle style) {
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

        final width =
            constraints.maxWidth - (number == null ? 0 : _numberWidth);
        final beside =
            widthOf(name, nameStyle) +
            (variant == null ? 0 : _gap + variant.fullWidth(context, widthOf));
        final room = width - (rest == null ? 0 : _RestBadge._target);
        final Widget title;
        if (variant == null || beside <= room) {
          title = numbered(
            line(variant),
            height: variant == null ? 0 : _RestBadge._target,
          );
        } else {
          title = Padding(
            padding: const EdgeInsets.only(top: 10),
            child: numbered(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[line(), variant.underName()],
              ),
            ),
          );
        }
        if (rest == null) return title;
        return Row(
          children: <Widget>[
            Expanded(child: title),
            rest.withTime(
              beside + _RestBadge.fullWidth(context, rest.seconds, widthOf) <=
                  width,
            ),
          ],
        );
      },
    );
  }
}

/// An exercise's rest in its header: a timer, and the time when there is
/// room. Grey while it follows the default, in ink when the exercise has its
/// own, amber while the change is not saved. A tap edits it.
class _RestBadge extends StatelessWidget {
  const _RestBadge({
    required this.seconds,
    required this.own,
    required this.edited,
    required this.onPress,
    this.showTime = true,
  });

  final int seconds;
  final bool own;
  final bool edited;
  final VoidCallback onPress;
  final bool showTime;

  static const _padding = 6.0;
  static const _iconSize = 15.0;
  static const _iconGap = 4.0;
  static const _target = 44.0;

  static TextStyle _style(BuildContext context) =>
      context.theme.typography.body.xs.copyWith(
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// The room it takes with its time showing.
  static double fullWidth(
    BuildContext context,
    int seconds,
    double Function(String text, TextStyle style) widthOf,
  ) =>
      _padding * 2 +
      _iconSize +
      _iconGap +
      widthOf(restLabel(seconds), _style(context));

  _RestBadge withTime(bool show) => _RestBadge(
    seconds: seconds,
    own: own,
    edited: edited,
    onPress: onPress,
    showTime: show,
  );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final iconColor = edited ? accents.draft : theme.colors.mutedForeground;
    final textColor = edited
        ? accents.draftInk
        : own
        ? theme.colors.foreground
        : theme.colors.mutedForeground;
    final label = restLabel(seconds);
    return FTappable(
      semanticsLabel: own ? 'Rest $label' : 'Rest $label, the default',
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: _target,
          minHeight: _target,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            // The timer alone stays beside the menu.
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Icon(FLucideIcons.timer, size: _iconSize, color: iconColor),
              // The time folds away beside a name that needs the room.
              AnimatedReveal(
                axis: Axis.horizontal,
                child: showTime
                    ? Padding(
                        padding: const EdgeInsets.only(left: _iconGap),
                        child: Text(
                          label,
                          maxLines: 1,
                          style: _style(context).copyWith(
                            color: textColor,
                            fontWeight: own || edited
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A superset's rest, on the edge of its card: colored as [_RestBadge], cutting
/// through the outline. A tap edits it.
class _EdgeRest extends StatelessWidget {
  const _EdgeRest({
    required this.seconds,
    required this.own,
    required this.edited,
    required this.onPress,
  });

  final int seconds;
  final bool own;
  final bool edited;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final color = edited
        ? accents.draftInk
        : own
        ? theme.colors.foreground
        : theme.colors.mutedForeground;
    final label = restLabel(seconds);
    return FTappable(
      semanticsLabel: own
          ? 'Superset rest $label'
          : 'Superset rest $label, the default',
      onPress: onPress,
      // Hangs into the card for a finger, up to where the menu's icon is.
      child: Container(
        height: 30,
        padding: const EdgeInsets.only(left: 24, right: 14),
        alignment: Alignment.topRight,
        child: Container(
          height: SupersetFrame.labelRoom * 2,
          color: theme.colors.background,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                FLucideIcons.timer,
                size: 13,
                color: edited ? accents.draft : theme.colors.mutedForeground,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                maxLines: 1,
                style: _RestBadge._style(context).copyWith(
                  color: color,
                  fontWeight: own || edited ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.count,
    required this.onSave,
    required this.last,
    required this.onUndo,
  });

  final int count;

  /// The edit [onUndo] takes back; null while there is none.
  final String? last;
  final VoidCallback onUndo;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.background,
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: MaxWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: <Widget>[
              const DraftDot(),
              const SizedBox(width: 10),
              Expanded(
                child: DraftSummary(
                  count: count,
                  last: last,
                  idle: 'Kept even if the app closes',
                ),
              ),
              UndoReveal(
                shown: last != null,
                button: FTooltip(
                  tipBuilder: (_, _) => const Text('Undo'),
                  child: FButton.icon(
                    size: .sm,
                    semanticsTooltip: 'Undo',
                    onPress: onUndo,
                    child: const Icon(FLucideIcons.undo2),
                  ),
                ),
              ),
              FButton(
                size: .sm,
                mainAxisSize: .min,
                onPress: onSave,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
