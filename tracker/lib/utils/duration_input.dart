/// Typed times for timed sets (a plank). Digits fill in from the right, as
/// on a microwave: 4, 5 is 0:45 and 1, 3, 0 is 1:30.
library;

import 'package:flutter/services.dart';

/// The longest hold a set can log: three hours.
const double maximumHoldSeconds = 3 * 60 * 60;

/// The digits a time holds: "h:mm:ss".
const _maximumDigits = 5;

/// The time the digits in [text] spell, filled in from the right: "130" is
/// "1:30", "5" is "0:05" and "90" is "0:90" (read as a minute and a half).
/// Empty without any, or with zeros only.
String spellDuration(String text) {
  var digits = text
      .replaceAll(RegExp('[^0-9]'), '')
      .replaceFirst(RegExp('^0+'), '');
  if (digits.isEmpty) return '';
  if (digits.length > _maximumDigits) {
    digits = digits.substring(0, _maximumDigits);
  }
  digits = digits.padLeft(3, '0');
  final seconds = digits.substring(digits.length - 2);
  final rest = digits.substring(0, digits.length - 2);
  return rest.length > 2
      ? '${rest.substring(0, rest.length - 2)}:'
            '${rest.substring(rest.length - 2)}:$seconds'
      : '$rest:$seconds';
}

/// The seconds in [text], or null when it holds no time.
double? parseDuration(String text) {
  final spelled = spellDuration(text);
  if (spelled.isEmpty) return null;
  return spelled
      .split(':')
      .fold<double>(0, (total, part) => total * 60 + int.parse(part));
}

/// Validates a typed hold: a time from 1 second to [maximumHoldSeconds].
String? requiredDuration(
  String? value, {
  String msg = 'Type a time up to 3 hours',
}) {
  final seconds = parseDuration(value ?? '');
  return seconds != null && seconds >= 1 && seconds <= maximumHoldSeconds
      ? null
      : msg;
}

/// Keeps a time field spelled as a time while it is typed in.
class DurationInputFormatter extends TextInputFormatter {
  const DurationInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = spellDuration(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
