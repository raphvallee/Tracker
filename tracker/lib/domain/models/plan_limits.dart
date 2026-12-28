/// How big a split plan can be: the editor stops at these, sharing refuses
/// past them and a restored backup is cut to them. A share has a size limit
/// too, so a plan near every count limit at once cannot be shared.
library;

import 'package:characters/characters.dart';
import 'package:tracker/domain/models/rep_limits.dart';

/// The most one share carries, together: far past what anyone plans, and
/// little enough that the Splits page, which builds every split and day, does
/// not freeze on what a small code can hold.
const maxSharedSplits = 50;
const maxSharedDays = 350;
const maxSharedSets = 20000;

/// The most sets of one shared day. A superset's page builds a row for each of
/// its sets: with 6,000 of them, which fit in one QR code, it froze the app for
/// half a minute.
const maxSharedDaySets = 200;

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

/// The most parts drawn side by side that a text has for each character it
/// may have. A family of four is one character and four emoji, a Korean
/// syllable up to three letters: no real text has more on average. But eleven
/// unrelated emoji joined together are one character too, and so are thirty
/// Korean letters: a name of 200 such was 100 lines tall on every page that
/// shows it.
const _meanCharacterParts = 4;

/// What takes no room beside the others in its character: a mark on a letter,
/// a joiner and its like, an emoji's skin tone.
final _noRoom = RegExp(
  r'[\p{Mn}\p{Me}\p{Cf}\u{1F3FB}-\u{1F3FF}]',
  unicode: true,
);

/// How many parts of [text] are drawn side by side.
int _parts(String text) => text.runes.length - _noRoom.allMatches(text).length;

/// Halves of a surrogate pair without the other half.
final _halfPair = RegExp(r'\p{Cs}', unicode: true);

/// [text] with the replacement character for each half of a surrogate pair,
/// which JSON can spell (`"\udfff"`). Isar stores one as bytes it then fails to
/// read, and with them every record of the collection: all text from a file
/// goes through here.
String wellFormed(String text) => text.replaceAll(_halfPair, '\uFFFD');

/// The first [max] characters of [text], never half of one, and no more of
/// them than have [max] times [_meanCharacterParts] parts. Ends before a
/// character that is larger than any real one, so [text] can come out empty.
String clipText(String text, int max) {
  // All that [max] characters can span, and one more code point to see
  // whether the last of them ends there.
  final reach = max * _maxCharacterUnits + 2;
  final window = text.length <= reach ? text : text.substring(0, reach);
  final range = window.characters.iterator;
  final most = max * _meanCharacterParts;
  // Counted from where they could run out: a part is a unit at least, and
  // ordinary text has fewer units than that.
  int? parts;
  var end = 0;
  for (var count = 0; count < max && range.moveNext(); count++) {
    final next = window.length - range.stringAfterLength;
    if (next - end > _maxCharacterUnits) break;
    if (next > most) {
      parts =
          (parts ?? _parts(window.substring(0, end))) + _parts(range.current);
      if (parts > most) break;
    }
    end = next;
  }
  return end == text.length ? text : text.substring(0, end);
}
