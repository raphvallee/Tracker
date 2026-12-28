import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_name.dart';

void main() {
  final names = ExerciseNames(seedExercises());

  test('a name says what the exercises like it agree on', () {
    const row = MovementPattern.row;
    const curl = MovementPattern.bicepsCurl;
    const press = MovementPattern.chestPress;
    const hinge = MovementPattern.hipHinge;
    const barbell = Equipment.barbell;
    const dumbbell = Equipment.dumbbell;
    const cable = Equipment.cable;
    for (final (name, movement, equipment, primary) in [
      ('Paused Dumbbell Row', row, dumbbell, Muscle.lats),
      ('Incline cable curl', curl, cable, Muscle.biceps),
      // Shorthand, one word for two, and a typo.
      ('DB RDL', hinge, dumbbell, Muscle.hamstrings),
      ('Paused benchpress', press, barbell, Muscle.chest),
      ('Paused barbel row', row, barbell, Muscle.lats),
      // The bar is not for the traps, nor this curl for the biceps.
      ('Trap bar deadlift', hinge, barbell, Muscle.glutes),
      ('Hamstring curl', MovementPattern.kneeFlexion, null, Muscle.hamstrings),
    ]) {
      final read = names.read(name);
      expect(read.movements, [movement], reason: name);
      expect(read.primary, contains(primary), reason: name);
      if (equipment != null) {
        expect(read.equipment, {equipment}, reason: name);
      }
    }
  });

  test('what no exercise can tell stays empty', () {
    for (final name in ['', 'Sled Drag', 'Hammer', 'Landmine press', 'Neck']) {
      final read = names.read(name);
      expect(read.movements, isEmpty, reason: name);
      expect(read.primary, isEmpty, reason: name);
    }
    // Only what it is done on.
    expect(names.read('Cable thing').equipment, {Equipment.cable});
  });
}
