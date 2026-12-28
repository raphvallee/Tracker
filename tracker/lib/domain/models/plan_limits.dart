/// How big a split plan can be: the editor stops at these, sharing refuses
/// past them and a restored backup is cut to them. A shared code has a size
/// limit too, so a plan near every count limit at once goes as a file only.
library;

import 'package:characters/characters.dart';
import 'package:tracker/domain/models/rep_limits.dart';

/// The most splits one share or file carries.
const maxSharedSplits = 500;

/// The most days in a split, rows in a day and planned sets in a row.
const maxPlanDays = 60;
const maxDayRows = 60;
const maxRowSets = 100;

/// The longest hold a set can plan or log, in seconds: three hours.
const double maximumHoldSeconds = 3 * 60 * 60;

/// The highest rep target a set can plan, and the longest hold in seconds.
final int maxRepTarget = maximumReps.toInt();
final int maxHoldTarget = maximumHoldSeconds.toInt();

/// Lengths in user-perceived characters, as text fields count them: names of
/// splits, days and exercises, their descriptions, and a set's instructions.
const maxNameLength = 200;
const maxDescriptionLength = 2000;
const maxInstructionsLength = 300;

/// The most UTF-16 units one character can have. The longest emoji has 19,
/// and Unicode's stream-safe format allows a letter 30 marks. Without this
/// cap a "character" can be a letter with 650,000 accents, which fits in one
/// QR code and takes minutes to lay out: that time grows with the square of
/// the marks on one letter.
const _maxCharacterUnits = 32;

/// The first [max] characters of [text], never half of one. Ends before a
/// character that is larger than any real one, so [text] can come out empty.
String clipText(String text, int max) {
  // All that [max] characters can span, and one more code point to see
  // whether the last of them ends there.
  final reach = max * _maxCharacterUnits + 2;
  final window = text.length <= reach ? text : text.substring(0, reach);
  final range = window.characters.iterator;
  var end = 0;
  for (var count = 0; count < max && range.moveNext(); count++) {
    final next = window.length - range.stringAfterLength;
    if (next - end > _maxCharacterUnits) break;
    end = next;
  }
  return end == text.length ? text : text.substring(0, end);
}
