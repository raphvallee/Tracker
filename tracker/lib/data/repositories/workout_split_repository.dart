import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/record_ids.dart';
import 'package:tracker/domain/models/workout_split.dart';

class WorkoutSplitRepository {
  WorkoutSplitRepository(this._isar);

  final Isar _isar;

  Future<List<WorkoutSplit>> getAll() =>
      _isar.workoutSplits.where().sortByOrder().findAll();

  /// Every split, read at once: few enough to read inside a frame.
  List<WorkoutSplit> getAllSync() =>
      _isar.workoutSplits.where().sortByOrder().findAllSync();

  Future<WorkoutSplit?> getById(int id) => _isar.workoutSplits.get(id);

  Future<int> put(WorkoutSplit split) => _isar.writeTxn(() async {
    await RecordIds(_isar).assign(splits: [split]);
    split.assignDayIds();
    return _isar.workoutSplits.put(split);
  });

  /// Its workouts keep its id: they stay in History as they were.
  Future<bool> delete(int id) => _isar.writeTxn(() async {
    await RecordIds(_isar).keep(split: id);
    return _isar.workoutSplits.delete(id);
  });

  Future<int> countReferencingSplits(int exerciseId) async {
    final splits = await _isar.workoutSplits
        .filter()
        .splitDaysElement(
          (day) => day.exercisesElement(
            (item) => item.exerciseIdEqualTo(exerciseId),
          ),
        )
        .findAll();
    return splits.length;
  }

  /// A signal on every split change, without loading anything.
  Stream<void> watchChanges() => _isar.workoutSplits.watchLazy();

  Stream<List<WorkoutSplit>> watchAll() =>
      _isar.workoutSplits.where().watch(fireImmediately: true);
}
