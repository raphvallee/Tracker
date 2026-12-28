import 'package:flutter/services.dart';
import 'package:tracker/domain/models/plan_limits.dart';

/// Stops a field at [maxLength] characters, or at none when null, and refuses
/// an edit that [clipText] would cut: a character larger than any real one,
/// whose layout would freeze the app, or more of the large ones than a text
/// of [maxLength] characters has.
class TextLimitFormatter extends LengthLimitingTextInputFormatter {
  TextLimitFormatter([super.maxLength]);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final value = super.formatEditUpdate(oldValue, newValue);
    final text = value.text;
    // Without a limit no text has more characters than units: only their
    // size is checked.
    final kept = clipText(text, maxLength ?? text.length);
    return kept.length == text.length ? value : oldValue;
  }
}
