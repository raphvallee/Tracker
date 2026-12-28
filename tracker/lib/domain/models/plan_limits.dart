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

/// The most text of a share that one page lays out, in UTF-16 units: the names
/// and descriptions of its splits with the names of their days, or those of a
/// day with the names of its exercises. A letter that few fonts have takes a
/// hundred times as long as another, since the phone looks for it in all of
/// them: 350 days named with 200 of them each froze the Splits page for 6
/// seconds.
const maxSharedPageText = 6000;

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

/// The most UTF-16 units a whole text can have, for each character it may
/// have. Ordinary text has one to two and a half, so only the longest in a few
/// scripts ends earlier for it. Without this cap a description can be 2,000
/// letters with 15 marks each, all of other scripts: that takes 25 seconds to
/// lay out on a computer, and longer on a phone. And a name can be eleven
/// emoji joined into one character, 200 times: a hundred lines tall.
const maxUnitsPerCharacter = 2;

/// Halves of a surrogate pair without the other half.
final _halfPair = RegExp(r'\p{Cs}', unicode: true);

/// [text] with the replacement character for each half of a surrogate pair,
/// which JSON can spell (`"\udfff"`). Isar stores one as bytes it then fails to
/// read, and with them every record of the collection: all text from a file
/// goes through here.
String wellFormed(String text) => text.replaceAll(_halfPair, '\uFFFD');

/// The first [max] characters of [text], never half of one. Ends before a
/// character that is larger than any real one, so [text] can come out empty,
/// and before the one that makes it larger than any real text.
String clipText(String text, int max) {
  final most = max * maxUnitsPerCharacter;
  // One more code point, to see whether the last character ends there.
  final window = text.length <= most + 2 ? text : text.substring(0, most + 2);
  final range = window.characters.iterator;
  var end = 0;
  for (var count = 0; count < max && range.moveNext(); count++) {
    final next = window.length - range.stringAfterLength;
    if (next > most || next - end > _maxCharacterUnits) break;
    end = next;
  }
  return end == text.length ? text : text.substring(0, end);
}
