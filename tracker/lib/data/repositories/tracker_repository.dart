import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/exercise_repository.dart';
import 'package:tracker/data/repositories/gym_repository.dart';
import 'package:tracker/data/repositories/record_ids.dart';
import 'package:tracker/data/repositories/workout_session_repository.dart';
import 'package:tracker/data/repositories/workout_split_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

class TrackerRepository {
  TrackerRepository(Isar isar)
    : _isar = isar,
      exercises = ExerciseRepository(isar),
      gyms = GymRepository(isar),
      splits = WorkoutSplitRepository(isar),
      sessions = WorkoutSessionRepository(isar);

  final Isar _isar;

  final ExerciseRepository exercises;
  final GymRepository gyms;
  final WorkoutSplitRepository splits;
  final WorkoutSessionRepository sessions;

  /// The ids new records take, for a write that has to know them before
  /// [putEverything] (a restore or an import that remaps references).
  Future<FreeIds> freeIds() => RecordIds(_isar).free();

  /// Writes every record given in one transaction: all of them or none.
  /// Records keep their ids, so a new one must carry one from [freeIds] or
  /// none. [changedExercises] are written over the stored ones.
  /// With [clearFirst], everything there was is removed first (a restore
  /// that replaces). Without it, an id that is already stored throws and
  /// nothing is written: it was planned before another record took it.
  /// [updatedGyms], [changedSplits] and [changedSessions] are stored records
  /// written over.
  Future<void> putEverything({
    List<Exercise> exercises = const [],
    List<Exercise> changedExercises = const [],
    List<Gym> gyms = const [],
    List<WorkoutSplit> splits = const [],
    List<WorkoutSession> sessions = const [],
    List<Gym> updatedGyms = const [],
    List<WorkoutSplit> changedSplits = const [],
    List<WorkoutSession> changedSessions = const [],
    bool clearFirst = false,
  }) => _isar.writeTxn(() async {
    final ids = RecordIds(_isar);
    if (clearFirst) {
      final free = await ids.free();
      await ids.keep(
        exercise: free.exercise - 1,
        gym: free.gym - 1,
        split: free.split - 1,
      );
      await _isar.workoutSessions.clear();
      await _isar.workoutSplits.clear();
      await _isar.gyms.clear();
      await _isar.exercises.clear();
    } else {
      await _refuseTaken(_isar.exercises, exercises.map((e) => e.id));
      await _refuseTaken(_isar.gyms, gyms.map((g) => g.id));
      await _refuseTaken(_isar.workoutSplits, splits.map((s) => s.id));
      await _refuseTaken(_isar.workoutSessions, sessions.map((s) => s.id));
    }
    await ids.keepNamed(
      exercises: exercises,
      gyms: [...gyms, ...updatedGyms],
      splits: [...splits, ...changedSplits],
      sessions: [...sessions, ...changedSessions],
    );
    await ids.assign(exercises: exercises, gyms: gyms, splits: splits);
    for (final split in [...splits, ...changedSplits]) {
      split.assignDayIds();
    }
    await _isar.exercises.putAll([...exercises, ...changedExercises]);
    await _isar.gyms.putAll([...gyms, ...updatedGyms]);
    await _isar.workoutSplits.putAll([...splits, ...changedSplits]);
    await _isar.workoutSessions.putAll([...sessions, ...changedSessions]);
  });

  /// Writes the stored [exercise], whose kind (timed or counted) changed, and
  /// every split planning it, now asking for [target]: all or nothing.
  Future<void> retargetExercise(Exercise exercise, SetTarget target) =>
      _isar.writeTxn(() async {
        final changed = <WorkoutSplit>[];
        for (final split in await _isar.workoutSplits.where().findAll()) {
          var uses = false;
          for (final day in split.splitDays) {
            for (final item in day.exercises) {
              if (item.exerciseId != exercise.id) continue;
              item.sets = retargeted(item.sets, target);
              uses = true;
            }
          }
          if (uses) changed.add(split);
        }
        await _isar.exercises.put(exercise);
        await _isar.workoutSplits.putAll(changed);
      });

  static Future<void> _refuseTaken<T>(
    IsarCollection<T> collection,
    Iterable<int> ids,
  ) async {
    final stored = await collection.getAll(ids.toList());
    if (stored.any((record) => record != null)) {
      throw StateError('A new record has the id of a stored one.');
    }
  }

  Future<bool> close({bool deleteFromDisk = false}) =>
      _isar.close(deleteFromDisk: deleteFromDisk);
}
