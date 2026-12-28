import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_merge.dart';

ExerciseItem _row(
  int exercise,
  int sets,
  int reps, {
  bool linked = false,
  int? rest,
  int? variant,
  String? instructions,
}) => ExerciseItem(
  exerciseId: exercise,
  variantId: variant,
  supersetWithNext: linked,
  restSeconds: rest,
  sets: [
    for (var i = 0; i < sets; i++)
      PlannedSet(order: i, minReps: reps, instructions: instructions),
  ],
);

WorkoutSplitDay _day(int id, String title, List<ExerciseItem> rows) =>
    WorkoutSplitDay(
      id: id,
      title: title,
      exercises: [for (final (i, row) in rows.indexed) row..order = i],
    );

WorkoutSplit _split(List<WorkoutSplitDay> days, {String description = ''}) =>
    WorkoutSplit(
      title: 'Upper Lower',
      description: description,
      order: 3,
      lastDayId: 8,
      splitDays: [for (final (i, day) in days.indexed) day..order = i],
    )..id = 5;

SplitComparison _compare(
  WorkoutSplit mine,
  WorkoutSplit other, [
  Map<Object, bool> sides = const {},
]) => compareSplits(
  mine,
  other,
  sides: sides,
  exerciseOf: (id) => (name: 'E$id', timed: id == 9),
  variantOf: (id, variant) => 'V$variant',
);

/// Each day as "title#id: exercise×sets of the first set's reps", a link to
/// the next row as "+".
List<String> _plan(WorkoutSplit split) => [
  for (final day in split.splitDays)
    '${day.title}#${day.id}: ${[for (final row in day.exercises) '${row.exerciseId ?? row.pattern!.name}'
          'x${row.sets.length}x${row.sets.first.minReps}'
          '${row.supersetWithNext ? '+' : ''}'].join(' ')}',
];

void main() {
  test('a merge keeps what is here and gains what only the other has', () {
    final mine = _split([
      _day(1, 'Upper', [
        _row(1, 4, 8),
        _row(2, 3, 10, linked: true),
        _row(3, 3, 12),
        _row(4, 2, 15),
      ]),
      _day(2, 'Lower', [_row(5, 3, 5)]),
    ]);
    final other = _split([
      _day(1, 'upper', [
        _row(1, 3, 5),
        // Goes after the superset it would land in the middle of.
        _row(2, 3, 10),
        _row(6, 3, 12, linked: true),
        _row(9, 2, 45),
      ]),
      _day(2, 'Arms', [_row(7, 3, 10)]),
      _day(3, 'Lower', [_row(5, 3, 5)]),
    ]);
    final comparison = _compare(mine, other);

    expect(
      [for (final l in comparison.lines) (l.label, l.mine, l.theirs)],
      [
        ('Upper, E1', '4 × 8', '3 × 5'),
        ('Upper, E3', '3 × 12', null),
        ('Upper, E6', null, '3 × 12'),
        ('Upper, E9', null, '2 × 0:45'),
        ('Upper, E4', '2 × 15', null),
        ('Arms', null, '1 exercise'),
      ],
    );
    expect(comparison.same, 2);
    expect(comparison.reordered, isTrue);
    expect(_plan(comparison.merged.split), [
      'Upper#1: 1x4x8 2x3x10+ 3x3x12 6x3x12+ 9x2x45 4x2x15',
      'Arms#9: 7x3x10',
      'Lower#2: 5x3x5',
    ]);
    expect(comparison.merged.dayIds, {1: 1, 2: 9, 3: 2});
    expect(comparison.merged.split.splitDays.map((d) => d.order), [0, 1, 2]);
    // The split here is only read.
    expect(_plan(mine), [
      'Upper#1: 1x4x8 2x3x10+ 3x3x12 4x2x15',
      'Lower#2: 5x3x5',
    ]);

    // The other plan as a whole keeps the split and the days that stay.
    final replaced = comparison.replaced;
    expect(replaced.split.id, 5);
    expect(replaced.split.order, 3);
    expect(_plan(replaced.split).map((day) => day.split(':').first), [
      'upper#1',
      'Arms#9',
      'Lower#2',
    ]);
    expect(replaced.dayIds, {1: 1, 2: 9, 3: 2});
  });

  test('each line goes to the side it was given', () {
    final mine = _split([
      _day(1, 'Upper', [_row(1, 4, 8), _row(2, 3, 10), _row(3, 3, 12)]),
      _day(2, 'Lower', [_row(5, 3, 5)]),
    ]);
    final other = _split([
      _day(1, 'Upper', [_row(1, 3, 5), _row(3, 3, 12), _row(6, 3, 12)]),
    ], description: 'New block');
    final lines = _compare(mine, other).lines;
    expect(lines.map((l) => (l.label, l.takesTheirs)), [
      ('Description', true),
      ('Upper, E1', false),
      ('Upper, E2', false),
      ('Upper, E6', true),
      ('Lower', false),
    ]);

    final flipped = _compare(mine, other, {
      for (final line in lines) line.id: !line.takesTheirs,
    }).merged;
    expect(flipped.split.description, '');
    expect(_plan(flipped.split), ['Upper#1: 1x3x5 3x3x12']);
    expect(flipped.dayIds, {1: 1});

    // The answers mean the same once the split here was put in another order.
    final moved = _compare(
      _split([
        _day(2, 'Lower', [_row(5, 3, 5)]),
        _day(4, 'Core', [_row(8, 3, 20)]),
        _day(1, 'Upper', [_row(3, 3, 12), _row(2, 3, 10), _row(1, 4, 8)]),
      ]),
      other,
      {for (final line in lines) line.id: !line.takesTheirs},
    ).merged;
    expect(_plan(moved.split), ['Core#4: 8x3x20', 'Upper#1: 3x3x12 1x3x5']);
  });

  test('says rest, variants and instructions only where they differ', () {
    List<(String?, String?)> lines(ExerciseItem mine, ExerciseItem other) => [
      for (final line in _compare(
        _split([
          _day(1, 'A', [mine]),
        ]),
        _split([
          _day(1, 'A', [other]),
        ]),
      ).lines)
        (line.mine, line.theirs),
    ];
    expect(lines(_row(1, 3, 8, rest: 120), _row(1, 3, 8)), [
      ('3 × 8, rest 2:00', '3 × 8, default rest'),
    ]);
    // 0 was the default rest of old splits.
    expect(lines(_row(1, 3, 8, rest: 0), _row(1, 3, 8)), isEmpty);
    expect(lines(_row(1, 1, 8), _row(1, 1, 8, instructions: 'Pause')), [
      ('1 × 8', '1 × 8. Set 1: Pause'),
    ]);
    expect(lines(_row(1, 3, 8, variant: 1), _row(1, 3, 8, variant: 2)), [
      ('3 × 8, on V1', '3 × 8, on V2'),
    ]);
    // One that names no variant has nothing against the one here.
    expect(lines(_row(1, 3, 8, variant: 1), _row(1, 3, 8)), isEmpty);
    // A stranger's row with something else to say about each of its sets.
    final wordy = ExerciseItem(
      exerciseId: 1,
      sets: [
        for (var i = 0; i < maxRowSets; i++)
          PlannedSet(
            order: i,
            minReps: 8,
            instructions: '$i'.padRight(maxInstructionsLength, 'a'),
          ),
      ],
    );
    expect(
      lines(_row(1, maxRowSets, 8), wordy).single.$2,
      hasLength(lessThan(maxDescriptionLength)),
    );
  });

  test('what no longer fits does not say it comes along', () {
    WorkoutSplit days(int from) => _split([
      for (var i = 0; i < 40; i++) _day(i + 1, 'Day ${from + i}', []),
    ]);
    final comparison = _compare(days(0), days(100));
    expect(comparison.merged.split.splitDays, hasLength(maxPlanDays));
    expect(
      comparison.lines.where((l) => l.hasTheirs && l.takesTheirs),
      hasLength(maxPlanDays - 40),
    );
  });

  test('movements are rows like any other', () {
    ExerciseItem movement(int sets) => ExerciseItem(
      pattern: MovementPattern.chestPress,
      sets: [for (var i = 0; i < sets; i++) PlannedSet(order: i, minReps: 8)],
    );
    final comparison = _compare(
      _split([
        _day(1, 'A', [movement(3)]),
      ]),
      _split([
        _day(1, 'A', [movement(4)]),
      ]),
    );
    expect(
      comparison.lines.single.label,
      'A, ${MovementPattern.chestPress.label}',
    );
    expect(_plan(comparison.merged.split), ['A#1: chestPressx3x8']);
  });
}
