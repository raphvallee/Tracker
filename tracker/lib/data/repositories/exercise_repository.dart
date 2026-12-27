import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/record_ids.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;

class ExerciseRepository {
  ExerciseRepository(this._isar);

  final Isar _isar;

  Future<List<Exercise>> getAll() => _isar.exercises.where().findAll();

  /// The whole library at once, for a sheet that opens on the tap.
  List<Exercise> getAllSync() => _isar.exercises.where().findAllSync();

  Future<Exercise?> getById(int id) => _isar.exercises.get(id);

  /// Names of the exercises with [ids] that exist, read at once: small
  /// enough to resolve inside a frame.
  Map<int, String> getTitlesSync(Iterable<int> ids) {
    final list = ids.toSet().toList();
    final found = _isar.exercises.getAllSync(list);
    return {
      for (final exercise in found)
        if (exercise != null) exercise.id: exercise.title,
    };
  }

  /// Which of the exercises with [ids] are timed (`Exercise.timed`), read
  /// at once like [getTitlesSync].
  Set<int> getTimedSync(Iterable<int> ids) => {
    for (final exercise in _isar.exercises.getAllSync(ids.toSet().toList()))
      if (exercise != null && exercise.timed) exercise.id,
  };

  Future<Exercise?> getByTitle(String title, {int? excludeId}) async {
    final matches = await _isar.exercises
        .filter()
        .titleEqualTo(title, caseSensitive: false)
        .findAll();
    for (final exercise in matches) {
      if (exercise.id != excludeId) return exercise;
    }
    return null;
  }

  Future<int> put(Exercise exercise) => _isar.writeTxn(() async {
    await RecordIds(_isar).assign(exercises: [exercise]);
    return _isar.exercises.put(exercise);
  });

  Future<void> putAll(List<Exercise> exercises) =>
      _isar.writeTxn(() => _add(exercises));

  Future<void> _add(List<Exercise> exercises) async {
    await RecordIds(_isar).assign(exercises: exercises);
    await _isar.exercises.putAll(exercises);
  }

  /// Also drops what the gyms stored about it: its factor, setup and
  /// unavailable mark.
  Future<bool> delete(int id) => _isar.writeTxn(() async {
    await RecordIds(_isar).keep(exercise: id);
    final changed = <Gym>[];
    for (final gym in await _isar.gyms.where().findAll()) {
      final factors = [
        for (final row in gym.perExerciseMultipliers)
          if (row.exerciseId != id) row,
      ];
      final setups = [
        for (final row in gym.machineSetups)
          if (row.exerciseId != id) row,
      ];
      final unavailable = [
        for (final other in gym.unavailableExercises)
          if (other != id) other,
      ];
      if (factors.length == gym.perExerciseMultipliers.length &&
          setups.length == gym.machineSetups.length &&
          unavailable.length == gym.unavailableExercises.length) {
        continue;
      }
      changed.add(
        gym
          ..perExerciseMultipliers = factors
          ..machineSetups = setups
          ..unavailableExercises = unavailable,
      );
    }
    await _isar.gyms.putAll(changed);
    return _isar.exercises.delete(id);
  });

  Future<int> count() => _isar.exercises.count();

  Future<void> putAllIfEmpty(List<Exercise> exercises) =>
      _isar.writeTxn(() async {
        if (await _isar.exercises.count() != 0) return;
        // Emptied, by deleting or by a restore, is not new.
        if (await RecordIds(_isar).hadExercises()) return;
        await _add(exercises);
      });

  /// Adds the [exercises] whose name the library does not have yet.
  Future<void> putAllMissing(List<Exercise> exercises) =>
      _isar.writeTxn(() async {
        final titles = {
          for (final exercise in await _isar.exercises.where().findAll())
            normalizedName(exercise.title),
        };
        await _add([
          for (final exercise in exercises)
            if (!titles.contains(normalizedName(exercise.title))) exercise,
        ]);
      });

  /// A signal on every library change, without loading anything.
  Stream<void> watchChanges() => _isar.exercises.watchLazy();

  Stream<List<Exercise>> watchAll() =>
      _isar.exercises.where().watch(fireImmediately: true);
}
