import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';
import 'package:tracker/ui/exercises/widgets/machine_sheet.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/form_validators.dart';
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

class NewExercisePage extends StatefulWidget {
  const NewExercisePage({super.key, this.exercise});

  final Exercise? exercise;

  @override
  State<NewExercisePage> createState() => _NewExercisePageState();
}

class _NewExercisePageState extends State<NewExercisePage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();

  List<MovementPattern> _movements = const [];
  final Set<Muscle> _primary = {};
  final Set<Muscle> _secondary = {};

  /// The muscles ticked or unticked by hand: picking a movement leaves them
  /// as they are.
  final Set<Muscle> _ownPrimary = {};
  final Set<Muscle> _ownSecondary = {};
  final Set<Equipment> _equipment = {Equipment.bodyweight};
  bool _timed = false;

  /// It has logged sets, whose numbers are seconds or reps by [_timed].
  bool _timedLocked = false;
  bool _didCheck = false;

  String? _duplicateError;
  bool _saving = false;
  bool _saveAttempted = false;

  /// The form as it opened.
  late final _Values _opened;

  /// Whether the page, as last built, asks before it closes.
  bool _asks = false;

  @override
  void initState() {
    super.initState();
    final exercise = widget.exercise;
    if (exercise != null) {
      _title.text = exercise.title;
      _description.text = exercise.description ?? '';
      _movements = exercise.movementPatterns;
      _timed = exercise.timed;
      _primary.addAll(exercise.primaryMuscle);
      _secondary.addAll(exercise.secondaryMuscle ?? const []);
      _equipment
        ..clear()
        ..addAll(exercise.equipment);
    }
    _opened = _values;
    _title.addListener(() {
      if (_duplicateError != null) setState(() => _duplicateError = null);
      _lookUp();
    });
    _title.addListener(_onTyped);
    _description.addListener(_onTyped);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didCheck) return;
    _didCheck = true;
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
    _description.dispose();
    super.dispose();
  }

  /// Builds the page only when typing makes the form differ, or agree again.
  void _onTyped() {
    if (_changes.isNotEmpty != _asks) setState(() {});
  }

  _Values get _values => (
    title: _title.text.trim(),
    description: _description.text.trim(),
    movements: [..._movements],
    timed: _timed,
    primary: {..._primary},
    secondary: _shownSecondary,
    equipment: {..._equipment},
  );

  /// What leaving the form drops, a row for each field.
  List<ConfirmRow> get _changes {
    final now = _values;
    final was = _opened;
    String or(String text, String none) => text.isEmpty ? none : text;
    String muscles(Set<Muscle> ticked) => or(
      [
        for (final muscle in Muscle.muscleToGroup.keys)
          if (ticked.contains(muscle)) muscleLabel(muscle),
      ].join(', '),
      'None',
    );
    String movements(List<MovementPattern> picked) =>
        or(picked.map((m) => m.label).join(', '), 'None');
    String equipment(Set<Equipment> ticked) => or(
      [
        for (final item in Equipment.values)
          if (ticked.contains(item)) item.displayName,
      ].join(', '),
      'None',
    );
    return [
      if (now.title != was.title)
        ConfirmRow('Name', before: or(now.title, 'Empty'), after: was.title),
      // Can be paragraphs long, so it is only named.
      if (now.description != was.description)
        const ConfirmRow('Description', detail: 'As it was saved'),
      if (!listEquals(now.movements, was.movements))
        ConfirmRow(
          'Movement',
          before: movements(now.movements),
          after: movements(was.movements),
        ),
      if (now.timed != was.timed)
        ConfirmRow(
          'Timed',
          before: now.timed ? 'On' : 'Off',
          after: was.timed ? 'On' : 'Off',
        ),
      if (!setEquals(now.primary, was.primary))
        ConfirmRow(
          'Primary muscles',
          before: muscles(now.primary),
          after: muscles(was.primary),
        ),
      if (!setEquals(now.secondary, was.secondary))
        ConfirmRow(
          'Secondary muscles',
          before: muscles(now.secondary),
          after: muscles(was.secondary),
        ),
      if (!setEquals(now.equipment, was.equipment))
        ConfirmRow(
          'Equipment',
          before: equipment(now.equipment),
          after: equipment(was.equipment),
        ),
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

  /// Every exercise by its name in small letters: typing one says so at once.
  Map<String, Exercise>? _library;

  /// The one that already has the name typed for a new one.
  Exercise? _existing;

  void _lookUp() {
    if (widget.exercise != null) return;
    final library = _library ??= {
      for (final exercise
          in RepositoryScope.maybeOf(context)?.exercises.getAllSync() ??
              const <Exercise>[])
        exercise.title.trim().toLowerCase(): exercise,
    };
    final existing = library[_title.text.trim().toLowerCase()];
    if (existing?.id != _existing?.id) setState(() => _existing = existing);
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

  /// The secondary muscles that count. One that is also primary stays in
  /// [_secondary], so unticking it as primary brings it back.
  Set<Muscle> get _shownSecondary => _secondary.difference(_primary);

  Future<void> _save() async {
    // The button is disabled only from the next frame on.
    if (_saving) return;
    setState(() {
      _duplicateError = null;
      _saveAttempted = true;
    });
    if (!_formKey.currentState!.validate()) return;

    final repo = RepositoryScope.maybeOf(context);
    final name = _title.text.trim();
    // A name left as it was is not checked: two stored exercises may already
    // share it, and editing either must still save.
    final old = widget.exercise?.title;
    final renamed = old == null || normalizedName(old) != normalizedName(name);
    final wasTimed = widget.exercise?.timed;
    final flipped = wasTimed != null && wasTimed != _timed;
    setState(() => _saving = true);
    Exercise? duplicate;
    var locked = false;
    Exercise? stored;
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
        stored = await repo?.exercises.getById(saved.id);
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
      final title = duplicate!.title;
      setState(() => _duplicateError = '"$title" already exists.');
      _formKey.currentState!.validate();
      return;
    }

    final target = retargetFor(context, from: wasTimed ?? _timed, to: _timed);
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
      ..description = _description.text.trim().isEmpty
          ? null
          : _description.text.trim()
      ..primaryMuscle = _primary.toList()
      ..secondaryMuscle = _shownSecondary.isEmpty
          ? null
          : _shownSecondary.toList()
      ..equipment = _equipment.isEmpty
          ? [Equipment.bodyweight]
          : _equipment.toList()
      ..movementPatterns = _movements
      ..timed = _timed
      ..machines = (stored ?? widget.exercise)?.machines ?? const []
      ..variants = (stored ?? widget.exercise)?.variants ?? const [];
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

  /// What the Timed row says: what the switch is, why it is locked, or what
  /// flipping it does to the plans.
  String _timedNote(BuildContext context) {
    if (_timedLocked) {
      return 'Cannot be changed: its logged sets would be read wrong';
    }
    final saved = widget.exercise?.timed;
    final target = saved == null
        ? null
        : retargetFor(context, from: saved, to: _timed);
    return target == null
        ? 'Each set is held for a time, like a plank, with a weight if you '
              'add one'
        : 'Planned sets change to ${target.describe(timed: _timed)}';
  }

  Future<void> _pickMovements() async {
    final picked = await pushTo<List<MovementPattern>>(
      context,
      MovementPickerPage(
        title: 'Movement',
        initial: _movements,
        allowNone: true,
        actionLabel: (_) => 'Done',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _movements = picked;
      _fillMuscles();
    });
    if (_saveAttempted) {
      // The muscle fields take their new values in the next build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _formKey.currentState?.validate();
      });
    }
  }

  /// Ticks the muscles the movements work and unticks those they no longer
  /// do, all but the ones set by hand. Only for a new exercise: a saved one
  /// keeps its muscles.
  void _fillMuscles() {
    if (widget.exercise != null) return;
    final worked = musclesWorkedBy(_movements);
    _primary
      ..removeWhere((m) => !_ownPrimary.contains(m))
      ..addAll(worked.primary.difference(_ownPrimary));
    _secondary
      ..removeWhere((m) => !_ownSecondary.contains(m))
      ..addAll(worked.secondary.difference(_ownSecondary).difference(_primary));
  }

  /// "From Chest press: mid chest": what the movements filled in of
  /// [selected], whose ticks may be off screen. Null when nothing.
  String? _filledNote(
    Set<Muscle> worked,
    Set<Muscle> selected,
    Set<Muscle> own,
  ) {
    if (widget.exercise != null) return null;
    final filled = [
      for (final m in Muscle.muscleToGroup.keys)
        if (worked.contains(m) && selected.contains(m) && !own.contains(m))
          muscleLabel(m).toLowerCase(),
    ];
    if (filled.isEmpty) return null;
    return 'From ${_movements.map((m) => m.label).join(', ')}: '
        '${filled.join(', ')}';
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
          ? 'It leaves your library. This cannot be undone.'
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

  /// The lists of muscles and equipment, as last built.
  final KeptParts _kept = KeptParts();

  /// What is ticked in [selected], a set that changes in place.
  static String _ticked(Set<Enum> selected) =>
      selected.map((value) => value.name).join(' ');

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
      child: _form(context),
    );
  }

  Widget _form(BuildContext context) {
    final worked = musclesWorkedBy(_movements);
    final primaryNote = _filledNote(worked.primary, _primary, _ownPrimary);
    final secondaryNote = _filledNote(
      worked.secondary,
      _shownSecondary,
      _ownSecondary,
    );
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: widget.exercise == null ? 'New exercise' : 'Edit exercise',
          actionButton: _saving ? null : (title: 'Save', onPressed: _save),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: MaxWidth(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    FTextFormField(
                      control: FTextFieldControl.managed(controller: _title),
                      label: const Text('Name'),
                      inputFormatters: [TextLimitFormatter(maxNameLength)],
                      validator: (v) => _duplicateError ?? requiredText(v),
                    ),
                    AnimatedReveal(
                      child: switch (_existing) {
                        final existing? => Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _ExistingExercise(
                            exercise: existing,
                            onOpen: () => _openExisting(existing),
                            onAddMachine: convertsAcrossGyms(existing)
                                ? () => _addMachineTo(existing)
                                : null,
                          ),
                        ),
                        null => null,
                      },
                    ),
                    const SizedBox(height: 16),
                    FTextFormField(
                      control: FTextFieldControl.managed(
                        controller: _description,
                      ),
                      label: const Text('Description (optional)'),
                      inputFormatters: [
                        TextLimitFormatter(maxDescriptionLength),
                      ],
                      minLines: 1,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                    ),
                    const SizedBox(height: 16),
                    Text('Movement', style: context.theme.typography.body.sm),
                    const SizedBox(height: 8),
                    ItemCard(
                      children: <FItem>[
                        FItem(
                          title: wrappingText(
                            _movements.isEmpty
                                ? 'None'
                                : _movements.map((m) => m.label).join(', '),
                          ),
                          subtitle: wrappingText(
                            'Offers this exercise where a split day plans '
                            'the movement',
                          ),
                          suffix: const Icon(FLucideIcons.chevronRight),
                          onPress: _pickMovements,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ItemCard(
                      children: <FItem>[
                        FItem(
                          title: const Text('Timed'),
                          subtitle: wrappingText(_timedNote(context)),
                          suffix: FSwitch(
                            value: _timed,
                            enabled: !_timedLocked,
                            onChange: (value) => setState(() => _timed = value),
                          ),
                          onPress: _timedLocked
                              ? null
                              : () => setState(() => _timed = !_timed),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    LaterFrame(
                      frames: 1,
                      child: _kept.part(
                        'primary',
                        [primaryNote, _ticked(_primary)],
                        () => _MuscleSelectGroup(
                          label: 'Primary muscles',
                          note: primaryNote,
                          selected: _primary,
                          validator: (selected) =>
                              selected == null || selected.isEmpty
                              ? 'Choose at least one primary muscle'
                              : null,
                          onChange: (sel) {
                            setState(() {
                              _ownPrimary.addAll(_changed(_primary, sel));
                              _primary
                                ..clear()
                                ..addAll(sel);
                            });
                            if (_saveAttempted) {
                              _formKey.currentState?.validate();
                            }
                          },
                        ),
                      ),
                    ),
                    LaterFrame(
                      frames: 2,
                      child: _kept.part(
                        'secondary',
                        [
                          secondaryNote,
                          _ticked(_shownSecondary),
                          _ticked(_primary),
                        ],
                        () => _MuscleSelectGroup(
                          label: 'Secondary muscles (optional)',
                          note: secondaryNote,
                          selected: _shownSecondary,
                          taken: _primary,
                          onChange: (sel) => setState(() {
                            _ownSecondary.addAll(
                              _changed(_shownSecondary, sel),
                            );
                            _secondary
                              ..removeWhere((m) => !_primary.contains(m))
                              ..addAll(sel);
                          }),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Equipment', style: context.theme.typography.body.sm),
                    const SizedBox(height: 8),
                    LaterFrame(
                      frames: 3,
                      child: _kept.part(
                        'equipment',
                        [_ticked(_equipment)],
                        () => _EquipmentSelectGroup(
                          selected: _equipment,
                          onChange: (sel) => setState(
                            () => _equipment
                              ..clear()
                              ..addAll(sel),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (widget.exercise != null) ...[
                      DestructiveButton(
                        label: 'Delete exercise',
                        onPress: _saving ? null : _delete,
                      ),
                      const SizedBox(height: 24),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        const KeyboardRoom(),
      ],
    );
  }
}

Set<Muscle> _changed(Set<Muscle> before, Set<Muscle> after) =>
    before.difference(after).union(after.difference(before));

class _MuscleSelectGroup extends StatelessWidget {
  const _MuscleSelectGroup({
    required this.label,
    required this.selected,
    required this.onChange,
    this.note,
    this.validator,
    this.taken = const {},
  });

  final String label;

  /// Under the label: where its ticks come from.
  final String? note;
  final Set<Muscle> selected;
  final ValueChanged<Set<Muscle>> onChange;
  final FormFieldValidator<Set<Muscle>>? validator;

  /// Ticked in the other list: a muscle is primary or secondary, not both.
  final Set<Muscle> taken;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final note = this.note;
    return FSelectGroup<Muscle>(
      style: _tallRows,
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label),
          AnimatedReveal(
            child: note == null
                ? null
                : Text(
                    note,
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
          ),
        ],
      ),
      control: FMultiValueControl<Muscle>.lifted(
        value: selected,
        onChange: onChange,
      ),
      validator: validator,
      children: [
        for (final m in Muscle.muscleToGroup.keys)
          FSelectGroupItemMixin.checkbox(
            value: m,
            label: Text(muscleLabel(m)),
            description: taken.contains(m)
                ? const Text('Already primary')
                : null,
            enabled: !taken.contains(m),
          ),
      ],
    );
  }
}

/// Checkbox rows 44 px high that touch: the room around a row is inside its
/// tap target, not a gap between two.
const FSelectGroupStyleDelta _tallRows = .delta(
  itemPadding: .value(EdgeInsets.zero),
  checkboxStyle: .delta(
    trailingLabelStyle: .delta(
      labelPadding: .value(EdgeInsetsDirectional.fromSTEB(8, 10, 0, 10)),
      childPadding: .value(EdgeInsets.symmetric(vertical: 10)),
    ),
  ),
);

class _EquipmentSelectGroup extends StatelessWidget {
  const _EquipmentSelectGroup({required this.selected, required this.onChange});

  final Set<Equipment> selected;
  final ValueChanged<Set<Equipment>> onChange;

  @override
  Widget build(BuildContext context) {
    return FSelectGroup<Equipment>(
      style: _tallRows,
      control: FMultiValueControl<Equipment>.lifted(
        value: selected,
        onChange: onChange,
      ),
      children: [
        for (final e in Equipment.values)
          FSelectGroupItemMixin.checkbox(value: e, label: Text(e.displayName)),
      ],
    );
  }
}

/// Shown while a new exercise has the name of one there is: open that one, or
/// add the machine that was meant to it.
class _ExistingExercise extends StatelessWidget {
  const _ExistingExercise({
    required this.exercise,
    required this.onOpen,
    required this.onAddMachine,
  });

  final Exercise exercise;
  final VoidCallback onOpen;

  /// Null for an exercise whose weights are the same everywhere.
  final VoidCallback? onAddMachine;

  @override
  Widget build(BuildContext context) => ItemCard(
    divider: .full,
    children: <FItem>[
      FItem(
        prefix: const Icon(FLucideIcons.dumbbell),
        title: wrappingText('You already have this exercise'),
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
