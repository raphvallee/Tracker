import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/session_merge.dart';

WorkoutSet _set(
  int exercise,
  double weight,
  double reps, {
  bool warmup = false,
  DateTime? at,
}) => WorkoutSet(
  exerciseId: exercise,
  weight: weight,
  reps: reps,
  type: warmup ? SetType.warmup : SetType.working,
  loggedAt: at,
  note: at == null ? null : 'Mine',
);

({List<SetLine> lines, int same}) _compare(
  List<WorkoutSet> mine,
  List<WorkoutSet> theirs, {
  bool theirsUnlessChosen = false,
  Map<Object, bool> sides = const {},
}) => compareSets(
  mine,
  theirs,
  idOf: (id) => id == 99 ? null : id,
  exerciseOf: (id) => (name: 'E$id', timed: false),
  theirsUnlessChosen: theirsUnlessChosen,
  sides: sides,
);

void main() {
  test('one set more or less does not make all after it differ', () {
    final (:lines, :same) = _compare(
      [
        // Added here since: no line, it stays.
        _set(1, 40, 10, warmup: true),
        _set(1, 80, 8),
        _set(1, 82.5, 7),
        _set(2, 20, 12),
      ],
      [
        _set(1, 80, 8),
        _set(1, 85, 7),
        _set(1, 85, 6),
        _set(2, 20, 12),
        // The file does not say which exercise this was.
        _set(99, 10, 10),
      ],
    );
    expect(same, 2);
    expect(
      [for (final l in lines) (l.exercise, l.setName, l.mine?.weight)],
      [('E1', 'set 2', 82.5), ('E1', 'set 3', null)],
    );
  });

  test('takes the numbers of a set and adds a missing one, nothing else', () {
    final at = DateTime(2026, 12, 17, 18, 32);
    final mine = WorkoutSession(
      title: 'Pull',
      startTime: at,
      gymId: 3,
      splitId: 4,
      splitDayId: 5,
      sets: [
        _set(1, 80, 8, at: at),
        _set(2, 20, 12, at: at),
      ],
    )..id = 7;
    final theirs = [_set(1, 82.5, 8), _set(1, 82.5, 6), _set(3, -10, 5)];
    final merged = withSetsOf(
      mine,
      _compare(mine.sets, theirs, theirsUnlessChosen: true).lines,
      setOf: (set) => set,
    );
    expect(
      [for (final s in merged.sets) (s.exerciseId, s.weight, s.reps, s.order)],
      [(1, 82.5, 8, 0), (1, 82.5, 6, 1), (2, 20, 12, 2), (3, -10, 5, 3)],
    );
    // When it was logged, and what was written about it, is still so.
    expect((merged.sets.first.loggedAt, merged.sets.first.note), (at, 'Mine'));
    expect(
      (merged.id, merged.gymId, merged.splitId, merged.splitDayId),
      (7, 3, 4, 5),
    );
    expect(mine.sets.map((s) => s.weight), [80, 20]);

    // One line at a time.
    final some = withSetsOf(
      mine,
      _compare(mine.sets, theirs, sides: {1: true}).lines,
      setOf: (set) => set,
    );
    expect([for (final s in some.sets) s.weight], [80, 82.5, 20]);
  });

  test('a warm-up never takes the place of a working set', () {
    final mine = [_set(1, 40, 10, warmup: true), _set(1, 100, 5)];
    final theirs = [_set(1, 102.5, 5)];
    expect(_compare(mine, theirs).lines.single.mine, same(mine.last));
  });

  test('a missing set goes where it was, and is not missing again', () {
    final mine = WorkoutSession(
      title: 'Push',
      startTime: DateTime(2026, 12, 17),
      sets: [_set(2, 20, 12), _set(1, 100, 5), _set(1, 100, 5)],
    );
    final theirs = [
      _set(1, 60, 5, warmup: true),
      _set(1, 80, 3, warmup: true),
      _set(1, 100, 5),
      _set(1, 95, 5),
      _set(1, 90, 5),
      _set(1, 100, 5),
      _set(1, 80, 8),
      _set(2, 20, 12),
    ];
    final merged = withSetsOf(
      mine,
      _compare(mine.sets, theirs, theirsUnlessChosen: true).lines,
      setOf: (set) => set,
    );
    expect(
      [for (final s in merged.sets) s.weight],
      [20, 60, 80, 100, 95, 90, 100, 80],
    );
    expect(_compare(merged.sets, theirs).lines, isEmpty);
    // The same ones in another order are the same ones.
    expect(_compare(merged.sets.reversed.toList(), theirs).lines, isEmpty);
  });
}
