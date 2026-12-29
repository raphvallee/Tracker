import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';

Backup _library(List<String> titles) => Backup(
  exportedAt: DateTime(2026, 12, 20),
  exercises: [
    for (final (i, title) in titles.indexed)
      Exercise(primaryMuscle: const [], equipment: const [], title: title)
        ..id = i + 1,
  ],
  gyms: const [],
  splits: const [],
  sessions: const [],
);

const _names = [
  ('DB Row', 'Dumbbell Row'),
  ('DB Curl', 'Dumbbell Curl'),
  ('BB Shrug', 'Barbell Shrug'),
  ('Leg Presses', 'Leg Press'),
  ('Lat Pull Down', 'Lat Pulldown'),
  ('OHP', 'Overhead Press'),
];

ImportCubit _cubit(int alike) {
  final cubit = ImportCubit(
    incoming: _library([for (final (theirs, _) in _names.take(alike)) theirs]),
    current: _library([for (final (_, mine) in _names.take(alike)) mine]),
  );
  addTearDown(cubit.close);
  return cubit;
}

ImportItem _exercise(int id) => (kind: ImportKind.exercise, id: id);

void main() {
  test('asks one at a time, and going back loses no answer', () {
    final cubit = _cubit(3);
    List<(ImportStepType, int)> steps() => [
      for (final step in cubit.state.steps) (step.type, step.id),
    ];
    const question = ImportStepType.question;
    expect(steps(), [
      (ImportStepType.what, 0),
      (question, 1),
      (question, 2),
      (question, 3),
      (ImportStepType.ready, 0),
    ]);
    cubit
      ..next()
      ..answer([_exercise(1)], ImportPick.merge)
      ..next();
    expect(cubit.state.step.id, 2);

    // The same answer for the others leaves them no page.
    final second = cubit.state.questionOf(_exercise(2))!;
    cubit
      ..answerWith(second, ImportPick.merge, cubit.state.othersLike(second))
      ..next();
    expect(cubit.state.isLast, isTrue);
    expect(cubit.state.merge.exercises, isEmpty);
    cubit
      ..back()
      ..back();
    expect(cubit.state.step.id, 1);
    expect(cubit.state.isAnswered(_exercise(1)), isTrue);

    // Left out, they are not asked about.
    cubit
      ..bring([_exercise(1), _exercise(2), _exercise(3)], bring: false)
      ..skipToEnd();
    expect(steps(), [(ImportStepType.what, 0)]);
    expect(cubit.state.hasSomething, isFalse);
  });

  test('many are first offered as one', () {
    final cubit = _cubit(6)..next();
    expect(cubit.state.step.type, ImportStepType.group);
    cubit.askOneByOne(ImportKind.exercise);
    expect(cubit.state.step, (
      type: ImportStepType.question,
      kind: ImportKind.exercise,
      id: 1,
    ));
    expect(cubit.state.steps, hasLength(8));
  });

  test('an answer is for the exercise it was given about', () {
    final cubit = ImportCubit(
      incoming: _library(['DB Row']),
      current: _library(['Dumbbell Row', 'Leg Press']),
    );
    addTearDown(cubit.close);
    cubit
      ..answer([_exercise(1)], ImportPick.merge)
      ..refresh(_library(['Dumbbell Row', 'Leg Curl']));
    expect(cubit.state.merge.exerciseIds[1], 1);

    // Renamed in another tab, and one more there looks like the file's.
    cubit.refresh(_library(['Bench Press', 'Dumbbell Rows']));
    expect(cubit.state.isAnswered(_exercise(1)), isFalse);
    expect(cubit.state.merge.exerciseIds[1], isNot(2));
  });

  test('a name stays when the question had no answer yet', () {
    final cubit = _cubit(1);
    final question = cubit.state.questionOf(_exercise(1))!;
    cubit
      ..name(question, 'Row, heavy')
      ..answer([question.item], question.pick);
    expect(cubit.state.merge.exercises.single.title, 'Row, heavy');
  });
}
