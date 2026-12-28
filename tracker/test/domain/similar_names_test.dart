import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/similar_names.dart';

void main() {
  Exercise exercise(int id, String title, Equipment equipment, {bool? timed}) =>
      Exercise(
        title: title,
        primaryMuscle: const [],
        equipment: [equipment],
        timed: timed ?? false,
      )..id = id;

  for (final (here, there, alike) in [
    (
      ('Incline DB Press', Equipment.dumbbell),
      ('Incline Dumbbell Press', Equipment.dumbbell),
      true,
    ),
    (('OHP', Equipment.barbell), ('Overhead press', Equipment.barbell), true),
    (
      ('Lat Pulldown', Equipment.cable),
      ('Lat pull-down', Equipment.cable),
      true,
    ),
    (
      ('Tricep Pushdown', Equipment.cable),
      ('Triceps Pushdowns', Equipment.cable),
      true,
    ),
    // Its equipment says as much as its name.
    (
      ('Bench Press', Equipment.barbell),
      ('Barbell Bench Press', Equipment.barbell),
      true,
    ),
    (
      ('Bench Press', Equipment.barbell),
      ('Dumbbell Bench Press', Equipment.dumbbell),
      false,
    ),
    // A typo, but not a number and not another short word.
    (
      ('Romanian Deadlift', Equipment.barbell),
      ('Romainan Deadlift', Equipment.barbell),
      true,
    ),
    (
      ('Leg Press 1', Equipment.machine),
      ('Leg Press 2', Equipment.machine),
      false,
    ),
    (('Row', Equipment.cable), ('Rot', Equipment.cable), false),
  ]) {
    test('${here.$1} and ${there.$1}: ${alike ? 'alike' : 'not alike'}', () {
      final mine = SimilarNames([exercise(7, here.$1, here.$2)]);
      final found = mine.of(exercise(1, there.$1, there.$2), taken: const {});
      expect(found?.id, alike ? 7 : null);
      // Never one that is spoken for, or of the other kind.
      expect(
        mine.of(exercise(1, there.$1, there.$2), taken: const {7}),
        isNull,
      );
      expect(
        mine.of(exercise(1, here.$1, here.$2, timed: true), taken: const {}),
        isNull,
      );
    });
  }
}
