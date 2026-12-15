import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/ui/core/ui/decimal_input_formatter.dart';

TextEditingValue _edit(
  DecimalInputFormatter formatter,
  String oldText,
  String newText,
) {
  return formatter.formatEditUpdate(
    TextEditingValue(
      text: oldText,
      selection: TextSelection.collapsed(offset: oldText.length),
    ),
    TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    ),
  );
}

void main() {
  final reps = DecimalInputFormatter();
  final weight = DecimalInputFormatter(allowNegative: true);

  group('DecimalInputFormatter (reps)', () {
    test('truncates a pasted value to its longest valid prefix', () {
      expect(_edit(reps, '', '12.345').text, '12.34');
      expect(_edit(reps, '', '3.5x').text, '3.5');
    });

    test('reads a typed comma as a decimal point', () {
      expect(_edit(reps, '3', '3,5').text, '3.5');
    });
  });

  group('DecimalInputFormatter (weight)', () {
    test('accepts a leading minus sign, including a lone one', () {
      expect(_edit(weight, '', '-').text, '-');
      expect(_edit(weight, '', '-20').text, '-20');
      expect(_edit(weight, '', '-.5').text, '-.5');
    });
  });
}
