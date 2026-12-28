import 'package:isar_community/isar.dart';

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/split_rotation.dart';

/// Reads and writes workout sessions.
///
/// [since] returns a scoped copy of this repository whose read queries
/// only see sessions started at or after a training block's start: the
/// filter is part of every Isar read query, never applied in Dart after
/// loading. `since(null)` sees everything, exactly like this repository.
/// Writes, [getById], [getByIdsSync], [watchChanges] and
/// [countLoggingSessions] are never scoped: history keeps everything, and
/// a session can always be found or deleted by its id.
class WorkoutSessionRepository {
  WorkoutSessionRepository(this._isar) : _since = null;

  /// A copy of the repository at [isar] seeing only sessions from [since].
  WorkoutSessionRepository._scoped(this._isar, this._since);

  final Isar _isar;

  /// The block start this copy is scoped to, or null for all sessions.
  final DateTime? _since;

  /// A repository like this one, scoped to sessions starting at or after
  /// [start] (a training block's start): `repo.sessions.since(blockStart)`.
  /// Null scopes to everything.
  WorkoutSessionRepository since(DateTime? start) =>
      WorkoutSessionRepository._scoped(_isar, start);

  /// Every (visible) session by end time, oldest first.
  Future<List<WorkoutSession>> getAll() =>
      (_since == null
              ? _isar.workoutSessions.where().sortByEndTime()
              : _scopedFilter().sortByEndTime())
          .findAll();

  Future<List<WorkoutSession>> getRecent({int limit = 5}) {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'must be at least 1');
    }
    return _filtered()
        .endTimeIsNotNull()
        .sortByEndTimeDesc()
        .limit(limit)
        .findAll();
  }

  Stream<List<WorkoutSession>> watchRecent({int limit = 5}) {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'must be at least 1');
    }
    return _filtered()
        .endTimeIsNotNull()
        .sortByEndTimeDesc()
        .limit(limit)
        .watch(fireImmediately: true);
  }

  Future<WorkoutSession?> getById(int id) => _isar.workoutSessions.get(id);

  Future<int> put(WorkoutSession session) =>
      _isar.writeTxn(() => _isar.workoutSessions.put(session));

  Future<void> putAll(List<WorkoutSession> sessions) =>
      _isar.writeTxn(() => _isar.workoutSessions.putAll(sessions));

  Future<bool> delete(int id) =>
      _isar.writeTxn(() => _isar.workoutSessions.delete(id));

  /// How many saved workouts have no gym.
  Future<int> countWithoutGym() =>
      _isar.workoutSessions.filter().gymIdIsNull().count();

  /// Gives every workout without a gym to [gymId], in one transaction.
  /// Returns the ids of the workouts changed.
  Future<List<int>> addGymWhereNone(int gymId) => _isar.writeTxn(() async {
    final sessions = await _isar.workoutSessions
        .filter()
        .gymIdIsNull()
        .findAll();
    for (final session in sessions) {
      session.gymId = gymId;
    }
    return _isar.workoutSessions.putAll(sessions);
  });

  /// Takes [gymId] off those of [ids] still at it, in one transaction: the
  /// way back from [addGymWhereNone].
  Future<void> removeGym(int gymId, List<int> ids) => _isar.writeTxn(() async {
    final sessions = [
      for (final session in await _isar.workoutSessions.getAll(ids))
        if (session != null && session.gymId == gymId) session..gymId = null,
    ];
    await _isar.workoutSessions.putAll(sessions);
  });

  Future<int> countLoggingSessions(int exerciseId) async {
    final sessions = await _isar.workoutSessions
        .filter()
        .setsElement((set) => set.exerciseIdEqualTo(exerciseId))
        .findAll();
    return sessions.length;
  }

  /// The split day of every (visible) session started from one, newest
  /// first. Reads four properties only: no session sets are loaded. All
  /// four queries share one builder, so they stay aligned.
  Future<List<SplitDayVisit>> getSplitVisits() async {
    QueryBuilder<WorkoutSession, WorkoutSession, QAfterSortBy> query() =>
        _filtered()
            .splitIdIsNotNull()
            .splitDayIdIsNotNull()
            .sortByStartTimeDesc();
    final (splitIds, dayIds, startTimes, endTimes) = await (
      query().splitIdProperty().findAll(),
      query().splitDayIdProperty().findAll(),
      query().startTimeProperty().findAll(),
      query().endTimeProperty().findAll(),
    ).wait;
    return [
      for (var i = 0; i < splitIds.length; i++)
        if (i < dayIds.length && i < startTimes.length)
          SplitDayVisit(
            splitId: splitIds[i]!,
            dayId: dayIds[i]!,
            startTime: startTimes[i],
            duration: sessionLength(
              startTimes[i],
              i < endTimes.length ? endTimes[i] : null,
            ),
          ),
    ];
  }

  /// Every (visible) session that logged any of [exerciseIds] and started
  /// strictly before [before], in no particular order.
  Future<List<WorkoutSession>> getLoggingBefore(
    Iterable<int> exerciseIds,
    DateTime before,
  ) async {
    final ids = exerciseIds.toSet();
    if (ids.isEmpty) return const [];
    return _filtered()
        .startTimeLessThan(before)
        .setsElement(
          (set) => set.anyOf(ids, (set, id) => set.exerciseIdEqualTo(id)),
        )
        .findAll();
  }

  /// [exerciseId]'s sets in the most recent (visible) session that logged
  /// it, or null when no session did.
  Future<PreviousPerformance?> getPreviousPerformance(int exerciseId) async {
    final session = await _filtered()
        .setsElement((set) => set.exerciseIdEqualTo(exerciseId))
        .sortByStartTimeDesc()
        .findFirst();
    return _previousOf(session, exerciseId);
  }

  /// [exerciseId]'s sets in the most recent session that logged it
  /// strictly before [before], or null when none did. On a scoped
  /// repository the session must also be visible (at or after its start),
  /// so a block's carry-over reads the last performance before the block
  /// from the unscoped repository.
  Future<PreviousPerformance?> getPreviousPerformanceBefore(
    int exerciseId,
    DateTime before,
  ) async {
    final session = await _filtered()
        .startTimeLessThan(before)
        .setsElement((set) => set.exerciseIdEqualTo(exerciseId))
        .sortByStartTimeDesc()
        .findFirst();
    return _previousOf(session, exerciseId);
  }

  /// [exercise]'s sets on the machines that [wanted] in the most recent
  /// (visible) session that has any, or null when none does. [before] as in
  /// [getPreviousPerformanceBefore].
  Future<PreviousPerformance?> getPreviousPerformanceWhere(
    Exercise exercise,
    bool Function(MachineSlot slot) wanted, {
    DateTime? before,
  }) async {
    final sessions = await _filtered()
        .setsElement((set) => set.exerciseIdEqualTo(exercise.id))
        .optional(
          before != null,
          (query) => query.and().startTimeLessThan(before!),
        )
        .sortByStartTimeDesc()
        .findAll();
    for (final session in sessions) {
      final previous = _previousOf(
        session,
        exercise.id,
      )!.only(exercise, wanted);
      if (previous != null) return previous;
    }
    return null;
  }

  /// The machine [exercise] was last started on at [gymId]
  /// ([ExerciseMachine.id]); null when it has none there, or none was used.
  Future<int?> getLastMachine(Exercise exercise, int? gymId) async {
    final here = {
      for (final machine in machinesAt(exercise, gymId)) machine.id,
    };
    if (here.isEmpty) return null;
    final sessions = await _isar.workoutSessions
        .filter()
        .setsElement((set) => set.exerciseIdEqualTo(exercise.id))
        .sortByStartTimeDesc()
        .findAll();
    for (final session in sessions) {
      final id = _previousOf(session, exercise.id)!.slotOf(exercise).machineId;
      if (here.contains(id)) return id;
    }
    return null;
  }

  PreviousPerformance? _previousOf(WorkoutSession? session, int exerciseId) {
    if (session == null) return null;
    final sets = [
      for (final set in session.sets)
        if (set.exerciseId == exerciseId) set,
    ]..sort((a, b) => a.order.compareTo(b.order));
    return PreviousPerformance(
      date: session.startTime,
      sets: sets,
      gymId: session.gymId,
    );
  }

  /// [getPreviousPerformance] for each of [exerciseIds]; exercises never
  /// logged are left out.
  Future<Map<int, PreviousPerformance>> getPreviousPerformances(
    Iterable<int> exerciseIds,
  ) async {
    final ids = exerciseIds.toSet().toList();
    final found = await Future.wait(ids.map(getPreviousPerformance));
    return {for (final (i, previous) in found.indexed) ids[i]: ?previous};
  }

  /// Fires after every change to the sessions collection.
  Stream<void> watchChanges() => _isar.workoutSessions.watchLazy();

  /// Every (visible) session, newest first.
  List<WorkoutSession> getAllSync() =>
      _visibleSortedByStartTimeDesc().findAllSync();

  /// Start times of every (visible) session, newest first. A property
  /// query skips decoding titles and sets, so it is cheap enough to run
  /// inside a frame.
  List<DateTime> getStartTimesSync() =>
      _visibleSortedByStartTimeDesc().startTimeProperty().findAllSync();

  /// Ids and start times of every (visible) session, newest first: the
  /// same query twice, so both lists come in the same order and stay
  /// aligned. Two property queries: no titles or sets are decoded, so
  /// even a long history reads within a frame.
  ({List<int> ids, List<DateTime> starts}) getTimelineSync() {
    QueryBuilder<WorkoutSession, WorkoutSession, QAfterSortBy> query() =>
        _visibleSortedByStartTimeDesc();
    return (
      ids: query().idProperty().findAllSync(),
      starts: query().startTimeProperty().findAllSync(),
    );
  }

  /// The sessions with [ids], in that order; null where one is gone.
  List<WorkoutSession?> getByIdsSync(List<int> ids) =>
      _isar.workoutSessions.getAllSync(ids);

  /// Whether any set was ever done with help (a negative weight). Never
  /// scoped: a new block carries over weights from before it.
  bool hasAssistedSync() => _isar.workoutSessions
      .filter()
      .setsElement((set) => set.weightLessThan(0))
      .isNotEmptySync();

  /// The notes last written about sets, newest first, each once. Never
  /// scoped: they are only offered to be written again.
  List<String> getRecentNotesSync() {
    final sessions = _isar.workoutSessions
        .filter()
        .setsElement((set) => set.noteIsNotNull())
        .sortByStartTimeDesc()
        .limit(20)
        .findAllSync();
    return distinctNotes([
      for (final session in sessions)
        for (final set in session.sets.reversed) ?set.setNote?.text,
    ]);
  }

  /// The scope filter alone: sessions starting at or after [_since]. Only
  /// called on a scoped copy.
  QueryBuilder<WorkoutSession, WorkoutSession, QAfterFilterCondition>
  _scopedFilter() => _isar.workoutSessions.filter().startTimeGreaterThan(
    _since!,
    include: true,
  );

  /// The base of every scoped read query that adds a filter of its own:
  /// all sessions, filtered to those starting at or after [_since] when
  /// this copy is scoped. The filter lives in the Isar query, ahead of
  /// each method's own filters and sorts, so counts, limits and property
  /// queries all see the same set.
  QueryBuilder<WorkoutSession, WorkoutSession, QFilterCondition> _filtered() {
    final since = _since;
    return since == null ? _isar.workoutSessions.filter() : _scopedFilter();
  }

  /// Visible sessions sorted by start time, newest first, for the reads
  /// that sort without filtering of their own.
  QueryBuilder<WorkoutSession, WorkoutSession, QAfterSortBy>
  _visibleSortedByStartTimeDesc() => _since == null
      ? _isar.workoutSessions.where().sortByStartTimeDesc()
      : _scopedFilter().sortByStartTimeDesc();
}
