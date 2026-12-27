import 'package:isar_community/isar.dart';

part 'workout_set.g.dart';

enum SetType { warmup, working }

@embedded
class WorkoutSet {
  WorkoutSet({
    this.exerciseId = 0,
    this.weight = 0,
    this.reps = 0,
    this.type = SetType.working,
    this.order = 0,
    this.rpe,
    this.loggedAt,
    this.restBeforeSeconds,
    this.note,
    this.noteNextTime = false,
    this.machineId,
  });

  int exerciseId;
  double weight;

  /// The reps done, or for a timed exercise (`Exercise.timed`) the seconds
  /// held.
  double reps;
  @enumerated
  SetType type;
  int order;

  /// How hard the set was, as RPE (0 to 10); null when not rated. Settings
  /// can show it as reps in reserve instead (10 minus RPE).
  double? rpe;

  /// When the set was logged; null for a set added to a past workout, or
  /// logged before times were kept.
  DateTime? loggedAt;

  /// The seconds between logging the set before this one, of any exercise,
  /// and this one. A timed set's end at the start of its hold; any other's
  /// at its logging, so they include doing the set. Null for a workout's
  /// first set and wherever [loggedAt] is.
  int? restBeforeSeconds;

  /// What was written about the set; null without a note.
  String? note;

  /// Whether [note] shows on this set the next time the exercise is done.
  bool noteNextTime;

  /// Which of its exercise's machines it was done on
  /// (`ExerciseMachine.id`); null when the exercise has none there.
  int? machineId;

  bool get isWarmup => type == SetType.warmup;
}

/// The set an added one copies, on every surface: the last working one, or
/// the last of all when there are only warm-ups. [sets] is not empty.
T setToCopy<T>(List<T> sets, {required bool Function(T set) isWarmup}) =>
    sets.lastWhere((set) => !isWarmup(set), orElse: () => sets.last);
