import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/session_summary.dart';

WorkoutSet _set(
  int exerciseId,
  double weight,
  double reps, {
  bool warmup = false,
  int order = 0,
}) => WorkoutSet(
  exerciseId: exerciseId,
  weight: weight,
  reps: reps,
  type: warmup ? SetType.warmup : SetType.working,
  order: order,
);

void main() {
  group('topSetOf', () {
    test('picks the heaviest working set, more reps among equals', () {
      final top = topSetOf([
        _set(1, 100, 3, warmup: true),
        _set(1, 80, 8),
        _set(1, 80, 9),
        _set(1, 75, 12),
      ]);
      expect(top?.weight, 80);
      expect(top?.reps, 9);
    });

    test('warm-ups are never the top set', () {
      expect(topSetOf([_set(1, 60, 8, warmup: true)]), isNull);
    });

    test('picks the longest hold of a timed exercise, not the heaviest', () {
      final top = topSetOf([_set(1, 10, 45), _set(1, 0, 75)], timed: true);
      expect(top?.reps, 75);
    });
  });

  test('working volume and set count leave warm-ups out', () {
    final sets = [
      _set(1, 60, 10, warmup: true),
      _set(1, 100, 5),
      _set(2, 20, 10),
    ];
    expect(workingVolumeOf(sets, timed: const {}).kilograms, 700);
    // A hold's reps are seconds: a weighted plank lifts nothing.
    expect(workingVolumeOf(sets, timed: const {2}).kilograms, 500);
    expect(workingSetCount(sets), 2);
  });
}
