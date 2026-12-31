import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/exercise_picker_page.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/exercises/widgets/variant_sheet.dart';

/// The sheet that adds or edits a graph: which exercise, and what to
/// measure. The graph names itself from both, and the range lives on the
/// graphs, so there is nothing else to fill in.
abstract final class GraphEditor {
  static Future<GraphConfig?> show(
    BuildContext context, {
    GraphConfig? initial,
    required List<Exercise> exercises,
    bool Function(int exerciseId, int? variantId)? isAssisted,
  }) => showEditSheet<GraphConfig>(
    context,
    builder: (_) => _GraphSheet(
      initial: initial,
      exercises: exercises,
      isAssisted: isAssisted,
    ),
  );
}

class _GraphSheet extends StatefulWidget {
  const _GraphSheet({
    this.initial,
    required this.exercises,
    required this.isAssisted,
  });

  final GraphConfig? initial;
  final List<Exercise> exercises;

  /// Whether an exercise, or its variant, was only ever done with help.
  final bool Function(int exerciseId, int? variantId)? isAssisted;

  @override
  State<_GraphSheet> createState() => _GraphSheetState();
}

class _GraphSheetState extends State<_GraphSheet> {
  late Exercise? _exercise = _exerciseOf(widget.initial?.exerciseId);
  late GraphMetric _metric = widget.initial?.metric ?? GraphMetric.best1rm;
  late int? _variantId = _variantIn(_exercise, widget.initial?.variantId);
  bool _missingExercise = false;
  bool _picking = false;

  /// [id], or the first of [exercise]'s variants; null when there is nothing
  /// to choose.
  static int? _variantIn(Exercise? exercise, int? id) =>
      exercise == null ||
          exercise.variants.length < 2 ||
          !convertsAcrossGyms(exercise)
      ? null
      : (variantById(exercise, id) ?? exercise.variants.first).id;

  Exercise? _exerciseOf(int? id) {
    for (final exercise in widget.exercises) {
      if (exercise.id == id) return exercise;
    }
    return null;
  }

  Future<void> _pickExercise() async {
    if (_picking) return;
    _picking = true;
    try {
      final picked = await pushTo<Exercise>(
        context,
        ExercisePickerPage(selectedId: _exercise?.id),
      );
      if (!mounted || picked == null) return;
      setState(() {
        if (picked.id != _exercise?.id) _variantId = _variantIn(picked, null);
        _exercise = picked;
        _missingExercise = false;
        _fitMetric(picked);
      });
    } finally {
      _picking = false;
    }
  }

  Future<void> _pickVariant(Exercise exercise) async {
    final options = await variantsWithLastTime(context, exercise);
    if (!mounted) return;
    final picked = await showVariantSheet(
      context,
      exercise: exercise,
      options: options,
      selected: options
          .where((option) => option.variantId == _variantId)
          .firstOrNull,
      adds: false,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _variantId = picked.variantId;
      _fitMetric(exercise);
    });
  }

  bool _isAssisted(Exercise? exercise) =>
      exercise != null &&
      (widget.isAssisted?.call(exercise.id, _variantId) ?? false);

  /// A timed exercise has its own measure, and only that one; an assisted one
  /// has no volume.
  void _fitMetric(Exercise exercise) => _metric = GraphConfig(
    exerciseId: exercise.id,
    metric: _metric,
  ).fitting(timed: exercise.timed, assisted: _isAssisted(exercise)).metric;

  void _save() {
    final exercise = _exercise;
    if (exercise == null) {
      setState(() => _missingExercise = true);
      return;
    }
    Navigator.of(context).pop(
      GraphConfig(
        exerciseId: exercise.id,
        metric: _metric,
        variantId: _variantId,
      ),
    );
  }

  /// What the graph is of: its name beside [label], and under it in large
  /// text, which leaves half a name beside it.
  FItem _choice(
    String label,
    String value, {
    bool chosen = true,
    required VoidCallback onPress,
  }) {
    final name = NameText(
      value,
      style: chosen
          ? null
          : TextStyle(color: context.theme.colors.mutedForeground),
    );
    final tight = isTightOf(context);
    return FItem(
      title: Text(label),
      subtitle: tight ? name : null,
      details: tight ? null : name,
      suffix: const AppIcon(FLucideIcons.chevronRight),
      onPress: onPress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final adding = widget.initial == null;
    final assisted = _isAssisted(_exercise);
    return EditSheet(
      title: adding ? 'Add graph' : 'Edit graph',
      actionLabel: adding ? 'Add graph' : 'Save',
      onAction: _save,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ItemCard(
            children: <FItemMixin>[
              _choice(
                'Exercise',
                _exercise?.title ?? 'Choose one',
                chosen: _exercise != null,
                onPress: _pickExercise,
              ),
              if (_exercise case final exercise? when _variantId != null)
                _choice(
                  'Variant',
                  variantById(exercise, _variantId)?.name ?? '',
                  onPress: () => _pickVariant(exercise),
                ),
            ],
          ),
          if (_missingExercise)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Text(
                'Choose the exercise to graph',
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.error,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Measure',
            style: theme.typography.body.sm.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ItemCard(
            divider: .full,
            children: <FItemMixin>[
              for (final metric in graphMetrics)
                if (metric.fits(
                  timed: _exercise?.timed ?? false,
                  assisted: assisted,
                ))
                  FItem(
                    selected: metric == _metric,
                    semanticsInMutuallyExclusiveGroup: true,
                    title: Text(
                      graphMetricLabel(metric, assisted: assisted),
                      style: metric == _metric
                          ? const TextStyle(fontWeight: FontWeight.w600)
                          : null,
                    ),
                    subtitle: Text(
                      graphMetricDescription(metric, assisted: assisted),
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(height: 1.35),
                    ),
                    suffix: metric == _metric
                        ? const AppIcon(FLucideIcons.check)
                        : const SizedBox(width: 16),
                    onPress: () => setState(() => _metric = metric),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
