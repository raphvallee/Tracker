import 'dart:convert';
import 'dart:io' show ZLibEncoder;

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/split_share.dart';

Exercise _exercise(
  int id,
  String title, {
  Equipment eq = Equipment.barbell,
  bool timed = false,
}) => Exercise(
  title: title,
  primaryMuscle: [Muscle.chest],
  secondaryMuscle: [Muscle.triceps],
  equipment: [eq],
  movementPatterns: [MovementPattern.chestPress],
  timed: timed,
)..id = id;

WorkoutSplit _split() => WorkoutSplit(
  title: 'Push Pull Legs',
  description: 'Six days',
  splitDays: [
    // Saved out of order: the bundle follows `order`.
    WorkoutSplitDay(
      title: 'Pull',
      order: 1,
      exercises: [
        ExerciseItem(
          exerciseId: 3,
          order: 0,
          supersetWithNext: true,
          sets: [PlannedSet(order: 0, minReps: 8, maxReps: 12)],
        ),
        ExerciseItem(
          pattern: MovementPattern.bicepsCurl,
          order: 1,
          sets: [PlannedSet(order: 0, minReps: 12)],
        ),
      ],
    ),
    WorkoutSplitDay(
      title: 'Push',
      order: 0,
      exercises: [
        ExerciseItem(
          exerciseId: 1,
          order: 1,
          sets: [PlannedSet(order: 0, minReps: 10)],
        ),
        ExerciseItem(
          exerciseId: 2,
          order: 0,
          sets: [
            PlannedSet(
              order: 1,
              minReps: 6,
              maxReps: 8,
              instructions: 'Pause on your chest',
            ),
            PlannedSet(order: 0, minReps: 10, isWarmup: true),
          ],
        ),
        // Deleted from the library since: left out.
        ExerciseItem(exerciseId: 99, order: 2, sets: [PlannedSet(minReps: 5)]),
      ],
    ),
  ],
);

final _library = {
  // Held for a time: the round trips must keep it, or its targets turn
  // from seconds into reps.
  1: _exercise(1, 'Overhead press', timed: true),
  2: _exercise(2, 'Bench press'),
  3: _exercise(3, 'Lat pulldown', eq: Equipment.cable),
};

void main() {
  group('SplitBundle.of', () {
    test('follows the saved order and names exercises once each', () {
      final bundle = SplitBundle.of([_split()], _library);
      final split = bundle.splits.single;
      expect(split.days.map((d) => d.title), ['Push', 'Pull']);
      final push = split.days.first;
      expect(push.items.map((i) => bundle.exercises[i.exercise!].title), [
        'Bench press',
        'Overhead press',
      ]);
      expect(push.items.first.sets.first.warmup, isTrue);
      expect(push.items.first.sets.last.maxReps, 8);
      expect(bundle.exercises, hasLength(3));
      expect(split.days.last.items.last.movement, MovementPattern.bicepsCurl);
      expect(split.exerciseCount, 4);
      expect(split.workingSetCount + split.warmupCount, 5);
    });
  });

  group('round trips', () {
    final bundle = SplitBundle.of([_split()], _library);

    void expectSame(SplitBundle read) {
      expect(jsonEncode(read.toJson()), jsonEncode(bundle.toJson()));
    }

    test('the file is readable JSON', () {
      final text = bundle.toFileText();
      expect(text, contains('"format": "tracker.splits"'));
      expectSame(parseSharedSplits(text));
    });

    test('the code, the QR link and a whole chat message', () {
      final code = bundle.toCode();
      expect(code, startsWith(splitCodePrefix));
      expect(code, isNot(contains('=')));
      expectSame(parseSharedSplits(code));
      expectSame(parseSharedSplits(bundle.toLink()));
      expectSame(parseSharedSplits('Look at this:\n${bundle.toMessage()} 💪'));
      expect(bundle.toMessage(), contains('a 2-day split'));
    });

    test('the code is short enough for a QR code', () {
      expect(bundle.toLink().length, lessThan(1000));
    });

    test('keeps the exercise details a new library needs', () {
      final read = parseSharedSplits(bundle.toCode());
      final exercise = read.exercises.first.toExercise();
      final sets = read.splits.single.days.first.items.first.sets;
      expect(sets.last.instructions, 'Pause on your chest');
      expect(exercise.primaryMuscle, [Muscle.chest]);
      expect(exercise.secondaryMuscle, [Muscle.triceps]);
      expect(exercise.movementPatterns, [MovementPattern.chestPress]);
    });
  });

  group('parseSharedSplits refuses', () {
    void expectRefused(String text, String message) => expect(
      () => parseSharedSplits(text),
      throwsA(
        isA<SplitShareException>().having(
          (e) => e.message,
          'message',
          contains(message),
        ),
      ),
    );

    test('text without a split', () {
      expectRefused('hello there', "isn't a shared split");
      expectRefused('{"format": "something else"}', "isn't a shared split");
      expectRefused('{not json', "isn't a shared split");
      // Read, but not writable again to measure it.
      expectRefused('{"a": 1e999}', "can't be read");
      expectRefused('{"a": ${'[' * 200000}${']' * 200000}}', "can't be read");
    });

    test('a code cut short', () {
      final code = SplitBundle.of([_split()], _library).toCode();
      expectRefused(code.substring(0, code.length ~/ 2), 'cut short');
    });

    test('a newer format', () {
      expectRefused('TRK3.abc', 'newer version');
      expectRefused(
        '{"format": "tracker.splits", "version": 3, "splits": []}',
        'newer version',
      );
    });

    test('references out of range and missing names', () {
      String file(Object split) => jsonEncode({
        'format': splitFormat,
        'version': 1,
        'exercises': [
          {
            'title': 'Squat',
            'primaryMuscles': ['quadriceps'],
          },
        ],
        'splits': [split],
      });
      expectRefused(
        file({
          'title': 'A',
          'days': [
            {
              'title': 'Day',
              'exercises': [
                {'exercise': 4, 'sets': <Object>[]},
              ],
            },
          ],
        }),
        "can't be read",
      );
      expectRefused(file({'title': '  '}), "can't be read");
    });

    test('a code that inflates far past any split', () {
      final huge = utf8.encode(
        '{"format":"tracker.splits","version":1,"x":"${'a' * 5000000}"}',
      );
      final code =
          '$splitCodePrefix'
          '${base64Url.encode(ZLibEncoder(raw: true).convert(huge))}';
      expectRefused(code, 'too big');
    });
  });

  test('a row keeps its own rest, as a file and as a code', () {
    final split = _split();
    split.splitDays.last.exercises.first.restSeconds = 240;
    final bundle = SplitBundle.of([split], _library);
    for (final text in [bundle.toFileText(), bundle.toCode()]) {
      final plan = planSplitImport(
        parseSharedSplits(text),
        library: const [],
        splitTitles: const [],
      );
      final days = plan.daysOf(plan.bundle.splits.single, {0: 1, 1: 2, 2: 3});
      expect(
        [for (final row in days.first.exercises) row.restSeconds],
        [null, 240],
      );
    }
    // A hostile one is capped, not handed to a timer.
    final huge = SharedItem.fromJson({
      'exercise': 0,
      'restSeconds': 1 << 62,
    }, 1);
    expect(huge.restSeconds, maxRestSeconds);
  });

  test('a title that looks like a code or a file leaves the message whole', () {
    for (final title in ['{Push}', 'Pull TRK2.0', 'TRK3.cycle']) {
      final bundle = SplitBundle.of([_split()..title = title], _library);
      expect(parseSharedSplits(bundle.toMessage()).splits.single.title, title);
    }
  });

  test('a plan too big for a code is too big as a file', () {
    final bundle = SplitBundle(
      exercises: const [],
      splits: [
        SharedSplit(
          title: 'Big',
          days: [
            SharedDay(
              title: 'Day',
              description: 'a' * maxDescriptionLength,
              items: [
                for (var i = 0; i < maxDayRows; i++)
                  SharedItem.movement(
                    MovementPattern.bicepsCurl,
                    sets: [
                      for (var k = 0; k < maxRowSets; k++)
                        SharedSet(reps: 5, instructions: 'a' * 300),
                    ],
                  ),
              ],
            ),
            for (var d = 0; d < 2; d++)
              SharedDay(
                title: 'Day',
                items: [
                  for (var i = 0; i < maxDayRows; i++)
                    SharedItem.movement(
                      MovementPattern.bicepsCurl,
                      sets: [
                        for (var k = 0; k < maxRowSets; k++)
                          SharedSet(reps: 5, instructions: 'a' * 300),
                      ],
                    ),
                ],
              ),
          ],
        ),
      ],
    );
    expect(bundle.fitsShare, isFalse);
    for (final text in [bundle.toFileText(), bundle.toCode()]) {
      expect(
        () => parseSharedSplits(text),
        throwsA(
          isA<SplitShareException>().having(
            (e) => e.message,
            'message',
            contains('too big'),
          ),
        ),
      );
    }
  });

  test('unknown muscles from a newer app are skipped', () {
    final read = parseSharedSplits(
      jsonEncode({
        'format': splitFormat,
        'version': 1,
        'exercises': [
          {
            'title': 'Neck curl',
            'primaryMuscles': ['neck', 'traps'],
            'movements': ['twist'],
          },
        ],
        'splits': [
          {
            'title': 'Neck day',
            'days': [
              {
                'title': 'Neck',
                'exercises': [
                  {'exercise': 0},
                ],
              },
            ],
          },
        ],
      }),
    );
    expect(read.exercises.single.primaryMuscles, [Muscle.traps]);
    expect(read.exercises.single.movements, isEmpty);
    // A row without sets gets the default target where it is used.
    expect(read.splits.single.days.single.items.single.sets, isEmpty);
  });

  test('everything at the plan limits is read back as it was', () {
    final title = 'a' * (maxNameLength - 1) + '\u{1F4AA}';
    final bundle = SplitBundle(
      exercises: const [],
      splits: [
        SharedSplit(
          title: title,
          days: [
            for (var d = 0; d < maxPlanDays; d++)
              SharedDay(
                title: 'Day',
                items: [
                  if (d == 0)
                    for (var i = 0; i < maxDayRows; i++)
                      SharedItem.movement(
                        MovementPattern.bicepsCurl,
                        sets: [
                          if (i == 0)
                            for (var k = 0; k < maxRowSets; k++)
                              SharedSet(reps: maxHoldTarget),
                        ],
                      ),
                ],
              ),
          ],
        ),
      ],
    );
    final read = parseSharedSplits(bundle.toCode());
    expect(jsonEncode(read.toJson()), jsonEncode(bundle.toJson()));
  });

  test('a missing or unknown muscle never refuses a share', () {
    SharedExercise read(Map<String, Object> exercise) =>
        SharedExercise.fromJson(exercise);
    expect(
      read({
        'title': 'A',
        'movements': ['chestPress'],
      }).primaryMuscles,
      isNotEmpty,
    );
    expect(
      read({
        'title': 'B',
        'primaryMuscles': ['neck'],
      }).primaryMuscles,
      isEmpty,
    );
  });

  group('planSplitImport', () {
    final bundle = SplitBundle.of([_split()], _library);

    test('matches exercises by name, ignoring case and spaces', () {
      final plan = planSplitImport(
        bundle,
        library: [
          _exercise(40, '  bench   PRESS'),
          _exercise(41, 'Lat pulldown'),
        ],
        splitTitles: const [],
      );
      final bench = bundle.exercises.indexWhere(
        (e) => e.title == 'Bench press',
      );
      final ohp = bundle.exercises.indexWhere(
        (e) => e.title == 'Overhead press',
      );
      expect(plan.existing[bench], 40);
      expect(plan.newExercises, [ohp]);
      expect(plan.isNew(ohp), isTrue);

      final days = plan.daysOf(bundle.splits.single, {ohp: 77});
      expect(days.first.exercises.map((e) => e.exerciseId), [40, 77]);
      expect(days.first.exercises.first.sets.first.isWarmup, isTrue);
      expect(
        days.last.exercises.map(
          (e) => (e.exerciseId, e.pattern, e.supersetWithNext),
        ),
        [(41, null, true), (null, MovementPattern.bicepsCurl, false)],
      );
    });

    test('numbers a split whose name is taken', () {
      final plan = planSplitImport(
        SplitBundle.of([_split(), _split()], _library),
        library: const [],
        splitTitles: const ['push pull legs', 'Push Pull Legs 2'],
      );
      expect(plan.titles, ['Push Pull Legs 3', 'Push Pull Legs 4']);
    });
  });
}
