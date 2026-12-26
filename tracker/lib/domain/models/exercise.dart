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
