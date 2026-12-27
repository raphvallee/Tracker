import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// One machine of a movement: an exercise, and which of its machines.
typedef MovementMachine = ({int exerciseId, MachineSlot slot});

/// What a weight on one machine of [movement] comes to on the others, across
/// exercises: a chest press on another, and roughly on an incline press.
///
/// Two exercises share no strength curve, so this is a rougher guess than a
/// machine's own factor. It only answers "about how much do I put on": it is
/// never stored, and never reaches a PR, a graph or a suggestion.
class MovementWeights {
  MovementWeights._(
    this._exercises,
    this._gyms,
    this.machines,
    this._reference,
    this._estimates,
  );

  /// Measures every machine and cable of [movement] in [sessions] against
  /// the most used one. When a workout used several only the first counts:
  /// the ones after it were done tired.
  factory MovementWeights.of(
    MovementPattern movement, {
    required Iterable<Exercise> exercises,
    required List<Gym> gyms,
    required List<WorkoutSession> sessions,
    DateTime? now,
    bool effectiveReps = false,
  }) {
    final byId = {
      for (final exercise in exercises)
        if (exercise.movementPatterns.contains(movement) &&
            convertsAcrossGyms(exercise))
          exercise.id: exercise,
    };
    final measured = measureAcrossExercises(
      byId,
      sessions,
      now: now,
      effectiveReps: effectiveReps,
    );
    final machines = <MovementMachine>[
      for (final exercise in byId.values) ...[
        for (final machine in exercise.machines)
          (exerciseId: exercise.id, slot: (machineId: machine.id, gymId: null)),
        for (final machine in measured.uses.keys)
          if (machine.exerciseId == exercise.id &&
              machine.slot.machineId == null)
            machine,
      ],
    ];
    int uses(MovementMachine machine) => measured.uses[machine] ?? 0;
    return MovementWeights._(
      byId,
      gyms,
      [
        for (final machine in machines)
          // A gym that is gone, or none: there is no telling which it was.
          if (_isThere(byId[machine.exerciseId]!, gyms, machine.slot)) machine,
      ]..sort((a, b) => uses(b).compareTo(uses(a))),
      measured.reference,
      measured.estimates,
    );
  }

  static bool _isThere(Exercise exercise, List<Gym> gyms, MachineSlot slot) {
    if (machineById(exercise, slot.machineId) case final machine?) {
      return machine.gymId == null ||
          gyms.any((gym) => gym.id == machine.gymId);
    }
    return slot.gymId == null
        ? gyms.isEmpty
        : gyms.any((gym) => gym.id == slot.gymId);
  }

  final Map<int, Exercise> _exercises;
  final List<Gym> _gyms;

  /// Every machine to convert between, the most used first.
  final List<MovementMachine> machines;
  final MovementMachine? _reference;
  final Map<MovementMachine, FactorEstimate> _estimates;

  Exercise exerciseOf(MovementMachine machine) =>
      _exercises[machine.exerciseId]!;

  /// [kilograms] on [from] as kilograms on [to]; null while either is not
  /// measured. Two machines of one exercise go by its own factors, as they
  /// do everywhere else.
  double? convert(
    double kilograms, {
    required MovementMachine from,
    required MovementMachine to,
  }) {
    if (from == to) return kilograms;
    if (from.exerciseId == to.exerciseId) {
      return machineWeight(
        _gyms,
        exerciseOf(from),
        kilograms,
        from: from.slot,
        to: to.slot,
      );
    }
    final times = _factorOf(from);
    final over = _factorOf(to);
    return times == null || over == null ? null : kilograms * times / over;
  }

  double? _factorOf(MovementMachine machine) =>
      machine == _reference ? 1 : _estimates[machine]?.factor;
}
