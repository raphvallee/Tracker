import 'package:tracker/domain/models/session_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';

/// The saved set [set] was opened from, or null for a set added in the
/// draft.
WorkoutSet? savedSetOf(WorkoutSession saved, SetDraft set) {
  final origin = set.origin;
  if (origin == null || origin < 0 || origin >= saved.sets.length) return null;
  return saved.sets[origin];
}

/// Whether [set] saves other values than the saved set it was opened from.
/// A set added in the draft is new, not edited.
bool isEditedSet(WorkoutSession saved, SetDraft set) {
  final before = savedSetOf(saved, set);
  return before != null && set.differsFrom(before);
}

/// One thing a draft changes about its saved workout.
sealed class SessionChange {
  const SessionChange();
}

enum SessionField { title, gym, start, end }

/// The workout's own name, gym or one of its times.
final class FieldChange extends SessionChange {
  const FieldChange(this.field);

  final SessionField field;
}

/// A set edited (both [saved] and [draft]), added (no [saved]) or removed
/// (no [draft]).
final class SetChange extends SessionChange {
  const SetChange({
    required this.exerciseId,
    required this.number,
    this.saved,
    this.draft,
  });

  final int exerciseId;

  /// Its place among its exercise's working sets, in the draft where it is
  /// there, else in the saved workout. Null for a warm-up.
  final int? number;
  final WorkoutSet? saved;
  final SetDraft? draft;
}

/// The changes [draft] makes to [saved], one per thing the user would undo
/// on its own: the name, the gym, each time, and every set edited, added or
/// removed. Empty when saving would write [saved] back unchanged.
List<SessionChange> sessionChanges(WorkoutSession saved, SessionDraft draft) {
  final savedNumbers = _workingNumbers([
    for (final set in saved.sets) (set.exerciseId, set.isWarmup),
  ]);
  final draftNumbers = _workingNumbers([
    for (final set in draft.sets) (set.exerciseId, set.warmup),
  ]);
  final changes = <SessionChange>[
    if (draft.title.trim() != saved.title)
      const FieldChange(SessionField.title),
    if (draft.gymId != saved.gymId) const FieldChange(SessionField.gym),
    if (!draft.startTime.isAtSameMomentAs(saved.startTime))
      const FieldChange(SessionField.start),
    if (!_sameMoment(draft.endTime, saved.endTime))
      const FieldChange(SessionField.end),
  ];
  final kept = <int>{};
  for (final (i, set) in draft.sets.indexed) {
    final before = savedSetOf(saved, set);
    if (before != null) {
      kept.add(set.origin!);
      if (!set.differsFrom(before)) continue;
    }
    changes.add(
      SetChange(
        exerciseId: set.exerciseId,
        number: draftNumbers[i],
        saved: before,
        draft: set,
      ),
    );
  }
  for (final (i, set) in saved.sets.indexed) {
    if (kept.contains(i)) continue;
    changes.add(
      SetChange(
        exerciseId: set.exerciseId,
        number: savedNumbers[i],
        saved: set,
      ),
    );
  }
  return changes;
}

/// How many [sessionChanges] there are.
int sessionChangeCount(WorkoutSession saved, SessionDraft draft) =>
    sessionChanges(saved, draft).length;

/// Each set's number among its exercise's working sets, null for a warm-up.
List<int?> _workingNumbers(List<(int exerciseId, bool warmup)> sets) {
  final counts = <int, int>{};
  return [
    for (final (exerciseId, warmup) in sets)
      warmup ? null : counts[exerciseId] = (counts[exerciseId] ?? 0) + 1,
  ];
}

bool _sameMoment(DateTime? a, DateTime? b) =>
    a == null || b == null ? a == b : a.isAtSameMomentAs(b);
