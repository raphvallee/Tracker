import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/exercise_repository.dart';
import 'package:tracker/data/repositories/gym_repository.dart';
import 'package:tracker/data/repositories/workout_session_repository.dart';
import 'package:tracker/data/repositories/workout_split_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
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

  /// Writes every record given in one transaction: all of them or none.
  /// Records keep their ids, so a new one must carry a free id or none.
  /// With [clearFirst], everything there was is removed first (a restore
  /// that replaces).
  Future<void> putEverything({
    List<Exercise> exercises = const [],
    List<Gym> gyms = const [],
    List<WorkoutSplit> splits = const [],
    List<WorkoutSession> sessions = const [],
    bool clearFirst = false,
  }) => _isar.writeTxn(() async {
    if (clearFirst) {
      await _isar.workoutSessions.clear();
      await _isar.workoutSplits.clear();
      await _isar.gyms.clear();
      await _isar.exercises.clear();
    }
    await _isar.exercises.putAll(exercises);
    await _isar.gyms.putAll(gyms);
    await _isar.workoutSplits.putAll(splits);
    await _isar.workoutSessions.putAll(sessions);
  });

  Future<bool> close({bool deleteFromDisk = false}) =>
      _isar.close(deleteFromDisk: deleteFromDisk);
}
