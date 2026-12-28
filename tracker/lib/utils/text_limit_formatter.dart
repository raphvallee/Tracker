import 'package:flutter/services.dart';
import 'package:tracker/domain/models/plan_limits.dart';

/// Stops a field at [maxLength] characters, or at none when null, and refuses
/// a paste with a character, or a text, larger than any real one (see
/// [clipText]), whose layout would freeze the app.
class TextLimitFormatter extends LengthLimitingTextInputFormatter {
  TextLimitFormatter([super.maxLength]);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final value = super.formatEditUpdate(oldValue, newValue);
    final text = value.text;
    // Its characters are counted: only their size is checked, together and
    // each. A word that is still being composed may go past [maxLength].
    final most = (maxLength ?? text.length) * maxUnitsPerCharacter;
    return text.length <= most &&
            clipText(text, text.length).length == text.length
        ? value
        : oldValue;
  }
}
