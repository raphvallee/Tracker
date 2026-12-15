import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

void main() {
  group('formatDecimal', () {
    test('keeps up to two decimal places without trailing zeros', () {
      expect(formatDecimal(82.5), '82.5');
      expect(formatDecimal(82.25), '82.25');
      expect(formatDecimal(3.55), '3.55');
      expect(formatDecimal(0.5), '0.5');
    });

    test('formats converted pound values to two places', () {
      expect(formatDecimal(176.3698), '176.37');
    });
  });

  group('formatReps', () {
    test('shows fractional reps with up to two places', () {
      expect(formatReps(3.5), '3.5');
      expect(formatReps(3.25), '3.25');
    });
  });
}
