import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/movement_weights.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/step_button.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// The row on [exercise]'s page that converts a weight between the machines of
/// [movement], starting on the one of [variant].
FItem convertWeightItem(
  BuildContext context,
  Exercise exercise,
  MovementPattern movement, {
  ExerciseVariant? variant,
}) => FItem(
  prefix: const AppIcon(FLucideIcons.arrowRightLeft),
  title: const NameText('Convert a weight'),
  subtitle: wrappingText(
    variant == null
        ? 'Between every ${movement.label.toLowerCase()} machine'
        : 'From ${variant.name} to the machines it compares with',
  ),
  suffix: const AppIcon(FLucideIcons.chevronRight),
  onPress: () => pushTo<void>(
    context,
    MovementWeightsPage(
      movement: movement,
      exerciseId: exercise.id,
      variantId: variant?.id,
    ),
  ),
);

/// What a weight on one machine of [movement] is about on all the others. A
/// tap on one converts from it instead.
class MovementWeightsPage extends StatefulWidget {
  const MovementWeightsPage({
    super.key,
    required this.movement,
    this.exerciseId,
    this.variantId,
  });

  final MovementPattern movement;

  /// The exercise it is opened from: it starts on its machine.
  final int? exerciseId;

  /// The variant of [exerciseId] it is opened from, if the exercise has some.
  final int? variantId;

  @override
  State<MovementWeightsPage> createState() => _MovementWeightsPageState();
}

class _MovementWeightsPageState extends State<MovementWeightsPage>
    with DataRefresh {
  MovementWeights? _weights;
  List<Gym> _gyms = const [];
  MovementMachine? _from;

  /// The weight on [_from], in the unit shown.
  double? _shown;
  WeightUnit? _unit;
  bool _started = false;
  bool _failed = false;

  /// Numbers the reads: only the newest one is shown.
  int _reads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final unit = weightUnitOf(context);
    if (_unit case final before? when before != unit) {
      final kilograms = before.toKilograms(_shown ?? 0);
      _shown = unit.fromKilograms(roundToLoad(kilograms, unit));
    }
    _unit = unit;
    if (_started) return;
    _started = true;
    refreshData();
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final read = ++_reads;
    final List<Exercise> exercises;
    final List<Gym> gyms;
    final List<WorkoutSession> sessions;
    try {
      (exercises, gyms, sessions) = await (
        repo.exercises.getAll(),
        repo.gyms.getAll(),
        repo.sessions.getAll(),
      ).wait;
    } catch (error, stackTrace) {
      AppLog.error('movement-weights', error, stackTrace);
      if (mounted && read == _reads) setState(() => _failed = true);
      return;
    }
    if (!mounted || read != _reads) return;
    final weights = MovementWeights.of(
      widget.movement,
      exercises: exercises,
      gyms: gyms,
      sessions: sessions,
    );
    setState(() {
      _failed = false;
      _weights = weights;
      _gyms = gyms;
      if (!weights.machines.contains(_from)) {
        final own = weights.machines.where(
          (machine) => machine.exerciseId == widget.exerciseId,
        );
        _from =
            own
                .where(
                  (machine) =>
                      variantOf(
                        weights.exerciseOf(machine),
                        machine.slot,
                      )?.id ==
                      widget.variantId,
                )
                .firstOrNull ??
            own.firstOrNull ??
            weights.machines.firstOrNull;
      }
      _shown ??= weightUnitOf(context) == WeightUnit.kilograms ? 50 : 100;
    });
  }

  double get _step => weightUnitOf(context) == WeightUnit.kilograms ? 2.5 : 5;

  void _stepBy(int direction) => setState(
    () => _shown = ((_shown ?? 0) + direction * _step).clamp(_step, 1000),
  );

  /// Converts from [machine], starting at what the weight now comes to there.
  void _convertFrom(MovementMachine machine, double? kilograms) => setState(() {
    _from = machine;
    if (kilograms == null) return;
    final unit = weightUnitOf(context);
    _shown = unit
        .fromKilograms(roundToLoad(kilograms, unit))
        .clamp(_step, 1000);
  });

  /// A named machine by its name, else by the exercise it is for.
  String _nameOf(MovementWeights weights, MovementMachine machine) {
    final exercise = weights.exerciseOf(machine);
    final name = machineById(exercise, machine.slot.machineId)?.name ?? '';
    return name.isEmpty ? exercise.title : name;
  }

  /// The exercise a named one is a machine of, its variant, how it is loaded
  /// and where it stands.
  String _detailOf(MovementWeights weights, MovementMachine machine) {
    final exercise = weights.exerciseOf(machine);
    final named = machineById(exercise, machine.slot.machineId);
    String? gym;
    for (final other in _gyms) {
      if (other.id == (named?.gymId ?? machine.slot.gymId)) gym = other.name;
    }
    return [
      if (named != null && named.name.isNotEmpty) exercise.title,
      ?variantOf(exercise, machine.slot)?.name,
      ?named?.loading?.label.toLowerCase(),
      ?gym,
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final weights = _weights;
    final from = _from;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: '${widget.movement.label} machines'),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          sliver: SliverToBoxAdapter(
            child: MaxWidth(
              child: weights == null
                  ? _failed
                        ? LoadError(what: 'your machines', onRetry: refreshData)
                        : const SizedBox.shrink()
                  : from == null
                  ? _empty(context)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (_failed) ...[
                          LoadError(
                            what: 'your machines',
                            stale: true,
                            onRetry: refreshData,
                          ),
                          const SizedBox(height: 12),
                        ],
                        _source(context, weights, from),
                        const SizedBox(height: 20),
                        if (weights.targetsOf(from).isEmpty)
                          Text(
                            'Log another machine of this movement to compare '
                            'it with this one.',
                            style: muted,
                          )
                        else ...[
                          Text(
                            'Is about',
                            style: theme.typography.body.md.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _targets(context, weights, from),
                          const SizedBox(height: 12),
                          Text(
                            'Estimated only from workouts you logged. Tap a '
                            'machine to convert from it. Free weights are not '
                            'converted.',
                            style: muted,
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 32),
    child: Text(
      'Log a ${widget.movement.label.toLowerCase()} on a machine or a cable '
      'first. Free weights are the same everywhere, so they need no '
      'converting.',
      textAlign: TextAlign.center,
      style: context.theme.typography.body.sm.copyWith(
        color: context.theme.colors.mutedForeground,
      ),
    ),
  );

  /// The weight to convert, and the machine it is on.
  Widget _source(
    BuildContext context,
    MovementWeights weights,
    MovementMachine from,
  ) {
    final theme = context.theme;
    final unit = weightUnitOf(context).symbol;
    final name = _nameOf(weights, from);
    final value = '${formatDecimal(_shown ?? 0)} $unit';
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            StepRow(
              what: 'weight',
              onStep: _stepBy,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  value,
                  maxLines: 1,
                  style: theme.typography.body.xl3.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'on $name',
              textAlign: TextAlign.center,
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              _detailOf(weights, from),
              textAlign: TextAlign.center,
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _targets(
    BuildContext context,
    MovementWeights weights,
    MovementMachine from,
  ) {
    final theme = context.theme;
    final unit = weightUnitOf(context);
    final kilograms = unit.toKilograms(_shown ?? 0);
    final others = weights.targetsOf(from);
    return ItemCard(
      divider: .full,
      children: <FItem>[
        for (final machine in others)
          () {
            final there = weights.convert(kilograms, from: from, to: machine);
            final weight = there == null
                ? null
                : Text(
                    '≈ ${formatWeight(context, roundToLoad(there, unit))}',
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colors.foreground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
            final detail = wrappingText(
              [
                _detailOf(weights, machine),
                if (there == null)
                  'Not measured yet'
                else if (machine.exerciseId != from.exerciseId)
                  'Another exercise, so a rougher estimate',
              ].join('\n'),
            );
            // Beside the name in large text the weight leaves the machine a
            // word a line: it goes under the name, before what the machine
            // is.
            final under = isTightOf(context) && weight != null;
            return FItem(
              key: ValueKey(machine),
              title: NameText(_nameOf(weights, machine)),
              subtitle: under
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[weight, detail],
                    )
                  : detail,
              suffix: under ? null : weight,
              onPress: () => _convertFrom(machine, there),
            );
          }(),
      ],
    );
  }
}
