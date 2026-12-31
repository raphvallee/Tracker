import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/gym_picker.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

import 'variant_sheet.dart';

/// The icon of a machine wherever one is named.
const machineIcon = FLucideIcons.weight;

/// The machines [ids] name of [exercise], each once in that order: "Life
/// Fitness, then Hammer Strength". Null when they name none.
String? machinesUsedLabel(Exercise? exercise, Iterable<int?> ids) {
  if (exercise == null) return null;
  final names = {
    for (final id in ids)
      if (machineById(exercise, id) case final machine?)
        exercise.variants.isEmpty
            ? machineNameOf(exercise, machine)
            : machineLabel(exercise, machine),
  };
  return names.isEmpty ? null : names.join(', then ');
}

/// "Hammer Strength, plates": a machine with how it is loaded. With variants
/// it is the variant that counts: "Variant 2", and the machine only where
/// its gym has two of that variant.
String machineLabel(Exercise exercise, ExerciseMachine machine) {
  final variant = variantById(exercise, machine.variantId);
  if (variant == null) {
    return [
      machineNameOf(exercise, machine),
      if (machine.loading case final loading?) loading.label.toLowerCase(),
    ].join(', ');
  }
  final alone = !exercise.machines.any(
    (other) =>
        other.id != machine.id &&
        other.variantId == machine.variantId &&
        other.gymId == machine.gymId,
  );
  return [
    variant.name,
    if (!alone && machine.name.isNotEmpty) machine.name,
  ].join(', ');
}

/// Adds a machine to [exercise] and gives back its id; null when the sheet is
/// closed without one. It stands at [gymId]; with [picksGym] the sheet asks
/// where. [loggedEarlier] says that sets of the running workout, or of a
/// draft, were done there without one. With variants it is one of
/// [variantId].
Future<int?> showAddMachineSheet(
  BuildContext context, {
  required Exercise exercise,
  required int? gymId,
  bool picksGym = false,
  bool loggedEarlier = false,
  int? variantId,
}) => showEditSheet<int>(
  context,
  builder: (_) => MachineSheet(
    exercise: exercise,
    gymId: gymId,
    picksGym: picksGym,
    loggedEarlier: loggedEarlier,
    variantId: variantId,
  ),
);

/// Renames [machine] of [exercise], says how it is loaded, or removes it.
Future<void> showEditMachineSheet(
  BuildContext context, {
  required Exercise exercise,
  required ExerciseMachine machine,
}) => showEditSheet<void>(
  context,
  builder: (_) =>
      MachineSheet(exercise: exercise, gymId: machine.gymId, machine: machine),
);

class MachineSheet extends StatefulWidget {
  const MachineSheet({
    super.key,
    required this.exercise,
    required this.gymId,
    this.machine,
    this.picksGym = false,
    this.loggedEarlier = false,
    this.variantId,
  });

  final Exercise exercise;
  final int? gymId;

  /// The one edited; null for a new one.
  final ExerciseMachine? machine;
  final bool picksGym;
  final bool loggedEarlier;

  /// The variant a new one is.
  final int? variantId;

  @override
  State<MachineSheet> createState() => _MachineSheetState();
}

class _MachineSheetState extends State<MachineSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.machine?.name);
  late MachineLoading? _loading = widget.machine == null
      ? (widget.exercise.equipment.contains(Equipment.machine)
            ? MachineLoading.stack
            : MachineLoading.cable)
      : widget.machine!.loading;
  late int? _gymId = widget.gymId;
  List<Gym> _gyms = const [];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _gyms = RepositoryScope.maybeOf(context)?.gyms.getAllSync() ?? const [];
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _gymName {
    for (final gym in _gyms) {
      if (gym.id == _gymId) return gym.name;
    }
    return null;
  }

  String? _nameError(String? value) {
    final missing = requiredText(value);
    if (missing != null) return missing;
    final name = normalizedName(value!);
    final taken = widget.exercise.machines.any(
      (machine) =>
          machine.id != widget.machine?.id &&
          machine.gymId == _gymId &&
          normalizedName(machine.name) == name,
    );
    return taken ? 'There is one called that here already.' : null;
  }

  Future<void> _pickGym() async {
    final picked = await showGymPicker(
      context,
      _gyms,
      title: 'Where is it?',
      currentId: _gymId,
      live: false,
    );
    if (picked is! Gym || !mounted) return;
    setState(() {
      _gymId = picked.id;
      if (!_gyms.any((gym) => gym.id == picked.id)) _gyms = [..._gyms, picked];
    });
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return Navigator.of(context).pop();
    _busy = true;
    final name = _name.text.trim();
    try {
      if (widget.machine case final machine?) {
        await repo.exercises.updateMachine(
          widget.exercise.id,
          machine.id,
          name: name,
          loading: _loading,
        );
        if (mounted) closeOwnRoute(context);
        return;
      }
      final id = await repo.exercises.addMachine(
        widget.exercise.id,
        name: name,
        loading: _loading,
        gymId: _gymId,
        variantId: widget.variantId,
        loggedEarlier: widget.loggedEarlier,
      );
      if (mounted) closeOwnRoute(context, id);
      measureInBackground(repo);
    } catch (error, stackTrace) {
      _failed(error, stackTrace);
    }
  }

  Future<void> _remove(ExerciseMachine machine) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null || _busy) return;
    // Sets of the running workout are in no saved session yet.
    final workout = context.read<WorkoutCubit?>()?.state;
    final removable =
        !(workout?.usesMachine(widget.exercise.id, machine.id) ?? false) &&
        await repo.exercises.canRemoveMachine(widget.exercise.id, machine.id);
    final name = machineNameOf(widget.exercise, machine);
    if (!mounted) return;
    final confirmed = await askInSheet(
      context,
      title: removable ? 'Delete $name?' : '$name is in use',
      message: removable
          ? 'It leaves ${widget.exercise.title}. No set was logged on it.'
          : 'You logged sets on it, so it stays: they would no longer say '
                'which machine they were done on.',
      confirmLabel: removable ? 'Delete machine' : null,
      cancelLabel: removable ? 'Keep machine' : 'Close',
      tone: ConfirmTone.destructive,
    );
    if (confirmed != true || !mounted) return;
    try {
      await repo.exercises.removeMachine(widget.exercise.id, machine.id);
      if (mounted) closeOwnRoute(context);
      measureInBackground(repo);
    } catch (error, stackTrace) {
      _failed(error, stackTrace);
    }
  }

  void _failed(Object error, StackTrace stackTrace) {
    AppLog.error('machine-sheet', error, stackTrace);
    _busy = false;
    if (!mounted) return;
    showFailureToast(context, 'Could not save the machine.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final machine = widget.machine;
    final gymName = _gymName;
    return EditSheet(
      title: machine == null ? 'Add machine' : 'Edit machine',
      description: gymName == null || widget.picksGym
          ? widget.exercise.title
          : '${widget.exercise.title} at $gymName',
      actionLabel: machine == null ? 'Add machine' : 'Save',
      onAction: _save,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Loads with', style: theme.typography.body.sm),
            const SizedBox(height: 8),
            SegmentedControl<MachineLoading?>(
              segments: [
                for (final loading in MachineLoading.values)
                  Segment(loading, loading.label),
              ],
              value: _loading,
              onChange: (loading) => setState(() => _loading = loading),
            ),
            const SizedBox(height: 16),
            FTextFormField(
              control: FTextFieldControl.managed(controller: _name),
              label: const Text('Brand or nickname'),
              hint: 'Technogym',
              inputFormatters: [TextLimitFormatter(maxNameLength)],
              validator: _nameError,
            ),
            if (widget.picksGym && _gyms.isNotEmpty) ...[
              const SizedBox(height: 16),
              ItemCard(
                children: <FItem>[
                  FItem(
                    prefix: const AppIcon(FLucideIcons.mapPin),
                    title: NameText(gymName ?? 'Choose a gym'),
                    subtitle: const Text('Gym'),
                    suffix: const AppIcon(FLucideIcons.chevronRight),
                    onPress: _pickGym,
                  ),
                ],
              ),
            ],
            if (machine == null) ...[
              const SizedBox(height: 12),
              Text(
                'It keeps its own weights. The app works out how it compares '
                'from the workouts you log.',
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
              DestructiveButton(
                label: 'Delete machine',
                onPress: () => _remove(machine),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// How [machine] compares with [exercise]'s others, in a row: what
/// [reference] on it counts as, or how it gets measured.
String machineFactorLabel(
  Exercise exercise,
  List<Gym> gyms,
  ExerciseMachine machine, {
  required String Function(double kilograms) weight,
  required double reference,
  required double Function(double kilograms) round,
}) {
  final factor = machineFactorOf(exercise, gyms, (
    machineId: machine.id,
    gymId: null,
  ));
  final baseline = machinePlaceOf(
    exercise,
    gyms,
    baselineSlotOf(exercise, gyms, variantId: machine.variantId),
  );
  return switch (factor.source) {
    FactorSource.home =>
      exercise.variants.isEmpty
          ? 'Your most used one, the others compare with it'
          : 'The other gyms compare with it',
    FactorSource.estimated =>
      '${weight(reference)} here counts as '
          '${weight(round(reference * factor.value))}',
    FactorSource.unknown =>
      baseline == null
          ? 'Not measured yet'
          : 'Not measured yet. Log it between two workouts '
                '${baseline.phrase}.',
  };
}
