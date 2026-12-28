import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// One row of [showVariantSheet].
class VariantOption {
  const VariantOption({
    required this.variantId,
    this.machineId,
    this.title = '',
    this.detail,
    this.weight,
  });

  /// Null for any.
  final int? variantId;

  /// The machine it is at the gym asked about, when there is one.
  final int? machineId;
  final String title;
  final String? detail;
  final String? weight;
}

/// Asks which of [exercise]'s variants it is among [options], the
/// [selected] one checked, or while it [adds] for the name of a new one. Null
/// when closed, also by [more], a last row that does something else.
Future<VariantOption?> showVariantSheet(
  BuildContext context, {
  required Exercise exercise,
  required List<VariantOption> options,
  required VariantOption? selected,
  String title = 'Which variant?',
  String? gymName,
  String? footer,
  ({IconData icon, String title, VoidCallback onPress})? more,
  bool adds = true,
  bool live = false,
}) => showFSheet<VariantOption>(
  context: context,
  side: .btt,
  useRootNavigator: true,
  mainAxisMaxRatio: 0.85,
  builder: (sheetContext) {
    final theme = sheetContext.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    return SheetSurface(
      scrollable: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(_at(exercise, gymName), style: muted),
          const SizedBox(height: 14),
          ItemCard(
            divider: .full,
            children: <FItem>[
              for (final option in options)
                FItem(
                  key: ValueKey(
                    'variant-${option.variantId}-${option.machineId}',
                  ),
                  prefix: Icon(
                    identical(option, selected)
                        ? FLucideIcons.circleCheck
                        : FLucideIcons.circle,
                    color: identical(option, selected) && live
                        ? TrackerAccents.of(sheetContext).live
                        : null,
                  ),
                  title: Text(option.title, overflow: TextOverflow.ellipsis),
                  subtitle: switch (option.detail) {
                    final detail? => wrappingText(detail),
                    null => null,
                  },
                  suffix: switch (option.weight) {
                    final weight? => Text(
                      weight,
                      style: theme.typography.body.sm.copyWith(
                        color: theme.colors.mutedForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    null => null,
                  },
                  selected: identical(option, selected),
                  onPress: () => Navigator.of(sheetContext).pop(option),
                ),
              if (adds)
                FItem(
                  prefix: const Icon(FLucideIcons.plus),
                  title: const Text('New variant'),
                  onPress: () async {
                    final id = await showNewVariantSheet(
                      sheetContext,
                      exercise: exercise,
                      gymName: gymName,
                    );
                    if (id != null && sheetContext.mounted) {
                      Navigator.of(sheetContext)
                          .pop(VariantOption(variantId: id));
                    }
                  },
                ),
              if (more != null)
                FItem(
                  prefix: Icon(more.icon),
                  title: Text(more.title, overflow: TextOverflow.ellipsis),
                  onPress: () {
                    more.onPress();
                    Navigator.of(sheetContext).pop();
                  },
                ),
            ],
          ),
          if (footer case final footer?) ...[
            const SizedBox(height: 12),
            Text(footer, style: muted),
          ],
        ],
      ),
    );
  },
);

/// [exercise]'s variants, each with what was last done on it, at any gym.
Future<List<VariantOption>> variantsWithLastTime(
  BuildContext context,
  Exercise exercise,
) async {
  final repo = RepositoryScope.maybeOf(context);
  final last = await Future.wait([
    for (final variant in exercise.variants)
      repo?.sessions.getPreviousPerformanceWhere(
            exercise,
            (slot) => variantOf(exercise, slot)?.id == variant.id,
          ) ??
          Future<PreviousPerformance?>.value(),
  ]);
  if (!context.mounted) return const [];
  return [
    for (final (i, variant) in exercise.variants.indexed)
      VariantOption(
        variantId: variant.id,
        title: variant.name,
        detail: switch ((last[i], last[i]?.topSet(timed: exercise.timed))) {
          (final last?, final top?) =>
            'Last ${setLabel(context, top.weight, top.reps, timed: exercise.timed)}, '
                '${dayLabel(last.date, dateFormatOf(context))}',
          _ => 'Not trained yet',
        },
      ),
  ];
}

String _at(Exercise exercise, String? gymName) =>
    gymName == null ? exercise.title : '${exercise.title} at $gymName';

/// Asks for the name of a new variant of [exercise], adds it and gives back
/// its id; null when the sheet is closed without one.
Future<int?> showNewVariantSheet(
  BuildContext context, {
  required Exercise exercise,
  String? gymName,
}) => showEditSheet<int>(
  context,
  builder: (_) => VariantNameSheet(exercise: exercise, gymName: gymName),
);

/// Renames [variant] of [exercise], or removes it.
Future<void> showEditVariantSheet(
  BuildContext context, {
  required Exercise exercise,
  required ExerciseVariant variant,
}) => showEditSheet<void>(
  context,
  builder: (_) => VariantNameSheet(exercise: exercise, variant: variant),
);

class VariantNameSheet extends StatefulWidget {
  const VariantNameSheet({
    super.key,
    required this.exercise,
    this.variant,
    this.gymName,
  });

  final Exercise exercise;

  /// The one renamed; null for a new one.
  final ExerciseVariant? variant;
  final String? gymName;

  @override
  State<VariantNameSheet> createState() => _VariantNameSheetState();
}

class _VariantNameSheetState extends State<VariantNameSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.variant?.name ?? nextVariantName(widget.exercise),
  );

  /// The workouts that become the first variant; null until counted.
  int? _workouts;
  bool _didLoad = false;
  bool _busy = false;

  bool get _isFirst =>
      widget.variant == null && widget.exercise.variants.isEmpty;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    if (_isFirst) unawaited(_count());
  }

  Future<void> _count() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final count = await repo.sessions.countLoggingSessions(widget.exercise.id);
    if (mounted) setState(() => _workouts = count);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? _nameError(String? value) {
    final missing = requiredText(value);
    if (missing != null) return missing;
    final name = normalizedName(value!);
    final taken =
        (_isFirst && name == normalizedName(firstVariantName)) ||
        widget.exercise.variants.any(
          (variant) =>
              variant.id != widget.variant?.id &&
              normalizedName(variant.name) == name,
        );
    return taken ? 'There is one called that already.' : null;
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final repo = RepositoryScope.maybeOf(context);
    final navigator = Navigator.of(context);
    if (repo == null) return navigator.pop();
    _busy = true;
    final name = _name.text.trim();
    try {
      if (widget.variant case final variant?) {
        await repo.exercises.renameVariant(
          widget.exercise.id,
          variant.id,
          name,
        );
        if (mounted) navigator.pop();
        return;
      }
      final id = await repo.exercises.addVariant(
        widget.exercise.id,
        name: name,
        // Sets of the running workout are in no saved one yet.
        unsavedAt:
            context.read<WorkoutCubit?>()?.state.unnamedAt(
              widget.exercise.id,
            ) ??
            const {},
      );
      if (mounted) navigator.pop(id);
      measureInBackground(repo);
    } catch (error, stackTrace) {
      _failed(error, stackTrace);
    }
  }

  Future<void> _remove(ExerciseVariant variant) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null || _busy) return;
    final navigator = Navigator.of(context);
    final workout = context.read<WorkoutCubit?>()?.state;
    final own = [
      for (final machine in widget.exercise.machines)
        if (machine.variantId == variant.id) machine,
    ];
    final running =
        workout != null &&
        own.any(
          (machine) =>
              workout.usesMachine(widget.exercise.id, machine.id) ||
              (machine.earlier &&
                  workout
                      .unnamedAt(widget.exercise.id)
                      .contains(machine.gymId)),
        );
    final removable =
        !running &&
        await repo.exercises.canRemoveVariant(widget.exercise.id, variant.id);
    if (!mounted) return;
    final confirmed = await askInSheet(
      context,
      title: removable
          ? 'Delete ${variant.name}?'
          : '${variant.name} is in use',
      message: removable
          ? 'It leaves ${widget.exercise.title}. No set was logged on it. A '
                'split that asks for it takes any variant instead.'
          : 'You logged sets on it, so it stays. You can move its gyms to '
                'another variant first.',
      confirmLabel: removable ? 'Delete variant' : null,
      cancelLabel: removable ? 'Keep variant' : 'Close',
      tone: ConfirmTone.destructive,
    );
    if (confirmed != true || !mounted) return;
    try {
      await repo.exercises.removeVariant(widget.exercise.id, variant.id);
      if (mounted) navigator.pop();
      measureInBackground(repo);
    } catch (error, stackTrace) {
      _failed(error, stackTrace);
    }
  }

  void _failed(Object error, StackTrace stackTrace) {
    AppLog.error('variant-sheet', error, stackTrace);
    _busy = false;
    if (!mounted) return;
    showFToast(
      context: context,
      title: const Text('Could not save the variant.'),
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final variant = widget.variant;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final workouts = _workouts;
    return EditSheet(
      title: variant == null ? 'New variant' : 'Rename variant',
      description: _at(widget.exercise, widget.gymName),
      actionLabel: variant == null ? 'Add variant' : 'Save',
      onAction: _save,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FTextFormField(
              control: FTextFieldControl.managed(controller: _name),
              label: const Text('Name'),
              inputFormatters: [TextLimitFormatter(maxNameLength)],
              validator: _nameError,
            ),
            if (variant == null) ...[
              const SizedBox(height: 12),
              Text(
                'Add one when it moves differently. Same feel but loaded '
                'differently is the same variant.',
                style: muted,
              ),
              if (_isFirst && workouts != null) ...[
                const SizedBox(height: 16),
                FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          workouts == 0
                              ? 'What you have now becomes $firstVariantName'
                              : 'Your ${plural('workout', workouts)} so far '
                                    '${workouts == 1 ? 'becomes' : 'become'} '
                                    '$firstVariantName',
                          style: theme.typography.body.sm.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (workouts > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Their weights, PRs and graph stay as they are.',
                            style: muted,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ] else ...[
              const SizedBox(height: 16),
              DestructiveButton(
                label: 'Delete variant',
                onPress: () => _remove(variant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Measures every machine again: which ones compare has changed. Nothing
/// waits for it.
void measureInBackground(TrackerRepository repo) => unawaited(
  refreshGymFactors(repo).catchError(
    (Object error, StackTrace stackTrace) =>
        AppLog.error('machine-factors', error, stackTrace),
  ),
);
