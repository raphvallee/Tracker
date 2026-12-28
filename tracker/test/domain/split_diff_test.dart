import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/services/split_diff.dart';

const _names = {1: 'Bench Press', 2: 'Incline Press', 3: 'Cable Fly', 4: 'OHP'};

String _nameOf(int id) => _names[id] ?? 'Exercise $id';

const _base = SplitDraft(
  splitId: 1,
  title: 'PPL',
  days: [
    DayDraft(
      origin: 0,
      title: 'Push',
      exercises: [
        ExerciseDraft(
          exerciseId: 1,
          origin: 0,
          sets: [SetTarget(8, 12), SetTarget(8, 12), SetTarget(8, 12)],
        ),
        ExerciseDraft(exerciseId: 2, origin: 1, sets: [SetTarget(10)]),
        ExerciseDraft(exerciseId: 3, origin: 2, sets: [SetTarget(12, 15)]),
      ],
    ),
    DayDraft(origin: 1, title: 'Day 2'),
    DayDraft(origin: 2, title: 'Legs'),
  ],
);

List<(SplitChangeKind, String?, String, String?, String?, String?)> _rows(
  SplitDiff diff,
) => [
  for (final c in diff.changes)
    (c.kind, c.group, c.title, c.before, c.after, c.detail),
];

void main() {
  test('an untouched draft has no changes', () {
    final diff = diffSplit(_base, _base, nameOf: _nameOf, timed: const {});
    expect(diff.isEmpty, isTrue);
    expect(diff.changedDays, isEmpty);
  });

  test('a variant asked for is one change, a gone one reads as any', () {
    final draft = _base.updateDay(
      0,
      (day) => day
          .updateExercise(0, (e) => e.onVariant(2))
          .updateExercise(1, (e) => e.onVariant(9)),
    );
    final diff = diffSplit(
      _base,
      draft,
      nameOf: _nameOf,
      timed: const {},
      variants: const {(1, 2): 'Converging'},
    );
    expect(_rows(diff), [
      (
        SplitChangeKind.changed,
        'Push',
        'Bench Press, variant',
        'Any variant',
        'Converging',
        null,
      ),
    ]);
    expect(diff.isChangedExercise(0, 0), isTrue);
  });

  test("an exercise's rest, set, changed or put back on the default", () {
    final draft = _base.updateDay(
      0,
      (day) => day
          .updateExercise(0, (e) => e.withRest(180))
          .updateExercise(1, (e) => e.withRest(0)),
    );
    final diff = diffSplit(_base, draft, nameOf: _nameOf, timed: const {});
    expect(_rows(diff), [
      (
        SplitChangeKind.changed,
        'Push',
        'Bench Press, rest',
        'Default',
        '3:00',
        null,
      ),
    ], reason: 'a rest of 0 is the default, no change');
    expect(diff.isChangedRest(0, 0), isTrue);
    expect(diff.isChangedRest(0, 1), isFalse);
    expect(diff.isChangedExercise(0, 0), isTrue);
    expect(
      diff.isChangedSet(0, 0, 0),
      isFalse,
      reason: 'its sets are as saved',
    );

    final saved = diffSplit(draft, _base, nameOf: _nameOf, timed: const {});
    expect(_rows(saved).single.$4, '3:00');
    expect(_rows(saved).single.$5, 'Default');

    final back = draft.updateDay(
      0,
      (day) => day.updateExercise(0, (e) => e.withRest(null)),
    );
    expect(
      diffSplit(_base, back, nameOf: _nameOf, timed: const {}).isEmpty,
      isTrue,
    );
    expect(back, _base, reason: 'the draft is the saved split again');
  });

  test('a superset made, grown and taken apart', () {
    final made = _base.updateDay(
      0,
      (day) => day.reorderRun(2, 1).supersetWithNext(0),
    );
    expect(_rows(diffSplit(_base, made, nameOf: _nameOf, timed: const {})), [
      (
        SplitChangeKind.added,
        'Push',
        'Made a superset',
        null,
        null,
        'Bench Press and Cable Fly',
      ),
    ]);

    final saved = _base.updateDay(0, (day) => day.supersetWithNext(0));
    final grown = saved.updateDay(0, (day) => day.supersetWithNext(1));
    expect(_rows(diffSplit(saved, grown, nameOf: _nameOf, timed: const {})), [
      (
        SplitChangeKind.changed,
        'Push',
        'Superset',
        'Bench Press and Incline Press',
        'Bench Press, Incline Press and Cable Fly',
        null,
      ),
    ]);

    final apart = saved.updateDay(0, (day) => day.leaveSuperset(0));
    expect(_rows(diffSplit(saved, apart, nameOf: _nameOf, timed: const {})), [
      (
        SplitChangeKind.removed,
        'Push',
        'Took a superset apart',
        null,
        null,
        'Bench Press and Incline Press',
      ),
    ]);
  });

  test('a set taken out is the one named, the sets after it unchanged', () {
    final base = _base.updateDay(
      0,
      (day) => day.updateExercise(
        0,
        (e) => e.copyWith(
          sets: const [SetTarget.warmup(10), SetTarget(5), SetTarget(8)],
        ),
      ),
    );
    final draft = base.updateDay(
      0,
      (day) => day.updateExercise(0, (e) => e.removeSet(0)),
    );
    final diff = diffSplit(base, draft, nameOf: _nameOf, timed: const {});
    expect(_rows(diff), [
      (
        SplitChangeKind.removed,
        'Push',
        'Bench Press, deleted warm-up',
        null,
        null,
        'It was 10 warm-up reps',
      ),
    ]);
    expect(diff.isChangedSet(0, 0, 0), isFalse);
    expect(diff.isChangedExercise(0, 0), isTrue);

    final held = diffSplit(base, draft, nameOf: _nameOf, timed: const {1});
    expect(_rows(held).single.$6, 'It was 0:10 warm-up');
  });

  test('changed instructions alone are one change of that set', () {
    final draft = _base.updateDay(
      0,
      (day) => day.updateExercise(
        0,
        (e) => e.withSet(1, e.sets[1].withInstructions('Elbows in')),
      ),
    );
    final diff = diffSplit(_base, draft, nameOf: _nameOf, timed: const {});
    expect(_rows(diff), [
      (
        SplitChangeKind.changed,
        'Push',
        'Bench Press, set 2 instructions',
        'None',
        'Elbows in',
        null,
      ),
    ]);
    expect(diff.isChangedSet(0, 0, 1), isTrue);
  });

  test('every kind of change, worded with old and new values', () {
    final draft = _base
        .copyWith(title: 'Push Pull Legs')
        .updateDay(
          0,
          (day) => day
              .updateExercise(0, (e) => e.withSet(2, const SetTarget(6, 8)))
              .removeExercise(2)
              .addExercise(4, const [SetTarget(6, 8), SetTarget(6, 8)])
              .updateExercise(1, (e) => e.addSet(const SetTarget(10))),
        )
        .updateDay(1, (day) => day.copyWith(title: 'Pull'))
        .removeDay(2)
        .addDay('Arms');
    final diff = diffSplit(_base, draft, nameOf: _nameOf, timed: const {});
    expect(_rows(diff), [
      (
        SplitChangeKind.changed,
        null,
        'Renamed split',
        'PPL',
        'Push Pull Legs',
        null,
      ),
      (
        SplitChangeKind.removed,
        null,
        'Deleted Legs',
        null,
        null,
        'It had 0 exercises',
      ),
      (
        SplitChangeKind.added,
        null,
        'Added Arms',
        null,
        null,
        '0 exercises, 3rd in the split',
      ),
      (
        SplitChangeKind.removed,
        'Push',
        'Removed Cable Fly',
        null,
        null,
        'It had 1 set of 12-15 reps',
      ),
      (
        SplitChangeKind.changed,
        'Push',
        'Bench Press, set 3',
        '8-12 reps',
        '6-8 reps',
        null,
      ),
      (
        SplitChangeKind.added,
        'Push',
        'Incline Press, added set 2',
        null,
        null,
        '10 reps',
      ),
      (
        SplitChangeKind.added,
        'Push',
        'Added OHP',
        null,
        null,
        '2 sets of 6-8 reps, 3rd in the day',
      ),
      (SplitChangeKind.changed, 'Pull', 'Renamed day', 'Day 2', 'Pull', null),
    ]);
    expect(diff.count, 8);
    expect(diff.newDays, {2});
    expect(diff.changedDays, {0, 1, 2});
    expect(diff.removedDays, [2]);
    expect(diff.removedExercises, {
      0: [2],
    });
    expect(diff.isNewExercise(0, 2), isTrue);
    expect(diff.isChangedSet(0, 0, 2), isTrue);
    expect(diff.isChangedSet(0, 0, 1), isFalse);
    expect(diff.isChangedSet(0, 1, 1), isTrue);
    expect(diff.isChangedSet(0, 2, 0), isTrue, reason: 'a new exercise');
  });
}
