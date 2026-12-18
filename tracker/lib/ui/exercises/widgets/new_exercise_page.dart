import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_picker_page.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/utils/form_validators.dart';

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
  final Set<Equipment> _equipment = {Equipment.bodyweight};
  bool _timed = false;

  String? _duplicateError;
  bool _saving = false;
  bool _saveAttempted = false;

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
    _title.addListener(() {
      if (_duplicateError != null) setState(() => _duplicateError = null);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _duplicateError = null;
      _saveAttempted = true;
    });
    if (!_formKey.currentState!.validate()) return;

    final repo = RepositoryScope.maybeOf(context);
    final name = _title.text.trim();
    final duplicate = await repo?.exercises.getByTitle(
      name,
      excludeId: widget.exercise?.id,
    );
    if (duplicate != null) {
      setState(() => _duplicateError = '"${duplicate.title}" already exists.');
      _formKey.currentState!.validate();
      return;
    }

    setState(() => _saving = true);
    final exercise =
        widget.exercise ??
        Exercise(title: name, primaryMuscle: const [], equipment: const []);
    exercise
      ..title = name
      ..description = _description.text.trim().isEmpty
          ? null
          : _description.text.trim()
      ..primaryMuscle = _primary.toList()
      ..secondaryMuscle = _secondary.isEmpty ? null : _secondary.toList()
      ..equipment = _equipment.isEmpty
          ? [Equipment.bodyweight]
          : _equipment.toList()
      ..movementPatterns = _movements
      ..timed = _timed;
    // Error-surfacing contract for writes (mirrors session_detail_page): a
    // failed save keeps the form open with the Save button restored, and the
    // failure is toasted once. Without this the _saving flag would never
    // reset and the form would be stuck.
    try {
      if (repo != null) {
        final id = await repo.exercises.put(exercise);
        exercise.id = id;
      }
      if (!mounted) return;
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
    if (picked != null && mounted) setState(() => _movements = picked);
  }

  Future<void> _delete() async {
    final exercise = widget.exercise!;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;

    final splitCount = await repo.splits.countReferencingSplits(exercise.id);
    final sessionCount = await repo.sessions.countLoggingSessions(exercise.id);
    if (!mounted) return;

    final referenced = splitCount + sessionCount > 0;
    final confirmed = await askInSheet(
      context,
      title: referenced
          ? '${exercise.title} is in use'
          : 'Delete ${exercise.title}?',
      message: referenced
          ? 'It is in ${plural('split', splitCount)} and '
                '${plural('logged workout', sessionCount)}. Remove it from '
                'those first to delete it.'
          : "It leaves your exercises. This can't be undone.",
      confirmLabel: referenced ? null : 'Delete exercise',
      cancelLabel: referenced ? 'Close' : 'Keep exercise',
      tone: ConfirmTone.destructive,
    );
    if (confirmed == true) {
      await repo.exercises.delete(exercise.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: widget.exercise == null ? 'New Exercise' : 'Edit Exercise',
          actionButton: _saving ? null : (title: 'Save', onPressed: _save),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              keyboardClearanceOf(context),
            ),
            child: MaxWidth(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    FTextFormField(
                      control: FTextFieldControl.managed(controller: _title),
                      label: const Text('Name'),
                      validator: (v) => _duplicateError ?? requiredText(v),
                    ),
                    const SizedBox(height: 16),
                    FTextFormField(
                      control: FTextFieldControl.managed(
                        controller: _description,
                      ),
                      label: const Text('Description (optional)'),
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
                          subtitle: wrappingText(
                            'Each set is held for a time, like a plank, '
                            'with a weight if you add one',
                          ),
                          suffix: FSwitch(
                            value: _timed,
                            onChange: (value) => setState(() => _timed = value),
                          ),
                          onPress: () => setState(() => _timed = !_timed),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _MuscleSelectGroup(
                      label: 'Primary muscles',
                      selected: _primary,
                      validator: (selected) =>
                          selected == null || selected.isEmpty
                          ? 'Pick at least one target muscle'
                          : null,
                      onChange: (sel) {
                        setState(
                          () => _primary
                            ..clear()
                            ..addAll(sel),
                        );
                        if (_saveAttempted) {
                          _formKey.currentState?.validate();
                        }
                      },
                    ),
                    _MuscleSelectGroup(
                      label: 'Secondary muscles (optional)',
                      selected: _secondary,
                      onChange: (sel) => setState(
                        () => _secondary
                          ..clear()
                          ..addAll(sel),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Equipment', style: context.theme.typography.body.sm),
                    const SizedBox(height: 8),
                    _EquipmentSelectGroup(
                      selected: _equipment,
                      onChange: (sel) => setState(
                        () => _equipment
                          ..clear()
                          ..addAll(sel),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (widget.exercise != null) ...[
                      FButton(
                        variant: .outline,
                        onPress: _saving ? null : _delete,
                        child: const Text('Delete exercise'),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MuscleSelectGroup extends StatelessWidget {
  const _MuscleSelectGroup({
    required this.label,
    required this.selected,
    required this.onChange,
    this.validator,
  });

  final String label;
  final Set<Muscle> selected;
  final ValueChanged<Set<Muscle>> onChange;
  final FormFieldValidator<Set<Muscle>>? validator;

  @override
  Widget build(BuildContext context) {
    return FSelectGroup<Muscle>(
      style: _tallRows,
      label: Text(label),
      control: FMultiValueControl<Muscle>.lifted(
        value: selected,
        onChange: onChange,
      ),
      validator: validator,
      children: [
        for (final m in Muscle.values)
          FSelectGroupItemMixin.checkbox(
            value: m,
            label: Text(m.scientificName),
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
