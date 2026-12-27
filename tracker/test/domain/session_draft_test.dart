import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/session_draft.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/session_changes.dart';

WorkoutSession _saved() => WorkoutSession(
  title: 'Push',
  startTime: DateTime(2026, 11, 9, 18, 4),
  endTime: DateTime(2026, 11, 9, 19, 16),
  gymId: 3,
  splitId: 7,
  splitDayIndex: 1,
  sets: [
    WorkoutSet(
      exerciseId: 1,
      weight: 40,
      reps: 10,
      type: SetType.warmup,
      order: 0,
    ),
    WorkoutSet(exerciseId: 1, weight: 80, reps: 8, order: 1, rpe: 8),
    WorkoutSet(exerciseId: 2, weight: 50, reps: 8, order: 2),
    WorkoutSet(
      exerciseId: 1,
      weight: 80,
      reps: 7,
      order: 3,
      rpe: 9,
      loggedAt: DateTime(2026, 11, 9, 18, 40),
      restBeforeSeconds: 180,
    ),
  ],
)..id = 42;

void main() {
  group('SessionDraft', () {
    test('saving keeps what the page does not edit', () {
      final saved = _saved();
      final written = SessionDraft.of(saved)
          .copyWith(title: '  Pull  ')
          .updateSet(3, (set) => set.copyWith(reps: 8))
          .applyTo(saved);
      expect(written.id, 42);
      expect(written.title, 'Pull');
      expect(written.splitId, 7);
      expect(written.splitDayIndex, 1);
      expect(written.gymId, 3);
      expect(written.endTime, saved.endTime);
      expect([for (final s in written.sets) s.rpe], [null, 8, null, 9]);
      expect([for (final s in written.sets) s.order], [0, 1, 2, 3]);
      expect(written.sets.first.isWarmup, isTrue);
      expect(written.sets.last.reps, 8);
      expect(written.sets.last.loggedAt, DateTime(2026, 11, 9, 18, 40));
      expect(written.sets.last.restBeforeSeconds, 180);
    });

    test('adds a set after the exercise\'s last one, with its values', () {
      final draft = SessionDraft.of(_saved());
      expect(draft.addedSetIndex(1), 4);
      expect(draft.addedSetIndex(2), 3);
      final added = draft.addSet(2);
      expect([for (final s in added.sets) s.exerciseId], [1, 1, 2, 2, 1]);
      final set = added.sets[3];
      expect(set.isNew, isTrue);
      expect(set.weight, 50);
      expect(set.reps, 8);
      expect(set.warmup, isFalse);
      expect(set.rpe, isNull);
      expect(set.order, 4);
    });

    test('copies the last working set, not a warm-up after it', () {
      final draft = SessionDraft.of(_saved());
      final warmedUp = draft.updateSet(3, (s) => s.copyWith(warmup: true));
      final set = warmedUp.addSet(1).sets[4];
      expect(
        (set.weight, set.reps, set.warmup),
        (warmedUp.sets[1].weight, warmedUp.sets[1].reps, false),
      );
    });

    test('sets are saved numbered as listed, an added one included', () {
      final saved = _saved();
      final written = SessionDraft.of(saved).addSet(2).applyTo(saved);
      expect([for (final s in written.sets) s.exerciseId], [1, 1, 2, 2, 1]);
      expect([for (final s in written.sets) s.order], [0, 1, 2, 3, 4]);
    });

    test('an exercise not in the workout gets its set at the end', () {
      final draft = SessionDraft.of(_saved());
      expect(draft.addedSetIndex(9), 4);
      final added = draft.addSet(9, weight: 20, reps: 12);
      expect(added.sets.last.exerciseId, 9);
      expect(added.sets.last.weight, 20);
      expect(added.sets.last.reps, 12);
    });

    test('clears a rating and can clear the end time', () {
      final draft = SessionDraft.of(_saved())
          .updateSet(1, (set) => set.copyWith(rpe: null))
          .copyWith(endTime: null);
      expect(draft.sets[1].rpe, isNull);
      expect(draft.endTime, isNull);
    });
  });

  group('sessionChangeCount', () {
    test('notices a rating and a set type, which the old check ignored', () {
      final saved = _saved();
      expect(
        sessionChangeCount(
          saved,
          SessionDraft.of(saved).updateSet(1, (set) => set.copyWith(rpe: 9)),
        ),
        1,
      );
      expect(
        sessionChangeCount(
          saved,
          SessionDraft.of(saved)
              .updateSet(0, (set) => set.copyWith(warmup: false)),
        ),
        1,
      );
    });
  });
}
