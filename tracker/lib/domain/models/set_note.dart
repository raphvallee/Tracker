import 'package:tracker/domain/models/workout_set.dart';

/// What was written about a set ("Shoulder hurt, stopped at 5"). With
/// [nextTime] it shows once more on the same set the next time its exercise
/// is done; without, it is only kept in History.
typedef SetNote = ({String text, bool nextTime});

/// The note a sheet's or a file's [text] makes; null for a blank one.
SetNote? setNoteOf(String? text, {bool nextTime = false}) {
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : (text: trimmed, nextTime: nextTime);
}

extension WorkoutSetNote on WorkoutSet {
  SetNote? get setNote => setNoteOf(note, nextTime: noteNextTime);
}

/// The first [limit] different ones of [notes], however they are capitalized.
List<String> distinctNotes(Iterable<String> notes, {int limit = 3}) {
  final seen = <String>{};
  return [
    for (final note in notes)
      if (seen.length < limit && seen.add(note.toLowerCase())) note,
  ];
}
