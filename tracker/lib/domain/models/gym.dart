import 'package:isar_community/isar.dart';

part 'gym.g.dart';

@collection
class Gym {
  Gym({
    required this.name,
    this.description,
    this.isPrimary = false,
    this.order = -1,
    this.perExerciseMultipliers = const [],
    this.machineSetups = const [],
    this.unavailableExercises = const [],
  });

  Id id = Isar.autoIncrement;
  String name;
  String? description;
  bool isPrimary;
  int order;

  /// A factor per machine or cable exercise, only ever estimated from
  /// workouts here and at the primary gym. Each machine has its own: two
  /// gyms' machines share no ratio, so a machine without a row here has no
  /// factor at all (see `gym_equivalence.dart`).
  List<GymExerciseMultiplier> perExerciseMultipliers;

  /// How each machine is set up here (seat 4, pad 2), one per machine.
  List<GymMachineSetup> machineSetups;

  /// The exercises (by id) that cannot be done here: a machine this gym
  /// does not have. Not a factor or a setup, so any exercise can be listed.
  List<int> unavailableExercises;
}

@embedded
class GymExerciseMultiplier {
  GymExerciseMultiplier({
    this.exerciseId = 0,
    this.multiplier = 1.0,
    this.samples = 0,
    this.spread = 0,
  });

  int exerciseId;

  double multiplier;

  /// The workouts here [multiplier] came from.
  int samples;

  /// How far those workouts typically sit from [multiplier].
  double spread;
}

@embedded
class GymMachineSetup {
  GymMachineSetup({this.exerciseId = 0, this.note = '', this.machineId});

  int exerciseId;

  /// Which of the exercise's machines; null for the one that has no name, or
  /// that had none (`ExerciseMachine.earlier`).
  int? machineId;
  String note;
}
