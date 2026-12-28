import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';

WorkoutSplit _saved() => WorkoutSplit(
  title: 'PPL',
  splitDays: [
    WorkoutSplitDay(
      title: 'Push',
      exercises: [
        ExerciseItem(
          exerciseId: 1,
          sets: [PlannedSet(minReps: 8, maxReps: 12)],
        ),
      ],
    ),
  ],
)..id = 3;

const _note = SplitEditNote('Edited', 'PPL');

void main() {
  late SplitDraftsCubit cubit;

  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
    cubit = SplitDraftsCubit();
  });

  tearDown(() => cubit.close());

  test('an edit starts a draft, and undoing it drops the draft', () {
    final saved = _saved();
    expect(cubit.draftOf(saved).title, 'PPL');

    cubit.edit(
      saved,
      (draft) => draft.copyWith(title: 'Push Pull Legs'),
      note: _note,
    );
    expect(cubit.state.entries[3]!.base.title, 'PPL');
    expect(cubit.draftOf(saved).title, 'Push Pull Legs');
    expect(cubit.baseOf(saved).title, 'PPL');

    cubit.edit(saved, (draft) => draft.copyWith(title: 'PPL'), note: _note);
    expect(cubit.state.entries, isEmpty);
  });

  test('undo takes back every edit in order, typing in one go', () {
    final saved = _saved();
    void type(String title) => cubit.edit(
      saved,
      (draft) => draft.updateDay(0, (day) => day.copyWith(title: title)),
      note: const SplitEditNote('Day renamed', 'Push', day: 0, typed: true),
    );
    cubit.edit(saved, (draft) => draft.addDay('Pull'), note: _note);
    type('C');
    type('Ch');
    cubit.edit(saved, (draft) => draft.removeDay(1), note: _note);
    List<String> titles() => [
      for (final day in cubit.draftOf(saved).days) day.title,
    ];
    expect(titles(), ['Ch']);

    cubit.undo(3);
    expect(titles(), ['Ch', 'Pull']);
    cubit.undo(3);
    expect(titles(), ['Push', 'Pull']);
    cubit.undo(3);
    expect(cubit.state.entries, isEmpty);
  });

  test("a day's undo follows the day and leaves the others' edits", () {
    final saved = _saved();
    void addSet(int day, int reps) => cubit.edit(
      saved,
      (draft) =>
          draft.updateDay(day, (day) => day.addExercise(2, [SetTarget(reps)])),
      note: SplitEditNote('Exercise added', '$reps', day: day),
    );
    List<(String, int)> days() => [
      for (final day in cubit.draftOf(saved).days)
        (day.title, day.exercises.length),
    ];
    addSet(0, 5);
    addSet(0, 6);
    cubit.edit(saved, (draft) => draft.addDay('Pull'), note: _note);
    addSet(1, 7);
    cubit.edit(saved, (draft) => draft.reorderDay(0, 1), note: _note);
    expect(days(), [('Pull', 1), ('Push', 3)]);

    expect(cubit.state.entries[3]!.lastEditOf(1)!.item, '6');
    cubit.undoDay(3, 1);
    expect(days(), [('Pull', 1), ('Push', 2)]);
    cubit.undoDay(3, 1);
    expect(days(), [('Pull', 1), ('Push', 1)]);
    expect(cubit.state.entries[3]!.lastEditOf(1), isNull);

    // What is left undoes in order, without Push's edits coming back.
    cubit.undo(3);
    expect(days(), [('Push', 1), ('Pull', 1)]);
    cubit.undo(3);
    expect(days(), [('Push', 1), ('Pull', 0)]);
    cubit.undo(3);
    expect(cubit.state.entries, isEmpty);
  });

  test('no undo brings back a deleted exercise', () {
    final saved = _saved();
    cubit
      ..edit(saved, (draft) => draft.addDay('Pull'), note: _note)
      ..edit(
        saved,
        (draft) => draft.removeDay(0),
        note: const SplitEditNote('Day removed', 'Push'),
      );
    expect(cubit.uses(1), isFalse);

    cubit
      ..forgetExercise(1)
      ..undo(3);
    expect(cubit.uses(1), isFalse);
  });

  test('a draft survives an app restart', () {
    final saved = _saved();
    cubit.edit(
      saved,
      (draft) => draft.updateDay(
        0,
        (day) => day.updateExercise(
          0,
          (exercise) => exercise.withSet(0, const SetTarget(6, 8)),
        ),
      ),
      note: _note,
    );

    final restored = SplitDraftsState.fromJson(cubit.state.toJson());
    final entry = restored.entries[3]!;
    expect(entry.base, cubit.state.entries[3]!.base);
    expect(entry.draft.days.single.exercises.single.sets, const [
      SetTarget(6, 8),
    ]);
  });

  test('the base stays the version editing started from', () {
    final saved = _saved();
    cubit.edit(saved, (draft) => draft.addDay('Pull'), note: _note);
    // Even if the saved split changed meanwhile, the draft compares with
    // what it was made from.
    saved.title = 'Changed elsewhere';
    cubit.edit(saved, (draft) => draft.addDay('Legs'), note: _note);
    expect(cubit.state.entries[3]!.base.title, 'PPL');
    expect(cubit.state.entries[3]!.draft.days.map((d) => d.title), [
      'Push',
      'Pull',
      'Legs',
    ]);
  });

  test('unknown or malformed payloads fall back to no drafts', () {
    expect(SplitDraftsState.fromJson({'v': 9}).entries, isEmpty);
    expect(
      SplitDraftsState.fromJson({
        'v': 1,
        'entries': [
          'bad',
          {'base': 1},
          {'base': {}, 'draft': 'x'},
        ],
      }).entries,
      isEmpty,
    );
  });
}
