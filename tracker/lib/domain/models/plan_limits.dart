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

/// The first [max] characters of [text], never half of one.
String clipText(String text, int max) =>
    text.length <= max ? text : text.characters.take(max).toString();
