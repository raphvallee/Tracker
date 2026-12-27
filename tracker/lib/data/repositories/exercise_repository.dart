import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/record_ids.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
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

  /// The exercises with [ids] that exist, by id, read at once like
  /// [getTitlesSync].
  Map<int, Exercise> getByIdsSync(Iterable<int> ids) => {
    for (final exercise
        in _isar.exercises.getAllSync(ids.toSet().toList()).nonNulls)
      exercise.id: exercise,
  };

  /// The first exercise whose name is [title] by [normalizedName].
  Future<Exercise?> getByTitle(String title, {int? excludeId}) async {
    final name = normalizedName(title);
    for (final exercise in await getAll()) {
      if (exercise.id != excludeId && normalizedName(exercise.title) == name) {
        return exercise;
      }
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

  /// Reads, changes and writes every exercise in one transaction; [change]
  /// gives back the ones it changed.
  Future<void> updateAll(
    List<Exercise> Function(List<Exercise> exercises) change,
  ) => _isar.writeTxn(() async {
    final changed = change(await _isar.exercises.where().findAll());
    if (changed.isNotEmpty) await _isar.exercises.putAll(changed);
  });

  /// Adds a machine to [exerciseId] at [gymId] and gives back its id; null
  /// when the exercise is gone. [loggedEarlier] says that sets not saved yet
  /// were done there without one.
  Future<int?> addMachine(
    int exerciseId, {
    required String name,
    required MachineLoading? loading,
    required int? gymId,
    bool loggedEarlier = false,
  }) => _isar.writeTxn(() async {
    final exercise = await _isar.exercises.get(exerciseId);
    if (exercise == null) return null;
    final (:machines, :id) = withMachine(
      exercise.machines,
      name: name,
      loading: loading,
      gymId: gymId,
      earlierSets: loggedEarlier || await _hasUnnamedSets(exerciseId, gymId),
    );
    await _isar.exercises.put(exercise..machines = machines);
    return id;
  });

  /// Renames [exerciseId]'s machine [machineId], or says how it is loaded.
  Future<void> updateMachine(
    int exerciseId,
    int machineId, {
    required String name,
    required MachineLoading? loading,
  }) => _isar.writeTxn(() async {
    final exercise = await _isar.exercises.get(exerciseId);
    final machine = exercise == null ? null : machineById(exercise, machineId);
    if (exercise == null || machine == null) return;
    machine
      ..name = name
      ..loading = loading;
    await _isar.exercises.put(exercise);
  });

  /// Whether [exerciseId]'s machine [machineId] can go without any set
  /// losing what it was done on. The one that stands for the sets from
  /// before can go once it is alone at its gym: they are then the gym's
  /// again.
  Future<bool> canRemoveMachine(int exerciseId, int machineId) async {
    final exercise = await _isar.exercises.get(exerciseId);
    final machine = exercise == null ? null : machineById(exercise, machineId);
    if (exercise == null || machine == null) return false;
    final logged = await _isar.workoutSessions
        .filter()
        .setsElement(
          (set) => set
              .exerciseIdEqualTo(exerciseId)
              .and()
              .machineIdEqualTo(machineId),
        )
        .count();
    if (logged > 0) return false;
    final alone = !exercise.machines.any(
      (other) => other.id != machineId && other.gymId == machine.gymId,
    );
    return !machine.earlier ||
        alone ||
        !await _hasUnnamedSets(exerciseId, machine.gymId);
  }

  /// Removes [exerciseId]'s machine [machineId] and its setup notes, unless
  /// [canRemoveMachine] refuses; says whether it is gone.
  Future<bool> removeMachine(int exerciseId, int machineId) =>
      _isar.writeTxn(() async {
        if (!await canRemoveMachine(exerciseId, machineId)) return false;
        final exercise = (await _isar.exercises.get(exerciseId))!;
        await _isar.exercises.put(
          exercise
            ..machines = [
              for (final machine in exercise.machines)
                if (machine.id != machineId) machine,
            ],
        );
        final gyms = await _isar.gyms.where().findAll();
        await _isar.gyms.putAll([
          for (final gym in gyms)
            if (setupNoteOf(gym, exerciseId, setupId: machineId) != null)
              gym
                ..machineSetups = withSetupNote(
                  gym.machineSetups,
                  exerciseId,
                  '',
                  setupId: machineId,
                ),
        ]);
        return true;
      });

  /// Whether [exerciseId] was logged at [gymId] without saying on which
  /// machine.
  Future<bool> _hasUnnamedSets(int exerciseId, int? gymId) async =>
      await _isar.workoutSessions
          .filter()
          .gymIdEqualTo(gymId)
          .setsElement(
            (set) => set.exerciseIdEqualTo(exerciseId).and().machineIdIsNull(),
          )
          .count() >
      0;

  Future<int> count() => _isar.exercises.count();

  Future<void> putAllIfEmpty(List<Exercise> exercises) =>
      _isar.writeTxn(() async {
        if (await _isar.exercises.count() != 0) return;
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
