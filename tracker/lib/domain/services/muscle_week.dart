import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/calendar_dates.dart';

/// What a week is summed up in: the muscle groups, with the calves apart, as
/// a leg day often leaves them out.
enum BodyPart {
  chest('chest'),
  back('back'),
  shoulders('shoulders'),
  arms('arms'),
  legs('legs'),
  calves('calves'),
  abs('abs');

  const BodyPart(this.label);

  /// As it reads inside a sentence.
  final String label;

  static BodyPart of(Muscle muscle) => switch (muscle) {
    Muscle.gastroc || Muscle.soleus => calves,
    _ => switch (Muscle.muscleToGroup[muscle]!) {
      MuscleGroup.chest => chest,
      MuscleGroup.back => back,
      MuscleGroup.shoulders => shoulders,
      MuscleGroup.arms => arms,
      MuscleGroup.legs => legs,
      MuscleGroup.abdominals => abs,
    },
  };
}

/// The parts [muscles] belong to, in the order they come.
Set<BodyPart> bodyPartsOf(Iterable<Muscle> muscles) => {
  for (final muscle in muscles) BodyPart.of(muscle),
};

/// What a row of a split day or of a running workout works: its exercise's
/// primary muscles, or its movement's while no exercise is chosen.
Iterable<Muscle> musclesOfRow(
  Map<int, Exercise> exercises,
  int? exerciseId,
  MovementPattern? pattern,
) =>
    exercises[exerciseId]?.primaryMuscle ??
    pattern?.primary ??
    const <Muscle>[];

/// The sets one muscle did, by exercise, and the days they were done on.
class MuscleSets {
  final Map<int, int> byExercise = {};
  final Set<DateTime> days = {};

  int get total => byExercise.values.fold(0, (sum, sets) => sum + sets);

  void _add(int exerciseId, DateTime day) {
    byExercise[exerciseId] = (byExercise[exerciseId] ?? 0) + 1;
    days.add(day);
  }
}

/// What the last 7 days trained, today included. Not the calendar week: that
/// one is empty every Monday, however much the weekend trained. With 7 days no
/// weekday comes twice, so its name alone says which day it was.
///
/// A set counts for its exercise's primary muscles. For the secondary ones it
/// is only said that they helped: how much of a set they did is a guess.
/// Warm-ups count for nothing.
class MuscleWeek {
  MuscleWeek({
    required Iterable<WorkoutSession> sessions,
    required Map<int, Exercise> exercises,
    required DateTime now,
  }) {
    for (final session in sessions) {
      final start = session.startTime;
      final day = DateTime(start.year, start.month, start.day);
      final recent = calendarDaysBetween(day, now) < 7;
      for (final set in session.sets) {
        final exercise = exercises[set.exerciseId];
        if (set.isWarmup || exercise == null) continue;
        for (final muscle in exercise.primaryMuscle.toSet()) {
          if (lastTrained[muscle]?.isBefore(start) ?? true) {
            lastTrained[muscle] = start;
          }
          if (recent) {
            (sets[muscle] ??= MuscleSets())._add(exercise.id, day);
          }
        }
        if (!recent) continue;
        for (final muscle in {...?exercise.secondaryMuscle}) {
          (helped[muscle] ??= MuscleSets())._add(exercise.id, day);
        }
        // Once, however many of its muscles are in the same part.
        for (final part in bodyPartsOf(exercise.primaryMuscle)) {
          parts[part] = (parts[part] ?? 0) + 1;
        }
      }
    }
  }

  /// The sets of each muscle that was a primary one.
  final Map<Muscle, MuscleSets> sets = {};

  /// The sets each muscle was a secondary one in.
  final Map<Muscle, MuscleSets> helped = {};

  /// The sets of each part.
  final Map<BodyPart, int> parts = {};

  /// When each muscle was last a primary one, however long ago.
  final Map<Muscle, DateTime> lastTrained = {};

  /// The parts with the most sets: more than one when they are even.
  List<BodyPart> get most {
    final top = parts.values.fold(0, (a, b) => a > b ? a : b);
    return [
      for (final part in BodyPart.values)
        if (top > 0 && parts[part] == top) part,
    ];
  }

  /// The parts without a set.
  List<BodyPart> get without => [
    for (final part in BodyPart.values)
      if (!parts.containsKey(part)) part,
  ];
}
