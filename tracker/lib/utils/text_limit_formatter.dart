import 'package:flutter/services.dart';
import 'package:tracker/domain/models/plan_limits.dart';

/// Stops a field at [maxLength] characters, or at none when null, and refuses
/// a paste with a character larger than any real one (see [clipText]), whose
/// layout would freeze the app.
class TextLimitFormatter extends LengthLimitingTextInputFormatter {
  TextLimitFormatter([super.maxLength]);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final value = super.formatEditUpdate(oldValue, newValue);
    final text = value.text;
    // No text has more characters than units: only their size is checked.
    return clipText(text, text.length).length == text.length ? value : oldValue;
  }
}
