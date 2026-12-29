import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';

WorkoutSplit _saved() => WorkoutSplit(
  title: 'PPL',
  description: 'Three days',
  order: 2,
  splitDays: [
    WorkoutSplitDay(
      title: 'Push',
      exercises: [
        ExerciseItem(
          exerciseId: 1,
          sets: [
            PlannedSet(order: 0, minReps: 8, maxReps: 12),
            PlannedSet(order: 1, minReps: 6, maxReps: 6),
          ],
        ),
        ExerciseItem(
          pattern: MovementPattern.kneeFlexion,
          sets: [PlannedSet(minReps: 10)],
        ),
        ExerciseItem(exerciseId: 3),
      ],
    ),
    WorkoutSplitDay(title: 'Pull'),
  ],
)..id = 5;

void main() {
  group('SplitDraft.fromSplit', () {
    test('remembers where days and exercises came from', () {
      final draft = SplitDraft.fromSplit(_saved());
      expect(draft.splitId, 5);
      expect(draft.days.map((d) => d.origin), [0, 1]);
      expect(draft.days.first.exercises.map((e) => e.origin), [0, 1, 2]);
    });

    test('reads degenerate ranges as fixed reps and seeds missing sets', () {
      final exercises = SplitDraft.fromSplit(
        _saved(),
        fallback: const SetTarget(5),
      ).days.first.exercises;
      expect(exercises[0].sets, const [SetTarget(8, 12), SetTarget(6)]);
      expect(exercises[1].sets, const [SetTarget(10)]);
      expect(exercises[2].sets, const [SetTarget(5)]);
    });
  });

  test('a draft round-trips through JSON and survives junk', () {
    final draft = SplitDraft.fromSplit(_saved()).addDay('Legs');
    expect(SplitDraft.fromJson(draft.toJson()), draft);
    final junk = SplitDraft.fromJson({
      'splitId': 'x',
      'days': [
        'bad',
        {
          'title': 3,
          'exercises': [
            {
              'exerciseId': 1,
              'sets': [
                [0],
                ['x'],
                [8, 12],
                [9, 4],
              ],
            },
          ],
        },
      ],
    });
    expect(junk.splitId, 0);
    expect(junk.days.single.title, '');
    expect(junk.days.single.exercises.single.sets, const [
      SetTarget(8, 12),
      SetTarget(9),
    ]);
  });

  test('writeTo replaces the content and keeps id and order', () {
    final saved = _saved();
    SplitDraft.fromSplit(saved)
        .copyWith(title: 'Push Pull Legs')
        .updateDay(0, (day) => day.removeExercise(2))
        .reorderDay(1, 0)
        .writeTo(saved);
    expect(saved.id, 5);
    expect(saved.order, 2);
    expect(saved.title, 'Push Pull Legs');
    expect(saved.splitDays.map((d) => d.title), ['Pull', 'Push']);
    expect(saved.splitDays.map((d) => d.order), [0, 1]);
    final push = saved.splitDays[1];
    expect(push.exercises.map((e) => e.exerciseId), [1, null]);
    expect(push.exercises[1].pattern, MovementPattern.kneeFlexion);
    expect(push.exercises.first.sets.map((s) => (s.order, s.maxReps)), [
      (0, 12),
      (1, null),
    ]);
  });

  test('a day without a name is saved under the one its pages show', () {
    final split = _saved();
    SplitDraft.fromSplit(split)
        .updateDay(0, (day) => day.copyWith(title: ' '))
        .writeTo(split);
    // A shared split with a nameless day is refused by the app that gets it.
    expect(split.splitDays.first.title, 'Untitled day');
  });

  test('a superset is saved, kept through JSON and restored', () {
    final draft = SplitDraft.fromSplit(_saved())
        .updateDay(0, (day) => day.reorderRun(2, 1).supersetWithNext(0));
    final kept = SplitDraft.fromJson(draft.toJson());
    expect(kept, draft);

    final saved = _saved();
    kept.writeTo(saved);
    expect(
      saved.splitDays.first.exercises.map(
        (e) => (e.exerciseId, e.supersetWithNext),
      ),
      [(1, true), (3, false), (null, false)],
    );

    // Taken out of the plan and put back, it is in its superset again.
    final base = SplitDraft.fromSplit(saved);
    for (final removed in [0, 1]) {
      final day = base.days.first.removeExercise(removed);
      expect(day.exercises.map((e) => e.supersetWithNext), [false, false]);
      expect(day.restoreExercise(base.days.first, removed), base.days.first);
    }
  });

  test(
    'superset rows restore in saved order, whatever the order of restores',
    () {
      final base = DayDraft(
        title: 'Day',
        exercises: [
          for (var i = 0; i < 6; i++)
            ExerciseDraft(
              exerciseId: i,
              origin: i,
              supersetWithNext: i >= 1 && i < 4,
            ),
        ],
      );
      final removed = base.removeExercise(2).removeExercise(2);
      for (final order in [
        [2, 3],
        [3, 2],
      ]) {
        var day = removed;
        for (final origin in order) {
          day = day.restoreExercise(base, origin);
        }
        expect(day, base, reason: '$order');
      }

      // Beside what is left of its superset after that was dragged.
      final dragged = base.removeExercise(2).reorderRun(2, 0);
      expect(dragged.restoreExercise(base, 2).exercises.map((e) => e.origin), [
        5,
        0,
        1,
        2,
        3,
        4,
      ]);
    },
  );

  test('an added set copies the last working set, not a warm-up after it', () {
    final row = ExerciseDraft(
      exerciseId: 1,
      sets: const [SetTarget(5), SetTarget.warmup(10)],
    );
    expect(row.addSet(const SetTarget(8)).sets.last, const SetTarget(5));
  });

  test('an exercise may be listed twice in a day', () {
    final day = SplitDraft.fromSplit(_saved()).days.first;
    final added = day.addExercise(1, const [SetTarget(8)]);
    expect(added.exercises.map((e) => e.exerciseId), [1, null, 3, 1]);
    expect(added.exercises.last.sets, const [SetTarget(8)]);

    // Restoring a removed row is not refused for a row added since.
    final restored = day
        .removeExercise(0)
        .addExercise(1, const [SetTarget(8)])
        .restoreExercise(day, 0);
    expect(restored.exercises.where((e) => e.exerciseId == 1), hasLength(2));
    expect(restored.exercises.first.sets, day.exercises.first.sets);

    // Rows a backup or a share keeps stay two rows, renumbered.
    ExerciseItem row(int id, {bool link = false}) => ExerciseItem(
      exerciseId: id,
      supersetWithNext: link,
      sets: [PlannedSet(minReps: 8)],
    );
    final kept = keptExerciseRows([row(1), row(2, link: true), row(1)]);
    expect(kept.map((e) => (e.exerciseId, e.order, e.supersetWithNext)), [
      (1, 0, false),
      (2, 1, true),
      (1, 2, false),
    ]);
  });

  test('a range of one rep count is that count, as a backup is read', () {
    expect(
      exercisePlanEquals(
        [
          ExerciseItem(sets: [PlannedSet(minReps: 8, maxReps: 8)]),
        ],
        [
          ExerciseItem(sets: [PlannedSet(minReps: 8)]),
        ],
      ),
      isTrue,
    );
  });

  group('warm-ups', () {
    test('a warm-up keeps its type through plans and JSON', () {
      const warmup = SetTarget.warmup(12);
      expect(warmup.description, '12 warm-up reps');
      expect(const SetTarget.warmup(1).description, '1 warm-up rep');
      expect(warmup == const SetTarget(12), isFalse);
      expect(warmup.withWarmup(false), const SetTarget(12));
      final planned = warmup.toPlanned(0);
      expect(planned.isWarmup, isTrue);
      expect(SetTarget.fromPlanned(planned), warmup);
      expect(SetTarget.fromJson(warmup.toJson()), warmup);
      for (final set in [warmup, const SetTarget(8, 12)]) {
        final told = set.withInstructions(' Pause on your chest ');
        expect(told.instructions, 'Pause on your chest');
        expect(told == set, isFalse);
        expect(SetTarget.fromPlanned(told.toPlanned(0)), told);
        expect(SetTarget.fromJson(told.toJson()), told);
      }
      expect(
        SetTarget.fromJson([8, 12]),
        const SetTarget(8, 12),
        reason: 'drafts kept before warm-ups existed',
      );
    });
  });
}
