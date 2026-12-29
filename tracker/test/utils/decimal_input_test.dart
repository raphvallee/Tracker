import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/utils/decimal_input.dart';

void main() {
  group('parseDecimal', () {
    test('truncates beyond two places and never rounds', () {
      expect(parseDecimal('3.555'), 3.55);
      expect(parseDecimal('12.345'), 12.34);
      expect(parseDecimal('0.999'), 0.99);
    });

    test('reads a typed comma as a decimal point and trims spaces', () {
      expect(parseDecimal('3,25'), 3.25);
      expect(parseDecimal('  7  '), 7);
    });

    test('more digits than a number holds are not a number', () {
      expect(parseDecimal('9' * 400), isNull);
    });

    test('rejects a minus sign unless negatives are allowed', () {
      expect(parseDecimal('-5'), isNull);
      expect(parseDecimal('-5', allowNegative: true), -5);
      expect(parseDecimal('-.5', allowNegative: true), -0.5);
      expect(parseDecimal('-12.345', allowNegative: true), -12.34);
    });
  });
}
