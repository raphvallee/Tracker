import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/domain/services/exercise_name.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/movement_tile.dart';
import 'package:tracker/ui/core/ui/option_chip.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/exercises/widgets/muscle_map.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// What the form holds, copied: the exercise itself changes as it is saved.
typedef _Values = ({
  String title,
  String description,
  List<MovementPattern> movements,
  bool timed,
  Set<Muscle> primary,
  Set<Muscle> secondary,
  Set<Equipment> equipment,
});

/// The rows under the name. One is open at a time.
enum _Row { movement, equipment, primary, secondary, sets }

/// Makes an exercise from its name: the name is read as it is typed and fills
/// in the rows, each of which can be set by hand. Edits a saved one with the
/// same rows, which its name then leaves alone.
class NewExercisePage extends StatefulWidget {
  const NewExercisePage({super.key, this.exercise, this.name = ''});

  final Exercise? exercise;

  /// What a new one is called to start with: the search that did not find it.
  final String name;

  @override
  State<NewExercisePage> createState() => _NewExercisePageState();
}

class _NewExercisePageState extends State<NewExercisePage> {
  final _title = _NameController();
  final _titleFocus = FocusNode();
  final _description = TextEditingController();

  /// What the name says; the rows set by hand no longer follow it.
  NameReading _reading = const NameReading();

  // Set by hand, null while the name still says it.
  List<MovementPattern>? _movements;
  Set<Muscle>? _primary;
  Set<Muscle>? _secondary;
  Set<Equipment>? _equipment;
  bool? _timed;

  _Row? _open;
  late bool _describes = widget.exercise?.description?.isNotEmpty ?? false;

  /// The movements as listed since their row opened: a tap moves none.
  List<MovementPattern> _listed = const [];

  /// It has logged sets, whose numbers are seconds or reps by [_timed].
  bool _timedLocked = false;
  bool _didCheck = false;
  bool _saving = false;

  /// The form as it opened.
  late final _Values _opened;

  /// The name the page was last built for.
  String _read = '';

  /// Whether the page, as last built, asks before it closes.
  bool _asks = false;

  final _viewportKey = GlobalKey();

  bool get _isNew => widget.exercise == null;

  @override
  void initState() {
    super.initState();
    if (widget.exercise case final exercise?) {
      _title.text = exercise.title;
      _description.text = exercise.description ?? '';
      _movements = exercise.movementPatterns;
      _primary = exercise.primaryMuscle.toSet();
      _secondary = {...?exercise.secondaryMuscle};
      _equipment = exercise.equipment.toSet();
      _timed = exercise.timed;
    } else {
      _title.text = widget.name;
    }
    _read = _title.text;
    _title.addListener(_onName);
    _titleFocus.addListener(_onNameFocus);
    _description.addListener(_onDescribed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _title.mark = context.theme.colors.mutedForeground;
    if (_didCheck) return;
    _didCheck = true;
    if (_title.text.isNotEmpty) _readName();
    _opened = _values;
    _checkLogged();
  }

  Future<bool> _checkLogged() async {
    final exercise = widget.exercise;
    final repo = RepositoryScope.maybeOf(context);
    if (exercise == null) return false;
    final training = context.read<WorkoutCubit?>();
    final logged =
        (training?.hasLogged(exercise.id) ?? false) ||
        (repo != null &&
            await repo.sessions.countLoggingSessions(exercise.id) > 0);
    if (logged && mounted) setState(() => _timedLocked = true);
    return logged;
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _description.dispose();
    super.dispose();
  }

  void _onName() {
    // Also told when only the caret moved.
    if (_title.text == _read) return;
    setState(_readName);
  }

  /// The status changes with it, and the keyboard needs the open row's room.
  void _onNameFocus() => setState(() {
    if (_titleFocus.hasFocus) _open = null;
  });

  /// Builds the page only when typing makes the form differ, or agree again.
  void _onDescribed() {
    if (_changes.isNotEmpty != _asks) setState(() {});
  }

  /// The exercises there are, read once a name is typed.
  List<Exercise>? _library;
  ExerciseNames? _names;

  /// The other exercise that has this very name.
  Exercise? _taken;

  void _readName() {
    _read = _title.text;
    final library = _library ??=
        RepositoryScope.maybeOf(context)?.exercises.getAllSync() ?? const [];
    final name = normalizedName(_read);
    final saved = widget.exercise;
    // A name left as it was is not checked: two stored exercises may already
    // share it, and editing either must still save.
    _taken = saved != null && normalizedName(saved.title) == name
        ? null
        : library
              .where(
                (e) => e.id != saved?.id && normalizedName(e.title) == name,
              )
              .firstOrNull;
    if (!_isNew) return;
    _reading = (_names ??= ExerciseNames(library)).read(_read);
    _title.understood = _reading.understood;
  }

  _Values get _values {
    // Another movement picked by hand works other muscles.
    final own = _movements;
    final worked =
        own == null || own.isEmpty || listEquals(own, _reading.movements)
        ? (primary: _reading.primary, secondary: _reading.secondary)
        : musclesWorkedBy(own);
    final primary = _primary ?? worked.primary;
    return (
      title: _title.text.trim(),
      description: _description.text.trim(),
      movements: own ?? _reading.movements,
      timed: _timed ?? _reading.timed,
      primary: primary,
      // One that is also primary stays in [_secondary], so unticking it as
      // primary brings it back.
      secondary: (_secondary ?? worked.secondary).difference(primary),
      equipment: _equipment ?? _reading.equipment,
    );
  }

  /// What leaving the form drops, a row for each field.
  List<ConfirmRow> get _changes {
    final now = _values;
    final was = _opened;
    ConfirmRow row(String label, String now, String was) => ConfirmRow(
      label,
      before: now.isEmpty ? 'None' : now,
      after: was.isEmpty ? 'None' : was,
    );
    return [
      if (now.title != was.title)
        ConfirmRow(
          'Name',
          before: now.title.isEmpty ? 'Empty' : now.title,
          after: was.title,
        ),
      // Can be paragraphs long, so it is only named.
      if (now.description != was.description)
        const ConfirmRow('Description', detail: 'As it was saved'),
      if (!listEquals(now.movements, was.movements))
        row(
          'Movement',
          _movementNames(now.movements),
          _movementNames(was.movements),
        ),
      if (!setEquals(now.equipment, was.equipment))
        row(
          'Equipment',
          _equipmentNames(now.equipment),
          _equipmentNames(was.equipment),
        ),
      if (!setEquals(now.primary, was.primary))
        row(
          'Primary muscles',
          _muscleNames(now.primary),
          _muscleNames(was.primary),
        ),
      if (!setEquals(now.secondary, was.secondary))
        row(
          'Secondary muscles',
          _muscleNames(now.secondary),
          _muscleNames(was.secondary),
        ),
      if (now.timed != was.timed)
        row('Count sets in', _countedIn(now.timed), _countedIn(was.timed)),
    ];
  }

  Future<bool> _confirmDiscard() {
    if (widget.exercise == null) {
      return showConfirmSheet(
        context,
        title: 'Discard this exercise?',
        message: 'It is not saved yet.',
        confirmLabel: 'Discard exercise',
        cancelLabel: 'Keep editing',
        tone: ConfirmTone.destructive,
      );
    }
    final changes = _changes;
    return showConfirmSheet(
      context,
      title: 'Discard ${plural('change', changes.length)}?',
      message: 'The exercise goes back to:',
      confirmLabel: changes.length == 1 ? 'Discard change' : 'Discard changes',
      cancelLabel: 'Keep editing',
      tone: ConfirmTone.destructive,
      child: ConfirmRows(changes),
    );
  }

  /// Opens the exercise there is in place of this page.
  void _openExisting(Exercise exercise) => unawaited(
    replaceWith<void>(context, ExerciseDetailPage(exercise: exercise)),
  );

  Future<void> _addMachineTo(Exercise exercise) async {
    final repo = RepositoryScope.maybeOf(context);
    final gyms = await repo?.gyms.getAll() ?? const [];
    if (!mounted) return;
    final id = await showAddMachineSheet(
      context,
      exercise: exercise,
      gymId: homeGymOf(gyms)?.id,
      picksGym: true,
    );
    if (id != null && mounted) _openExisting(exercise);
  }

  Future<void> _save() async {
    if (_saving) return;
    final repo = RepositoryScope.maybeOf(context);
    final values = _values;
    final name = values.title;
    final timed = values.timed;
    // A name left as it was is not checked: two stored exercises may already
    // share it, and editing either must still save.
    final old = widget.exercise?.title;
    final renamed = old == null || normalizedName(old) != normalizedName(name);
    final wasTimed = widget.exercise?.timed;
    final flipped = wasTimed != null && wasTimed != timed;
    setState(() => _saving = true);
    Exercise? duplicate;
    var locked = false;
    List<ExerciseMachine>? machines;
    final checked = await tryWrite(context, 'exercise-editor', () async {
      if (renamed) {
        duplicate = await repo?.exercises.getByTitle(
          name,
          excludeId: widget.exercise?.id,
        );
      }
      if (duplicate != null) return;
      // A set can have been logged since the page opened.
      locked = flipped && await _checkLogged();
      // Its machines may have changed since this page was opened.
      if (widget.exercise case final saved? when !locked) {
        machines = (await repo?.exercises.getById(saved.id))?.machines;
      }
    });
    if (!mounted) return;
    if (!checked || duplicate != null || locked) {
      setState(() {
        _saving = false;
        if (locked) _timed = wasTimed!;
      });
    }
    if (!checked || locked) return;
    if (duplicate != null) {
      // Made since the page opened.
      setState(() => _taken = duplicate);
      return;
    }

    final target = retargetFor(context, from: wasTimed ?? timed, to: timed);
    // Read now: a saved change must reach them even from a closed page.
    final drafts = context.read<SplitDraftsCubit?>();
    final training = context.read<WorkoutCubit?>();
    // A new object: a failed save leaves the one being edited as stored.
    final exercise = Exercise(
      title: name,
      primaryMuscle: const [],
      equipment: const [],
    );
    if (widget.exercise?.id case final id?) exercise.id = id;
    exercise
      ..title = name
      ..description = values.description.isEmpty ? null : values.description
      ..primaryMuscle = [...values.primary]
      ..secondaryMuscle = values.secondary.isEmpty
          ? null
          : [...values.secondary]
      ..equipment = [...values.equipment]
      ..movementPatterns = values.movements
      ..timed = timed
      ..machines = machines ?? widget.exercise?.machines ?? const [];
    // Error-surfacing contract for writes (mirrors session_detail_page): a
    // failed save keeps the form open with the Save button restored, and the
    // failure is toasted once. Without this the _saving flag would never
    // reset and the form would be stuck.
    try {
      if (repo != null) {
        if (target == null) {
          exercise.id = await repo.exercises.put(exercise);
        } else {
          // With it, the splits that planned it in the other unit.
          await repo.retargetExercise(exercise, target);
        }
        // Its past sets now count towards machine factors, or no longer do.
        if (widget.exercise case final saved?
            when convertsAcrossGyms(saved) != convertsAcrossGyms(exercise)) {
          unawaited(
            refreshGymFactors(repo).catchError(
              (Object error, StackTrace stack) =>
                  AppLog.error('gym-factors', error, stack),
            ),
          );
        }
      }
      if (target != null) {
        drafts?.retarget(exercise.id, target);
        training?.retarget(exercise.id, target);
      }
      if (!mounted) return;
      // Before the route check: a form only covered must not stay dead.
      setState(() => _saving = false);
      // Gone back during the write: a pop would close the page beneath.
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      Navigator.of(context).pop(exercise);
    } catch (error, stackTrace) {
      AppLog.error('exercise-editor', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showFToast(
        context: context,
        title: const Text('Could not save the changes.'),
        duration: const Duration(seconds: 4),
      );
    }
  }

  /// What the open row for counting says: why it is locked, what flipping it
  /// does to the plans, or what a time is for.
  String _countNote(bool timed) {
    if (_timedLocked) {
      return 'Cannot be changed: its logged sets would be read wrong';
    }
    final saved = widget.exercise?.timed;
    final target = saved == null
        ? null
        : retargetFor(context, from: saved, to: timed);
    return target == null
        ? 'Time is for holds, like a plank'
        : 'Planned sets change to ${target.describe(timed: timed)}';
  }

  void _toggle(_Row row) {
    // The row takes the room of the keyboard.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _open = _open == row ? null : row;
      if (_open == _Row.movement) {
        final values = _values;
        _listed = movementsNear(values.movements, values.primary);
      }
    });
  }

  /// [picked] with [value] taken in or out. One the name filled in gives way
  /// to the first picked by hand: most exercises have a single one.
  static List<T> _picking<T>(T value, List<T>? own, Iterable<T> filled) => [
    if (own != null || filled.contains(value))
      for (final other in own ?? filled)
        if (other != value) other,
    if (!(own ?? filled).contains(value)) value,
  ];

  void _pickMovement(MovementPattern movement) => setState(
    () => _movements = _picking(movement, _movements, _reading.movements),
  );

  void _pickEquipment(Equipment equipment) => setState(
    () => _equipment = _picking(
      equipment,
      _equipment?.toList(),
      _reading.equipment,
    ).toSet(),
  );

  Future<void> _pickFromAll() async {
    final picked = await pushTo<List<MovementPattern>>(
      context,
      MovementPickerPage(
        title: 'Movement',
        initial: _values.movements,
        allowNone: true,
        actionLabel: (_) => 'Done',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _movements = picked;
      _listed = movementsNear(picked, _values.primary);
    });
  }

  /// A muscle is primary or secondary, not both: the row it is tapped in
  /// takes it from the other.
  void _pickMuscle(Muscle muscle, {required bool primary}) {
    final values = _values;
    Set<Muscle> flipped(Set<Muscle> muscles) => muscles.contains(muscle)
        ? muscles.difference({muscle})
        : {...muscles, muscle};
    setState(() {
      if (primary) {
        _primary = flipped(values.primary);
      } else {
        _secondary = flipped(values.secondary);
        if (values.primary.contains(muscle)) {
          _primary = values.primary.difference({muscle});
        }
      }
    });
  }

  Future<void> _delete() async {
    final exercise = widget.exercise!;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;

    final splitCount = await repo.splits.countReferencingSplits(exercise.id);
    final sessionCount = await repo.sessions.countLoggingSessions(exercise.id);
    if (!mounted) return;

    // The running workout is in no saved session yet.
    final workout = context.read<WorkoutCubit>().state;
    final drafts = context.read<SplitDraftsCubit?>();
    final settings = context.read<SettingsCubit?>();
    final places = [
      if (workout.uses(exercise.id)) 'your current workout',
      if (splitCount > 0) plural('split', splitCount),
      // A saved split that has it is already counted.
      if (drafts?.uses(exercise.id, beyondSaved: splitCount > 0) ?? false)
        'unsaved split changes',
      if (sessionCount > 0) plural('logged workout', sessionCount),
    ];
    final restorable = workout.restorableUses(exercise.id);
    final referenced = restorable || places.isNotEmpty;
    final where = places.length < 2
        ? places.join()
        : '${places.sublist(0, places.length - 1).join(', ')} '
              'and ${places.last}';
    final confirmed = await askInSheet(
      context,
      title: referenced
          ? '${exercise.title} is in use'
          : 'Delete ${exercise.title}?',
      message: !referenced
          ? "It leaves your exercises. This can't be undone."
          : [
              if (places.isNotEmpty)
                'It is in $where. Remove it from there first to delete it.',
              if (restorable)
                'A workout you can still restore has it. You can delete it '
                    'once the restore offer ends.',
            ].join(' '),
      confirmLabel: referenced ? null : 'Delete exercise',
      cancelLabel: referenced ? 'Close' : 'Keep exercise',
      tone: ConfirmTone.destructive,
    );
    if (confirmed != true || !mounted) return;
    final deleted = await tryWrite(
      context,
      'exercise-delete',
      () => repo.exercises.delete(exercise.id),
      message: 'Could not delete the exercise.',
    );
    if (!deleted) return;
    drafts?.forgetExercise(exercise.id);
    settings?.forgetExercise(exercise.id);
    // Gone back during the delete: a pop would close the page beneath.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    Navigator.of(context).pop();
  }

  void _followOpening(BuildContext rowContext, double share) {
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    followOpening(
      rowContext,
      share,
      // The keyboard goes as the row opens, and its room comes back. The next
      // row stays in view too: from one muscle row to the other is one tap.
      visibleBottom:
          viewport.localToGlobal(Offset(0, viewport.size.height)).dy +
          AboveKeyboard.riseOf(rowContext) -
          _RowOf.least,
      keepsTop: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    _asks = _changes.isNotEmpty;
    return PopScope(
      canPop: !_asks,
      onPopInvokedWithResult: (didPop, _) async {
        // A save under way closes the page itself.
        if (didPop || _saving) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard() && mounted) navigator.pop();
      },
      child: AboveKeyboard(child: _form(context)),
    );
  }

  Widget _form(BuildContext context) {
    final values = _values;
    final similar = _taken ?? _reading.similar;
    return Column(
      children: <Widget>[
        Expanded(
          key: _viewportKey,
          child: CustomScrollView(
            slivers: <Widget>[
              CustomAppBar(
                context,
                title: _isNew ? 'New exercise' : 'Edit exercise',
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                sliver: SliverToBoxAdapter(
                  child: MaxWidth(
                    max: MaxWidth.defaultMaxWidth - 32,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _Hero(
                          movement: values.movements.firstOrNull,
                          status: _status(values),
                          onPress: () => _toggle(_Row.movement),
                          name: _NameField(
                            controller: _title,
                            focusNode: _titleFocus,
                            autofocus: _isNew && widget.name.isEmpty,
                          ),
                        ),
                        AnimatedReveal(
                          child: !_isNew || similar == null
                              ? null
                              : Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: _ExistingExercise(
                                    exercise: similar,
                                    isSame: _taken != null,
                                    onOpen: () => _openExisting(similar),
                                    onAddMachine: convertsAcrossGyms(similar)
                                        ? () => _addMachineTo(similar)
                                        : null,
                                  ),
                                ),
                        ),
                        const SizedBox(height: 16),
                        _rows(values),
                        const SizedBox(height: 8),
                        _Description(
                          controller: _description,
                          shown: _describes,
                          onAdd: () => setState(() {
                            _describes = true;
                            _open = null;
                          }),
                        ),
                        if (!_isNew) ...[
                          const SizedBox(height: 24),
                          DestructiveButton(
                            label: 'Delete exercise',
                            onPress: _saving ? null : _delete,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _dock(values),
      ],
    );
  }

  /// Under the name: where the rows come from, or why it cannot be saved.
  String _status(_Values values) {
    if (_taken case final taken? when !_isNew) {
      return '"${taken.title}" already exists';
    }
    if (!_isNew || _taken != null) return '';
    if (_movements != null) return '';
    if (_reading.from case final from?) return 'Filled in from ${from.title}';
    if (values.movements.isNotEmpty) {
      return 'Read as ${_movementNames(values.movements)}';
    }
    // Not while it is typed: the next word may still say it.
    return values.title.isEmpty || _titleFocus.hasFocus
        ? 'The rest fills in as you type'
        : 'Fill in the rows below';
  }

  Widget _rows(_Values values) {
    final named = values.title.isNotEmpty;
    _RowOf row(
      _Row row,
      String label,
      String value, {
      Color? swatch,
      required Widget child,
    }) => _RowOf(
      label: label,
      value: value.isNotEmpty || !named ? value : 'Not set',
      isSet: value.isNotEmpty,
      swatch: swatch,
      showsSwatch: _open == _Row.primary || _open == _Row.secondary,
      open: _open == row,
      onPress: () => _toggle(row),
      onOpening: _followOpening,
      child: child,
    );
    final colors = context.theme.colors;
    Widget muscles({required bool primary}) => MuscleMap(
      primary: values.primary,
      secondary: values.secondary,
      onPress: (muscle) => _pickMuscle(muscle, primary: primary),
    );
    return FCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (i, row) in [
            row(
              _Row.movement,
              'Movement',
              _movementNames(values.movements),
              child: _MovementStrip(
                listed: _listed,
                ticked: values.movements,
                onPress: _pickMovement,
                onAll: _pickFromAll,
              ),
            ),
            row(
              _Row.equipment,
              'Equipment',
              _equipmentNames(values.equipment),
              child: _EquipmentChips(
                ticked: values.equipment,
                onPress: _pickEquipment,
              ),
            ),
            row(
              _Row.primary,
              'Primary muscles',
              _muscleNames(values.primary),
              swatch: MuscleMap.primaryInk(colors),
              child: muscles(primary: true),
            ),
            row(
              _Row.secondary,
              'Secondary muscles',
              values.primary.isNotEmpty && values.secondary.isEmpty
                  ? 'None'
                  : _muscleNames(values.secondary),
              swatch: MuscleMap.secondaryInk(colors),
              child: muscles(primary: false),
            ),
            row(
              _Row.sets,
              'Count sets in',
              named ? _countedIn(values.timed) : '',
              child: _CountedIn(
                timed: values.timed,
                note: _countNote(values.timed),
                onChange: _timedLocked
                    ? null
                    : (timed) => setState(() => _timed = timed),
              ),
            ),
          ].indexed) ...[
            if (i > 0)
              SizedBox(height: 1, child: ColoredBox(color: colors.border)),
            row,
          ],
        ],
      ),
    );
  }

  /// The one button: it saves, or opens the row that is still missing.
  Widget _dock(_Values values) {
    final theme = context.theme;
    final named = values.title.isNotEmpty;
    final (missing, label) = named && values.primary.isEmpty
        ? (_Row.primary, 'Pick a muscle')
        : named && values.equipment.isEmpty
        ? (_Row.equipment, 'Pick equipment')
        : (null, _isNew ? 'Create exercise' : 'Save changes');
    final ready = named && _taken == null && (_isNew || _asks);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.background,
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: MaxWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: AccentButton(
            large: true,
            fill: theme.colors.primary,
            ink: theme.colors.primaryForeground,
            label: label,
            labelKey: missing ?? 'save',
            // With the row it asks for open, it only says what to do.
            onPress: !ready || missing != null && missing == _open
                ? null
                : missing == null
                ? _save
                : () => _toggle(missing),
          ),
        ),
      ),
    );
  }
}

String _movementNames(List<MovementPattern> movements) =>
    _listOf([for (final movement in movements) movement.label]);

String _equipmentNames(Set<Equipment> equipment) => _listOf([
  for (final item in Equipment.values)
    if (equipment.contains(item)) item.displayName,
]);

String _muscleNames(Set<Muscle> muscles) => _listOf([
  for (final muscle in Muscle.muscleToGroup.keys)
    if (muscles.contains(muscle)) muscleLabel(muscle),
]);

/// "Quads, glutes".
String _listOf(List<String> names) =>
    [for (final (i, name) in names.indexed) i == 0 ? name : name.toLowerCase()]
        .join(', ');

String _countedIn(bool timed) => timed ? 'Time' : 'Reps';

/// Underlines the words of the name that were understood.
class _NameController extends TextEditingController {
  Set<int> understood = const {};
  Color? mark;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (understood.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final marked = TextStyle(
      decoration: TextDecoration.underline,
      decorationColor: mark,
      decorationThickness: 1.5,
    );
    final spans = <TextSpan>[];
    var from = 0;
    for (final (i, word) in nameWords(text).indexed) {
      if (!understood.contains(i)) continue;
      spans
        ..add(TextSpan(text: text.substring(from, word.start)))
        ..add(TextSpan(text: word[0], style: marked));
      from = word.end;
    }
    return TextSpan(
      style: style,
      children: [
        ...spans,
        TextSpan(text: text.substring(from)),
      ],
    );
  }
}

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.focusNode,
    required this.autofocus,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final style = theme.typography.body.xl.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      height: 1.25,
    );
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        label: 'Name',
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          inputFormatters: [
            FilteringTextInputFormatter.singleLineFormatter,
            TextLimitFormatter(maxNameLength),
          ],
          style: style,
          // A long name goes on under itself.
          maxLines: null,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.words,
          cursorColor: theme.colors.primary,
          onSubmitted: (_) => focusNode.unfocus(),
          onTapOutside: (_) {},
          decoration: InputDecoration.collapsed(
            hintText: 'Name',
            hintStyle: style.copyWith(color: theme.colors.mutedForeground),
          ),
        ),
      ),
    );
  }
}

/// The name beside the figure of its movement, which is drawn once it is
/// known.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.movement,
    required this.status,
    required this.onPress,
    required this.name,
  });

  final MovementPattern? movement;
  final String status;

  /// Of the figure.
  final VoidCallback onPress;
  final Widget name;

  static const double _size = 88;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final movement = this.movement;
    final changes = Motion.of(context, Motion.state);
    Widget outline(bool shown, Widget child) => Positioned.fill(
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: changes,
        curve: Motion.enter,
        child: child,
      ),
    );
    return Row(
      children: <Widget>[
        // The movement's own row says the same in words.
        ExcludeSemantics(
          child: ExcludeFocus(
            child: PressFade(
              onPress: onPress,
              child: SizedBox.square(
                dimension: _size,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    outline(
                      movement == null,
                      CustomPaint(
                        painter: DashedOutline(
                          color: colors.border,
                          radius: 12,
                          width: 1.5,
                        ),
                      ),
                    ),
                    outline(
                      movement != null,
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.primary, width: 2),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: changes,
                      switchInCurve: Motion.enter,
                      switchOutCurve: Motion.exit,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween(begin: 0.9, end: 1.0).animate(animation),
                          child: child,
                        ),
                      ),
                      child: movement == null
                          ? const SizedBox.shrink()
                          : MovementFigure(
                              movement,
                              key: ValueKey(movement),
                              size: 66,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              name,
              AnimatedReveal(
                child: status.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            status,
                            style: theme.typography.body.xs.copyWith(
                              color: colors.mutedForeground,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A row that says what is set, and opens in place to change it.
class _RowOf extends StatelessWidget {
  const _RowOf({
    required this.label,
    required this.value,
    required this.isSet,
    required this.swatch,
    required this.showsSwatch,
    required this.open,
    required this.onPress,
    required this.onOpening,
    required this.child,
  });

  final String label;
  final String value;
  final bool isSet;

  /// The color of what this row picks, in its picture.
  final Color? swatch;

  /// Whether that picture is open, in this row or the other one.
  final bool showsSwatch;
  final bool open;
  final VoidCallback onPress;
  final void Function(BuildContext context, double share) onOpening;
  final Widget child;

  /// The least height of a closed one.
  static const double least = 48;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final quiet = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
    );
    // Beside its label, or under it in large text.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final name = Row(
      children: <Widget>[
        Flexible(child: Text(label, style: quiet)),
        if (swatch case final swatch?) ...[
          const SizedBox(width: 5),
          AnimatedOpacity(
            opacity: showsSwatch ? 1 : 0,
            duration: Motion.of(context, Motion.state),
            curve: Motion.enter,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(3),
              ),
              child: const SizedBox.square(dimension: 9),
            ),
          ),
        ],
      ],
    );
    final says = AnimatedSwap(
      child: SizedBox(
        key: ValueKey(value),
        width: double.infinity,
        child: Text(
          value,
          style: isSet
              ? theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                )
              : quiet,
        ),
      ),
    );
    final header = PressFade(
      semanticsLabel: value.isEmpty ? label : '$label, $value',
      onPress: onPress,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: least),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[name, says],
                        )
                      : Row(
                          children: <Widget>[
                            SizedBox(width: 146, child: name),
                            const SizedBox(width: 8),
                            Expanded(child: says),
                          ],
                        ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: Motion.of(context, Motion.state),
                  curve: Motion.enter,
                  child: Icon(
                    FLucideIcons.chevronDown,
                    size: 18,
                    color: colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return RowMotion(
      open: open,
      onOpening: onOpening,
      builder: (context, motion) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(expanded: open, child: header),
          if (motion.open > 0)
            ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: motion.open,
                child: IgnorePointer(
                  ignoring: !open,
                  child: ExcludeSemantics(
                    excluding: !open,
                    child: Opacity(
                      opacity: motion.openParts,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 14),
                        child: child,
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
}

/// The movements to swipe through, the likely ones first.
class _MovementStrip extends StatelessWidget {
  const _MovementStrip({
    required this.listed,
    required this.ticked,
    required this.onPress,
    required this.onAll,
  });

  final List<MovementPattern> listed;
  final List<MovementPattern> ticked;
  final ValueChanged<MovementPattern> onPress;
  final VoidCallback onAll;

  static const double _gap = 8;
  static const double _margin = 14;

  /// The least a tile takes, and how much of the next one shows.
  static const double _least = 100;
  static const double _peek = 0.4;

  @override
  Widget build(BuildContext context) {
    // Large text needs wider tiles for the same words.
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final least = _least * scale.clamp(1, 1.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth - _margin;
            final whole = ((room - _peek * least) / (least + _gap))
                .floor()
                .clamp(1, listed.length);
            final width = (room - _gap * whole) / (whole + _peek);
            return SizedBox(
              height: MovementTile.heightOf(context, listed, width),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: _margin),
                itemCount: listed.length,
                separatorBuilder: (_, _) => const SizedBox(width: _gap),
                itemBuilder: (_, i) => SizedBox(
                  width: width,
                  child: MovementTile(
                    pattern: listed[i],
                    ticked: ticked.contains(listed[i]),
                    onPress: () => onPress(listed[i]),
                  ),
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(_margin, 10, _margin, 0),
          child: FButton(
            variant: .outline,
            size: .sm,
            mainAxisSize: .min,
            onPress: onAll,
            child: const Text('All movements'),
          ),
        ),
      ],
    );
  }
}

class _EquipmentChips extends StatelessWidget {
  const _EquipmentChips({required this.ticked, required this.onPress});

  final Set<Equipment> ticked;
  final ValueChanged<Equipment> onPress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final item in Equipment.values)
            OptionChip(
              label: item.displayName,
              selected: ticked.contains(item),
              onPress: () => onPress(item),
            ),
        ],
      ),
    ),
  );
}

class _CountedIn extends StatelessWidget {
  const _CountedIn({
    required this.timed,
    required this.note,
    required this.onChange,
  });

  final bool timed;
  final String note;

  /// Null once sets were logged.
  final ValueChanged<bool>? onChange;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (onChange case final onChange?) ...[
            SegmentedControl<bool>(
              segments: const [Segment(false, 'Reps'), Segment(true, 'Time')],
              value: timed,
              onChange: onChange,
              height: 38,
            ),
            const SizedBox(height: 6),
          ],
          Text(
            note,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// The field for setup and cues, behind a button until it is wanted.
class _Description extends StatelessWidget {
  const _Description({
    required this.controller,
    required this.shown,
    required this.onAdd,
  });

  final TextEditingController controller;
  final bool shown;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => AnimatedSwap(
    child: shown
        ? Padding(
            key: const ValueKey('field'),
            padding: const EdgeInsets.only(top: 8),
            child: FTextField(
              control: FTextFieldControl.managed(controller: controller),
              label: const Text('Description'),
              hint: 'Setup, grip, cues',
              // Only one just asked for.
              autofocus: controller.text.isEmpty,
              inputFormatters: [TextLimitFormatter(maxDescriptionLength)],
              minLines: 2,
              maxLines: null,
              keyboardType: TextInputType.multiline,
            ),
          )
        : Align(
            key: const ValueKey('button'),
            alignment: AlignmentDirectional.centerStart,
            child: FButton(
              variant: .ghost,
              mainAxisSize: .min,
              prefix: const Icon(FLucideIcons.messageSquare),
              onPress: onAdd,
              child: const Text('Add a description'),
            ),
          ),
  );
}

/// Shown while a new exercise has the name of one there is, or nearly: open
/// that one, or add the machine that was meant to it.
class _ExistingExercise extends StatelessWidget {
  const _ExistingExercise({
    required this.exercise,
    required this.isSame,
    required this.onOpen,
    required this.onAddMachine,
  });

  final Exercise exercise;

  /// Its name is the very same, so a second one cannot be made.
  final bool isSame;
  final VoidCallback onOpen;

  /// Null for an exercise whose weights are the same everywhere.
  final VoidCallback? onAddMachine;

  @override
  Widget build(BuildContext context) => ItemCard(
    divider: .full,
    children: <FItem>[
      FItem(
        prefix: const Icon(FLucideIcons.dumbbell),
        title: wrappingText(
          isSame
              ? 'You already have this exercise'
              : 'You may already have this',
        ),
        subtitle: wrappingText(
          '${exercise.title}: ${exerciseSubtitle(exercise)}',
        ),
        suffix: const Icon(FLucideIcons.chevronRight),
        onPress: onOpen,
      ),
      if (onAddMachine != null)
        FItem(
          prefix: const Icon(FLucideIcons.plus),
          title: wrappingText('Add a machine to it'),
          subtitle: wrappingText(
            'On a different machine? Each keeps its own weights, and they '
            'still convert.',
          ),
          onPress: onAddMachine,
        ),
    ],
  );
}
