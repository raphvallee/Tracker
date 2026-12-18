import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/split_diff.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/draft_undo.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/rest_sheet.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/widgets/exercise_picker_page.dart';
import 'package:tracker/ui/workout/widgets/rest_time.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

import 'draft_marks.dart';
import 'drag_grip.dart';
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

  @override
  State<SplitDayEditorPage> createState() => _SplitDayEditorPageState();
}

class _SplitDayEditorPageState extends State<SplitDayEditorPage> {
  final List<StreamSubscription<Object?>> _subscriptions = [];
  WorkoutSplit? _saved;
  Map<int, String> _names = const {};

  /// Exercises held for a time: their set targets are seconds.
  Set<int> _timed = const {};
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    _subscriptions
      ..add(
        repo.splits.watchAll().listen((splits) {
          WorkoutSplit? saved;
          for (final split in splits) {
            if (split.id == widget.splitId) saved = split;
          }
          if (saved == null) {
            _close();
            return;
          }
          final first = _saved == null;
          setState(() => _saved = saved);
          if (first) _syncFields();
        }),
      )
      ..add(
        repo.exercises.watchAll().listen(
          (exercises) => setState(() {
            _names = {
              for (final exercise in exercises) exercise.id: exercise.title,
            };
            _timed = {
              for (final exercise in exercises)
                if (exercise.timed) exercise.id,
            };
          }),
        ),
      );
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

  /// Shows the draft's name and description, unless they are being typed.
  void _syncFields() {
    final draft = _draft;
    if (draft == null || widget.dayIndex >= draft.days.length) return;
    final day = draft.days[widget.dayIndex];
    if (!_titleFocused && _title.text != day.title) _title.text = day.title;
    if (!_descriptionFocused && _description.text != day.description) {
      _description.text = day.description;
    }
  }

  void _edit(
    SplitDraft Function(SplitDraft draft) change, {
    SplitEditNote? note,
  }) {
    final saved = _saved;
    if (saved == null || _saving) return;
    context.read<SplitDraftsCubit>().edit(
      saved,
      change,
      fallback: defaultSetTargetOf(context),
      note: note,
    );
  }

  /// Typing, which is not undone in one go.
  void _type(DayDraft Function(DayDraft day) change) =>
      _edit((draft) => draft.updateDay(widget.dayIndex, change));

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
    (day) => day.updateExercise(index, change),
  );

  String _nameOf(int id) => _names[id] ?? 'Exercise $id';

  Future<void> _addExercise() async {
    final exercise = await pushTo<Exercise>(
      context,
      const ExercisePickerPage(),
    );
    if (exercise == null || !mounted) return;
    // A timed exercise starts on half a minute held.
    final targets = exercise.timed
        ? const [SetTarget(30)]
        : [defaultSetTargetOf(context)];
    _editDay(
      'Exercise added',
      exercise.title,
      (day) => day.addExercise(exercise.id, targets),
    );
  }

  /// Adds the ticked movements, each with three sets of the default target.
  Future<void> _addMovements() async {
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
    _editDay(
      patterns.length == 1 ? 'Movement added' : 'Movements added',
      patterns.map((pattern) => pattern.label).join(', '),
      (day) => day.addMovements(patterns, [target, target, target]),
    );
  }

  /// What a row is in the words of an undo: "Movement removed".
  static String _kind(ExerciseDraft item) =>
      item.pattern == null ? 'Exercise' : 'Movement';

  void _removeExercise(ExerciseDraft item, int index) => _editDay(
    '${_kind(item)} removed',
    item.nameWith(_nameOf),
    (day) => day.removeExercise(index),
  );

  Future<void> _editSet(DayDraft day, int exercise, int set) async {
    final item = day.exercises[exercise];
    final saved = _savedTarget(day, exercise, set);
    final timed = _timed.contains(item.exerciseId);
    final result = await showSetTargetSheet(
      context,
      title: '${item.nameWith(_nameOf)}, set ${set + 1}',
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
        'Set removed',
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
        return result.applyToAll ? edited.withRepsForType(target) : edited;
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
  /// ([defaultRest], the rest from Settings).
  Future<void> _editRest(DayDraft day, int exercise, int defaultRest) async {
    final item = day.exercises[exercise];
    final saved = _savedRest(day, exercise);
    final choice = await showRestSheet(
      context,
      title: '${item.nameWith(_nameOf)}, rest',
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

  Future<void> _deleteDay(DayDraft day) async {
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
      note: SplitEditNote('Day removed', day.title),
    );
    Navigator.of(context).maybePop();
  }

  /// Saves every unsaved change of the split, other days' included.
  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    final problem = draftProblem(draft);
    if (problem != null) {
      showFToast(context: context, title: Text(problem));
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
        showFToast(
          context: context,
          title: const Text('Could not save the changes. They are still here.'),
          duration: const Duration(seconds: 4),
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
    if (!_shown) {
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
        final diff = diffSplit(base, draft, nameOf: _nameOf);
        final day = draft.days[widget.dayIndex];
        final note = state.entries[saved.id]?.undo?.note;
        final page = Stack(
          children: <Widget>[
            CustomScrollView(
              slivers: <Widget>[
                CustomAppBar(
                  context,
                  title: day.title.isEmpty ? 'Untitled day' : day.title,
                  trailing: _menu(context, day),
                ),
                SliverToBoxAdapter(
                  child: MaxWidth(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        keyboardClearanceOf(context),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _withDefaultRest(
                            (defaultRest) =>
                                _content(context, day, base, diff, defaultRest),
                          ),
                          // Room to scroll clear of the save bar, opening
                          // and closing with it.
                          AnimatedReveal(
                            fade: false,
                            child: diff.isEmpty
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
                child: diff.isEmpty
                    ? null
                    : _SaveBar(
                        count: diff.count,
                        last: note?.day == widget.dayIndex ? note?.label : null,
                        onUndo: () => drafts.undo(saved.id),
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

  Widget _menu(BuildContext context, DayDraft day) {
    final destructive = context.theme.colors.destructive;
    return FPopoverMenu.tiles(
      menuAnchor: .topRight,
      childAnchor: .bottomRight,
      menuBuilder: (menuContext, controller, _) => [
        .group(
          children: [
            .tile(
              prefix: Icon(FLucideIcons.trash2, color: destructive),
              title: Text('Delete day', style: TextStyle(color: destructive)),
              onPress: () {
                controller.hide();
                _deleteDay(day);
              },
            ),
          ],
        ),
      ],
      builder: (_, controller, _) => AppIconButton(
        icon: FLucideIcons.ellipsis,
        tooltip: 'Day options',
        onPress: controller.toggle,
      ),
    );
  }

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
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => _titleFocused = focused,
          child: FTextField(
            control: FTextFieldControl.managed(
              controller: _title,
              onChange: (value) =>
                  _type((day) => day.copyWith(title: value.text)),
            ),
            label: const Text('Day name'),
            error: day.title.trim().isEmpty
                ? const Text('Name the day to save it')
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => _descriptionFocused = focused,
          child: FTextField(
            control: FTextFieldControl.managed(
              controller: _description,
              onChange: (value) =>
                  _type((day) => day.copyWith(description: value.text)),
            ),
            label: const Text('Description (optional)'),
            minLines: 1,
            maxLines: null,
            keyboardType: TextInputType.multiline,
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
        if (_holdHint(day) case final hint?)
          Text(
            hint,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
        const SizedBox(height: 8),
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
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => HapticFeedback.mediumImpact(),
          onReorderItem: (oldIndex, newIndex) => _editDay(
            '${_kind(day.exercises[oldIndex])} moved',
            day.exercises[oldIndex].nameWith(_nameOf),
            (day) => day.reorderExercise(oldIndex, newIndex),
          ),
          children: <Widget>[
            for (final (k, exercise) in day.exercises.indexed)
              // Two swipes left remove the exercise: the first only opens
              // it on Delete. A finger on a set stays the set's.
              SwipeToDelete(
                key: ValueKey(
                  'day-exercise-${exercise.origin ?? 'new'}-'
                  '${exercise.exerciseId ?? exercise.pattern?.name}-$k',
                ),
                canDelete: true,
                onDelete: () => _removeExercise(exercise, k),
                surface: theme.colors.background,
                // Over the grip, a drag reorders instead.
                ignoreFromStart: DragGrip.size,
                padding: const EdgeInsets.only(bottom: 8),
                child: _ExerciseBlock(
                  index: k,
                  name: exercise.nameWith(_nameOf),
                  exercise: exercise,
                  timed: _timed.contains(exercise.exerciseId),
                  isNew: diff.isNewExercise(widget.dayIndex, k),
                  isEdited: diff.isChangedExercise(widget.dayIndex, k),
                  changedSet: (set) =>
                      diff.isChangedSet(widget.dayIndex, k, set),
                  defaultRest: defaultRest,
                  restEdited: diff.isChangedRest(widget.dayIndex, k),
                  onRest: defaultRest == null
                      ? null
                      : () => _editRest(day, k, defaultRest),
                  onSet: (set) => _editSet(day, k, set),
                  onAddSet: () => _editExercise(
                    'Set added',
                    exercise,
                    k,
                    (item) => item.addSet(defaultSetTargetOf(context)),
                  ),
                  onRemove: () => _removeExercise(exercise, k),
                  onRemoveSet: (set) => _editExercise(
                    'Set removed',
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
                ),
              ),
          ],
        ),
        if (baseDay != null)
          for (final origin in removed)
            // Grows in as its exercise goes, instead of popping in below.
            AnimatedReveal(
              key: ValueKey('removed-exercise-$origin'),
              appear: _shown,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RemovedRow(
                  boxed: true,
                  label: baseDay.exercises[origin].nameWith(_nameOf),
                  onRestore: () => _editDay(
                    '${_kind(baseDay.exercises[origin])} restored',
                    baseDay.exercises[origin].nameWith(_nameOf),
                    (day) => day.restoreExercise(baseDay, origin),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

/// What a hold does on the page, or null while there is nothing to move.
String? _holdHint(DayDraft day) {
  final exercises = day.exercises.length > 1;
  final sets = day.exercises.any((exercise) => exercise.sets.length > 1);
  return switch ((exercises, sets)) {
    (true, true) => 'Hold an exercise to move it, a set to move or delete it',
    (true, false) => 'Hold an exercise to move it',
    (false, true) => 'Hold a set to move or delete it',
    (false, false) => null,
  };
}

class _ExerciseBlock extends StatelessWidget {
  const _ExerciseBlock({
    required this.index,
    required this.name,
    required this.exercise,
    required this.timed,
    required this.isNew,
    required this.isEdited,
    required this.changedSet,
    required this.defaultRest,
    required this.restEdited,
    required this.onRest,
    required this.onSet,
    required this.onAddSet,
    required this.onRemove,
    required this.onRemoveSet,
    required this.onMoveSet,
  });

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
  final VoidCallback? onRest;
  final void Function(int set) onSet;
  final VoidCallback onAddSet;
  final VoidCallback onRemove;

  /// Removes a set; an exercise keeps at least one.
  final void Function(int set) onRemoveSet;
  final void Function(int from, int to) onMoveSet;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final block = Container(
      padding: const EdgeInsets.fromLTRB(DragGrip.size, 4, 4, 10),
      decoration: BoxDecoration(
        color: theme.colors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isNew || isEdited ? accents.draftLine : theme.colors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (exercise.pattern case final pattern?)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: MovementFigure(pattern, size: 40),
                )
              else
                SizedBox(
                  width: 20,
                  child: Text(
                    '${index + 1}',
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
              Expanded(
                child: _NameAndRest(
                  name: name,
                  tag: isNew
                      ? 'New'
                      : isEdited
                      ? 'Edited'
                      : null,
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
              FPopoverMenu.tiles(
                menuAnchor: .topRight,
                childAnchor: .bottomRight,
                menuBuilder: (menuContext, controller, _) => [
                  .group(
                    children: [
                      .tile(
                        prefix: Icon(
                          FLucideIcons.trash2,
                          color: theme.colors.destructive,
                        ),
                        title: Text(
                          exercise.pattern == null
                              ? 'Remove exercise'
                              : 'Remove movement',
                          style: TextStyle(color: theme.colors.destructive),
                        ),
                        onPress: () {
                          controller.hide();
                          onRemove();
                        },
                      ),
                    ],
                  ),
                ],
                builder: (_, controller, _) => AppIconButton(
                  icon: FLucideIcons.ellipsis,
                  tooltip: 'Exercise options',
                  onPress: controller.toggle,
                ),
              ),
            ],
          ),
          Padding(
            // Right: the chips end where the menu's icon does.
            padding: const EdgeInsets.only(top: 4, right: SetGrid.endInset),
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
        ],
      ),
    );
    return Stack(
      children: <Widget>[
        // Held anywhere, the block lifts. A hold on one of several sets lifts
        // that set instead: it is the shorter hold of the two.
        HoldToReorder(index: index, child: block),
        // As tall as the block and beside the hold, not in it: the grip lifts
        // the block as soon as the finger moves.
        Positioned(left: 0, top: 0, bottom: 0, child: DragGrip(index: index)),
      ],
    );
  }
}

/// An exercise's name and tag, then its rest beside the menu: the timer
/// and the time while both fit beside the name on one line, the timer alone
/// once the name needs the room.
class _NameAndRest extends StatelessWidget {
  const _NameAndRest({required this.name, required this.tag, this.rest});

  final String name;

  /// "New" or "Edited".
  final String? tag;
  final _RestBadge? rest;

  static const _gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final nameStyle = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
    );
    final tag = this.tag;
    final title = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: _gap,
      children: <Widget>[
        Text(name, style: nameStyle),
        if (tag != null) DraftTag(tag),
      ],
    );
    final rest = this.rest;
    if (rest == null) return title;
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

        var needed =
            widthOf(name, nameStyle) +
            _RestBadge.fullWidth(context, rest.seconds, widthOf);
        if (tag != null) {
          needed +=
              _gap +
              DraftTag.horizontalPadding * 2 +
              widthOf(tag, DraftTag.textStyle(context));
        }
        return Row(
          children: <Widget>[
            Expanded(child: title),
            rest.withTime(needed <= constraints.maxWidth),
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
