import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/muscle.dart';

void main() {
  test('built-in exercises agree with their movements and muscles', () {
    final library = seedExercises();

    for (final exercise in library) {
      final primary = exercise.primaryMuscle;
      expect(
        primary.toSet().intersection({...?exercise.secondaryMuscle}),
        isEmpty,
        reason: '${exercise.title}: primary and secondary',
      );
      for (final movement in exercise.movementPatterns) {
        expect(
          primary.map((muscle) => Muscle.muscleToGroup[muscle]),
          contains(movement.group),
          reason: '${exercise.title}: ${movement.label}',
        );
      }
    }
    // No movement fits these; any other exercise needs one.
    expect(
      [
        for (final e in library)
          if (e.movementPatterns.isEmpty) e.title,
      ],
      ['Front Raise', 'Wrist Curl', "Farmer's Walk"],
    );
  });
}
