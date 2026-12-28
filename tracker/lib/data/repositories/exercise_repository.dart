import 'package:isar_community/isar.dart';

import 'package:tracker/data/repositories/record_ids.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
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

  /// Adds a machine to [exerciseId] at [gymId], of its variant [variantId],
  /// and gives back its id; null when the exercise is gone. [loggedEarlier]
  /// says that sets not saved yet were done there without one.
  Future<int?> addMachine(
    int exerciseId, {
    required String name,
    required MachineLoading? loading,
    required int? gymId,
    int? variantId,
    bool loggedEarlier = false,
  }) => _isar.writeTxn(() async {
    final exercise = await _isar.exercises.get(exerciseId);
    if (exercise == null) return null;
    final (:machines, :id) = withMachine(
      exercise.machines,
      name: name,
      loading: loading,
      gymId: gymId,
      variantId: variantId,
      // Among variants nobody said which one those sets were.
      earlierSets:
          exercise.variants.isEmpty &&
          (loggedEarlier || await _hasUnnamedSets(exerciseId, gymId)),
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
  /// again. Not among variants, where they would no longer say which one.
  Future<bool> canRemoveMachine(int exerciseId, int machineId) async {
    final exercise = await _isar.exercises.get(exerciseId);
    final machine = exercise == null ? null : machineById(exercise, machineId);
    if (exercise == null || machine == null) return false;
    if (await _hasSetsOn(exerciseId, machineId)) return false;
    final alone =
        exercise.variants.isEmpty &&
        !exercise.machines.any(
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

  /// Gives [exerciseId] one more variant called [name] and gives back its id;
  /// null when the exercise is gone. Without any yet, what it was done on so
  /// far becomes the first one ([startVariants]); [unsavedAt] are the gyms
  /// where sets not saved yet were done without a machine.
  Future<int?> addVariant(
    int exerciseId, {
    required String name,
    Iterable<int?> unsavedAt = const [],
  }) => _isar.writeTxn(() async {
    final exercise = await _isar.exercises.get(exerciseId);
    if (exercise == null) return null;
    if (exercise.variants.isEmpty) {
      final hasGyms = await _isar.gyms.count() > 0;
      startVariants(
        exercise,
        unnamedAt: [
          for (final gymId in {...unsavedAt, ...await _unnamedAt(exerciseId)})
            // A workout without a gym could have been done at any of them.
            if (gymId != null || !hasGyms) gymId,
        ],
      );
    }
    final id = appendVariant(exercise, name);
    await _isar.exercises.put(exercise);
    return id;
  });

  /// The id of the machine that stands for [exerciseId]'s [variantId] at
  /// [gymId], added when there is none; null when either is gone.
  Future<int?> placeVariant(int exerciseId, int variantId, int? gymId) =>
      _isar.writeTxn(() => _place(exerciseId, variantId, gymId));

  /// [placeVariant] for every one of [rows] that asks for a variant: by the
  /// machine picked, else by what is planned ([variantWanted]).
  Future<void> placeVariants(
    Iterable<({int exerciseId, int? picked, int? planned})> rows,
    int? gymId,
  ) => _isar.writeTxn(() async {
    for (final row in rows) {
      final exercise = await _isar.exercises.get(row.exerciseId);
      if (exercise == null || !convertsAcrossGyms(exercise)) continue;
      final wanted = variantWanted(
        exercise,
        picked: row.picked,
        planned: row.planned,
      );
      if (wanted != null) await _place(row.exerciseId, wanted, gymId);
    }
  });

  Future<int?> _place(int exerciseId, int variantId, int? gymId) async {
    final exercise = await _isar.exercises.get(exerciseId);
    if (exercise == null || variantById(exercise, variantId) == null) {
      return null;
    }
    final before = exercise.machines.length;
    final id = standInFor(exercise, variantId, gymId);
    if (exercise.machines.length != before) await _isar.exercises.put(exercise);
    return id;
  }

  /// Where [sets], each an exercise and the machine it named, were done once
  /// their workout is moved from gym [from] to [to]: on the machine that
  /// stands for the same variant there, added when there is none. Has no
  /// entry for one that stays as it is: without variants, or on a machine
  /// with a name of its own.
  Future<Map<(int, int?), int>> followGym(
    Iterable<(int, int?)> sets, {
    required int? from,
    required int? to,
  }) => _isar.writeTxn(() async {
    final moved = <(int, int?), int>{};
    if (from == to) return moved;
    for (final set in sets.toSet()) {
      final (exerciseId, machineId) = set;
      final exercise = await _isar.exercises.get(exerciseId);
      if (exercise == null || exercise.variants.isEmpty) continue;
      final machine = machineById(
        exercise,
        machineSlotOf(exercise, machineId: machineId, gymId: from).machineId,
      );
      final variantId = machine?.variantId;
      if (machine == null ||
          variantId == null ||
          (machineId == null
              ? machine.gymId == to
              : machine.name.isNotEmpty || standsAt(machine, to))) {
        continue;
      }
      if (await _place(exerciseId, variantId, to) case final id?) {
        moved[set] = id;
      }
    }
    return moved;
  });

  Future<void> renameVariant(int exerciseId, int variantId, String name) =>
      _isar.writeTxn(() async {
        final exercise = await _isar.exercises.get(exerciseId);
        final variant = exercise == null
            ? null
            : variantById(exercise, variantId);
        if (exercise == null || variant == null) return;
        variant.name = name;
        await _isar.exercises.put(exercise);
      });

  /// Whether [exerciseId]'s [variantId] can go without any set losing what
  /// it was done on.
  Future<bool> canRemoveVariant(int exerciseId, int variantId) async {
    final exercise = await _isar.exercises.get(exerciseId);
    if (exercise == null) return false;
    for (final machine in exercise.machines) {
      if (machine.variantId == variantId &&
          !await canRemoveMachine(exerciseId, machine.id)) {
        return false;
      }
    }
    return true;
  }

  /// Removes [exerciseId]'s [variantId], unless [canRemoveVariant] refuses;
  /// says whether it is gone. Splits that asked for it take any. Once a
  /// single variant is left that no set names by itself, the exercise has
  /// none again.
  Future<bool> removeVariant(int exerciseId, int variantId) =>
      _isar.writeTxn(() async {
        if (!await canRemoveVariant(exerciseId, variantId)) return false;
        final exercise = (await _isar.exercises.get(exerciseId))!;
        exercise
          ..variants = [
            for (final variant in exercise.variants)
              if (variant.id != variantId) variant,
          ]
          ..machines = [
            for (final machine in exercise.machines)
              if (machine.variantId != variantId) machine,
          ];
        if (exercise.variants.length < 2) {
          final standIns = [
            for (final machine in exercise.machines)
              if (machine.name.isEmpty) machine.id,
          ];
          var named = false;
          for (final id in standIns) {
            named = named || await _hasSetsOn(exerciseId, id);
          }
          if (!named) {
            exercise
              ..variants = const []
              ..machines = [
                for (final machine in exercise.machines)
                  if (machine.name.isNotEmpty) machine..variantId = null,
              ];
          }
        }
        await _isar.exercises.put(exercise);
        final splits = <WorkoutSplit>[];
        for (final split in await _isar.workoutSplits.where().findAll()) {
          var asked = false;
          for (final day in split.splitDays) {
            for (final row in day.exercises) {
              if (row.exerciseId != exerciseId ||
                  row.variantId == null ||
                  variantById(exercise, row.variantId) != null) {
                continue;
              }
              row.variantId = null;
              asked = true;
            }
          }
          if (asked) splits.add(split);
        }
        await _isar.workoutSplits.putAll(splits);
        return true;
      });

  /// Says that [exerciseId]'s machine [machineId] is its [variantId]: every
  /// set logged on it goes along. Gives back the id of the machine they are
  /// on from then on, which is another one when the variant had a stand-in
  /// at the same gym already: the two are one machine.
  Future<int> moveMachine(int exerciseId, int machineId, int variantId) =>
      _isar.writeTxn(() async {
        final exercise = await _isar.exercises.get(exerciseId);
        final machine = exercise == null
            ? null
            : machineById(exercise, machineId);
        if (exercise == null ||
            machine == null ||
            machine.variantId == variantId ||
            variantById(exercise, variantId) == null) {
          return machineId;
        }
        final twin = machine.name.isNotEmpty
            ? null
            : exercise.machines
                  .where(
                    (other) =>
                        other.variantId == variantId &&
                        other.name.isEmpty &&
                        other.gymId == machine.gymId,
                  )
                  .firstOrNull;
        if (twin == null) {
          machine.variantId = variantId;
          await _isar.exercises.put(exercise);
          return machineId;
        }
        final from = setupIdOf(machine);
        final to = setupIdOf(twin);
        twin.earlier = twin.earlier || machine.earlier;
        exercise.machines = [
          for (final other in exercise.machines)
            if (other.id != machineId) other,
        ];
        await _isar.exercises.put(exercise);
        await _joinNotes(exerciseId, twin.gymId, [to, from], setupIdOf(twin));
        final sessions = await _isar.workoutSessions
            .filter()
            .setsElement(
              (set) => set
                  .exerciseIdEqualTo(exerciseId)
                  .and()
                  .machineIdEqualTo(machineId),
            )
            .findAll();
        for (final session in sessions) {
          for (final set in session.sets) {
            if (set.exerciseId == exerciseId && set.machineId == machineId) {
              set.machineId = twin.id;
            }
          }
        }
        await _isar.workoutSessions.putAll(sessions);
        return twin.id;
      });

  /// Says that [exerciseId]'s sets logged at [gymId] without a machine were
  /// its [variantId]. Null for the workouts that name no gym.
  Future<void> claimGym(int exerciseId, int? gymId, int variantId) =>
      _isar.writeTxn(() async {
        final exercise = await _isar.exercises.get(exerciseId);
        if (exercise == null ||
            variantById(exercise, variantId) == null ||
            exercise.machines.any((m) => m.earlier && m.gymId == gymId)) {
          return;
        }
        final machine = machineById(
          exercise,
          standInFor(exercise, variantId, gymId),
        )!;
        final own = setupIdOf(machine);
        machine.earlier = true;
        await _isar.exercises.put(exercise);
        await _joinNotes(exerciseId, gymId, [own, null], null);
      });

  /// Keeps the first setup note of [exerciseId] at [gymId] among the
  /// machines [from] ([setupIdOf]), as the one of [to]: they are one machine
  /// now.
  Future<void> _joinNotes(
    int exerciseId,
    int? gymId,
    List<int?> from,
    int? to,
  ) async {
    final gym = gymId == null ? null : await _isar.gyms.get(gymId);
    if (gym == null) return;
    String? note;
    for (final id in from) {
      note ??= setupNoteOf(gym, exerciseId, setupId: id);
    }
    if (note == null) return;
    for (final id in from) {
      gym.machineSetups = withSetupNote(
        gym.machineSetups,
        exerciseId,
        '',
        setupId: id,
      );
    }
    gym.machineSetups = withSetupNote(
      gym.machineSetups,
      exerciseId,
      note,
      setupId: to,
    );
    await _isar.gyms.put(gym);
  }

  /// Gives the machines that stand for a variant with no gym to [gymId], the
  /// first one saved, or takes it off [undo] again. Gives back the ones it
  /// changed.
  Future<List<({int exerciseId, int machineId})>> placeVariantsAt(
    int gymId, {
    List<({int exerciseId, int machineId})>? undo,
  }) => _isar.writeTxn(() async {
    final changed = <({int exerciseId, int machineId})>[];
    final exercises = <Exercise>[];
    for (final exercise in await _isar.exercises.where().findAll()) {
      final before = changed.length;
      for (final machine in exercise.machines) {
        final id = (exerciseId: exercise.id, machineId: machine.id);
        if (undo == null
            ? machine.gymId != null || machine.name.isNotEmpty
            : machine.gymId != gymId || !undo.contains(id)) {
          continue;
        }
        machine.gymId = undo == null ? gymId : null;
        changed.add(id);
      }
      if (changed.length != before) exercises.add(exercise);
    }
    await _isar.exercises.putAll(exercises);
    return changed;
  });

  Future<bool> _hasSetsOn(int exerciseId, int machineId) async =>
      await _isar.workoutSessions
          .filter()
          .setsElement(
            (set) => set
                .exerciseIdEqualTo(exerciseId)
                .and()
                .machineIdEqualTo(machineId),
          )
          .count() >
      0;

  /// Where [exerciseId] was logged without saying on which machine.
  Future<Set<int?>> _unnamedAt(int exerciseId) async => {
    ...await _isar.workoutSessions
        .filter()
        .setsElement(
          (set) => set.exerciseIdEqualTo(exerciseId).and().machineIdIsNull(),
        )
        .gymIdProperty()
        .findAll(),
  };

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
