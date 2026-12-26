import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/training_blocks.dart';

void main() {
  group('TrainingBlock json', () {
    test('bad input reads as null, never a crash', () {
      expect(TrainingBlock.tryFromJson(null), isNull);
      expect(TrainingBlock.tryFromJson('a block'), isNull);
      expect(TrainingBlock.tryFromJson(7), isNull);
      expect(TrainingBlock.tryFromJson({'name': 'No start'}), isNull);
      expect(TrainingBlock.tryFromJson({'start': 7}), isNull);
      expect(TrainingBlock.tryFromJson({'start': 'soon'}), isNull);
    });
  });

  group('currentBlockOf', () {
    test('latest started block wins regardless of input order; a future '
        'block is not current', () {
      final first = TrainingBlock(start: DateTime(2026, 1, 1));
      final second = TrainingBlock(start: DateTime(2026, 3, 1), name: 'Second');
      final future = TrainingBlock(start: DateTime(2027, 1, 1));
      final now = DateTime(2026, 6, 1);
      expect(currentBlockOf([second, first], now), second);
      expect(currentBlockOf([first, second], now), second);
      expect(currentBlockOf([first, future], now), first);
      expect(currentBlockOf([future], now), isNull);
    });
  });

  group('carriedOver', () {
    test('leaves an assisted weight and its date as they were', () {
      final before = PreviousPerformance(
        date: DateTime(2026, 10, 20),
        gymId: 3,
        sets: [
          WorkoutSet(exerciseId: 1, weight: -20, reps: 8, order: 0),
          // Not a loadable weight: rounding would take help away.
          WorkoutSet(exerciseId: 1, weight: -21, reps: 8, order: 1),
        ],
      );
      final carried = carriedOver(before, 10, unit: WeightUnit.pounds);

      expect(carried.sets.map((s) => s.weight), [-20, -21]);
      expect(carried.carryOverPercent, isNull);
    });

    test('scales weights in kg and copies the sets', () {
      final before = PreviousPerformance(
        date: DateTime(2026, 10, 20),
        gymId: 3,
        sets: [
          WorkoutSet(
            exerciseId: 1,
            weight: 60,
            reps: 8,
            type: SetType.warmup,
            order: 0,
            rpe: 6,
          ),
          WorkoutSet(exerciseId: 1, weight: 102, reps: 10, order: 1),
        ],
      );
      final carried = carriedOver(before, 80, unit: WeightUnit.kilograms);
      // 60 * 0.8 = 48 -> 47.5; 102 * 0.8 = 81.6 -> 82.5.
      expect(carried.sets.map((s) => s.weight), [47.5, 82.5]);
      expect(carried.sets.map((s) => s.reps), [
        8,
        10,
      ], reason: 'reps unchanged');
      expect(carried.sets.first.isWarmup, isTrue);
      expect(carried.sets.first.rpe, 6);
      expect(carried.carryOverPercent, 80);
      // The originals are not mutated.
      expect(before.sets.map((s) => s.weight), [60, 102]);
      expect(identical(carried.sets.first, before.sets.first), isFalse);
      expect(before.carryOverPercent, isNull);
    });
  });
}
