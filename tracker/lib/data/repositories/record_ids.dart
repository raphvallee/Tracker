import 'dart:math' as math;

import 'package:isar_community/isar.dart';

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';

/// Who gets which id: a new exercise, gym or split never takes one that was
/// used before, or old workouts and gym rows naming it would become its own.
/// Isar's auto increment forgets deleted ids on restart, so it is not used
/// for these. Every write that creates one of them goes through [assign], and
/// every write that can lose an id through [keep].
class RecordIds {
  RecordIds(this._isar);

  final Isar _isar;

  static const _exercise = 1;
  static const _gym = 2;
  static const _split = 3;

  /// Whether an exercise was ever deleted or restored away here.
  Future<bool> hadExercises() async =>
      await _isar.idMarks.get(_exercise) != null;

  Future<FreeIds> free() async => (
    exercise: await _freeExercise(),
    gym: await _freeGym(),
    split: await _freeSplit(),
  );

  Future<int> _freeExercise() async {
    final sessions = await _isar.workoutSessions
        .where()
        .setsProperty()
        .findAll();
    return _next(_exercise, [
      (await _isar.exercises.where(sort: Sort.desc).anyId().findFirst())?.id,
      for (final sets in sessions)
        for (final set in sets) set.exerciseId,
      ..._rowIds(await _isar.gyms.where().findAll()),
    ]);
  }

  Future<int> _freeGym() async => _next(_gym, [
    (await _isar.gyms.where(sort: Sort.desc).anyId().findFirst())?.id,
    await _isar.workoutSessions.where().gymIdProperty().max(),
  ]);

  Future<int> _freeSplit() async => _next(_split, [
    (await _isar.workoutSplits.where(sort: Sort.desc).anyId().findFirst())?.id,
    await _isar.workoutSessions.where().splitIdProperty().max(),
  ]);

  /// Past the mark and every id in [taken]: those stored, and those workouts
  /// and gym rows still name. A database can name records deleted before
  /// there was a mark.
  Future<int> _next(int kind, List<int?> taken) async => math.max(
    ((await _isar.idMarks.get(kind))?.last ?? 0) + 1,
    _past(taken.nonNulls),
  );

  /// The exercises the gyms' factors, setups and unavailable marks name.
  static Iterable<int> _rowIds(List<Gym> gyms) => [
    for (final gym in gyms) ...[
      for (final row in gym.perExerciseMultipliers) row.exerciseId,
      for (final row in gym.machineSetups) row.exerciseId,
      ...gym.unavailableExercises,
    ],
  ];

  /// Gives each record that has no id yet a free one. Call in the write
  /// transaction that puts them.
  Future<void> assign({
    List<Exercise> exercises = const [],
    List<Gym> gyms = const [],
    List<WorkoutSplit> splits = const [],
  }) async {
    // Ids given here must not collide with ones the same write brings.
    if (exercises.any((e) => e.id == Isar.autoIncrement)) {
      var next = math.max(
        await _freeExercise(),
        _past(exercises.map((e) => e.id)),
      );
      for (final record in exercises) {
        if (record.id == Isar.autoIncrement) record.id = next++;
      }
    }
    if (gyms.any((g) => g.id == Isar.autoIncrement)) {
      var next = math.max(await _freeGym(), _past(gyms.map((g) => g.id)));
      for (final record in gyms) {
        if (record.id == Isar.autoIncrement) record.id = next++;
      }
    }
    if (splits.any((s) => s.id == Isar.autoIncrement)) {
      var next = math.max(await _freeSplit(), _past(splits.map((s) => s.id)));
      for (final record in splits) {
        if (record.id == Isar.autoIncrement) record.id = next++;
      }
    }
  }

  /// Never hands out these ids, or any below them, again. Call in a write
  /// transaction.
  Future<void> keep({int exercise = 0, int gym = 0, int split = 0}) async {
    for (final (kind, id) in [
      (_exercise, exercise),
      (_gym, gym),
      (_split, split),
    ]) {
      final last = (await _isar.idMarks.get(kind))?.last ?? 0;
      if (id > last) await _isar.idMarks.put(IdMark(id: kind, last: id));
    }
  }

  /// [keep] for every id these records have or name: a restore can bring
  /// workouts of a split or gym that was deleted before the backup.
  Future<void> keepNamed({
    required List<Exercise> exercises,
    required List<Gym> gyms,
    required List<WorkoutSplit> splits,
    required List<WorkoutSession> sessions,
  }) => keep(
    exercise:
        _past([
          for (final e in exercises) e.id,
          ..._rowIds(gyms),
          for (final s in splits)
            for (final day in s.splitDays)
              for (final item in day.exercises) ?item.exerciseId,
          for (final s in sessions)
            for (final set in s.sets) set.exerciseId,
        ]) -
        1,
    gym:
        _past([
          for (final g in gyms) g.id,
          for (final s in sessions) ?s.gymId,
        ]) -
        1,
    split:
        _past([
          for (final s in splits) s.id,
          for (final s in sessions) ?s.splitId,
        ]) -
        1,
  );

  /// The first id past all of [ids]. Unset ids and the negative stand-ins of
  /// movements count for nothing.
  static int _past(Iterable<int> ids) =>
      ids.where((id) => id != Isar.autoIncrement).fold(0, math.max) + 1;
}
