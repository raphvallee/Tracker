import 'package:isar_community/isar.dart';

import 'movement_pattern.dart';
import 'muscle.dart';

export 'movement_pattern.dart';

part 'exercise.g.dart';

/// What a set or row naming an exercise that is gone is called: its id would
/// mean nothing to the person.
const unknownExerciseName = 'Exercise';

@collection
class Exercise {
  Exercise({
    required this.title,
    required this.primaryMuscle,
    required this.equipment,
    this.description,
    this.secondaryMuscle,
    this.movementPatterns = const [],
    this.timed = false,
    this.machines = const [],
    this.variants = const [],
  });

  Id id = Isar.autoIncrement;
  String title;
  String? description;
  @enumerated
  List<Muscle> primaryMuscle;
  @enumerated
  List<Muscle>? secondaryMuscle;
  @enumerated
  List<Equipment> equipment;

  /// The movements it can stand for in a split day; none when it fits none.
  @Enumerated(EnumType.name)
  List<MovementPattern> movementPatterns;

  /// Its sets are held for a time (a plank), not done for reps: each set's
  /// [WorkoutSet.reps] holds the seconds, its weight is optional (0 without
  /// one). Set in the exercise's editor.
  bool timed;

  /// The machines it is done on, when the person tells them apart: two leg
  /// presses in one gym, or a plate-loaded and a stack chest press. Empty
  /// while every gym has one, which then needs no name.
  List<ExerciseMachine> machines;

  /// The ways its machines move that the person tells apart by feel. Weights
  /// compare within one, never between two. Empty while they all feel alike.
  List<ExerciseVariant> variants;
}

/// One way an exercise moves, by the person's own judgment. A machine names
/// it by [id] ([ExerciseMachine.variantId]), and so does a split's row.
@embedded
class ExerciseVariant {
  ExerciseVariant({this.id = 0, this.name = ''});

  /// Unique within its exercise.
  int id;
  String name;
}

/// One machine an exercise is done on. Sets name it by [id]
/// (`WorkoutSet.machineId`).
@embedded
class ExerciseMachine {
  ExerciseMachine({
    this.id = 0,
    this.name = '',
    this.loading,
    this.gymId,
    this.variantId,
    this.earlier = false,
    this.isBaseline = false,
    this.factor,
    this.samples = 0,
    this.spread = 0,
  });

  /// Unique within its exercise.
  int id;

  /// A brand or a nickname: "Hammer Strength". Empty for the one that only
  /// stands for a variant at its gym.
  String name;

  /// How it is loaded; null when the person never said.
  @Enumerated(EnumType.name)
  MachineLoading? loading;

  /// The gym it stands in; null when it was added with no gym saved, and
  /// then it can be picked at every gym.
  int? gymId;

  /// Which of the exercise's variants it is; null while there are none.
  int? variantId;

  /// Whether it also stands for the sets logged at [gymId] before this
  /// exercise had machines there.
  bool earlier;

  /// Whether the exercise's other machines, of its variant when it has
  /// some, are measured against this one.
  bool isBaseline;

  /// Baseline kilograms per kilogram here, only ever estimated from logged
  /// workouts; null until it is measured (see `gym_equivalence.dart`).
  double? factor;

  /// The workouts [factor] came from.
  int samples;

  /// How far those workouts typically sit from [factor].
  double spread;
}

enum MachineLoading {
  stack('Weight stack'),
  plates('Plates'),
  cable('Cable');

  const MachineLoading(this.label);

  final String label;
}

enum Equipment {
  dumbbell(displayName: 'Dumbbell'),
  barbell(displayName: 'Barbell'),
  machine(displayName: 'Machine'),
  bodyweight(displayName: 'Bodyweight'),
  cable(displayName: 'Cable');

  const Equipment({required this.displayName});

  final String displayName;
}
