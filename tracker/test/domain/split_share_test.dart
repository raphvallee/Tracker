import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:math' show min;

import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';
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

/// A share whose split plans each of [exercises].
SplitBundle _planning(List<SharedExercise> exercises) => SplitBundle(
  exercises: exercises,
  splits: [
    SharedSplit(
      title: 'A',
      days: [
        SharedDay(
          title: 'Day',
          items: [
            for (var i = 0; i < exercises.length; i++)
              SharedItem(exercise: i, sets: const [SharedSet(reps: 5)]),
          ],
        ),
      ],
    ),
  ],
);

/// The code of any [json], whatever is in it.
String _codeOf(String json) =>
    '$splitCodePrefix'
    '${base64Url.encode(ZLibEncoder(raw: true).convert(utf8.encode(json)))}';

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
      expectRefused('{"a": ${'[' * 200000}${']' * 200000}}', 'shared split');
    });

    test('millions of characters, without reading them', () {
      const n = 6000000;
      expectRefused('{"a": [${'[],' * (n ~/ 2)}0]}', 'too big');
      // Long enough to overflow the stack of a RegExp.
      expectRefused('TRK2.${'a' * n * 2}', 'too big');
      expectRefused('TRK${'2' * n * 2}.a', "isn't a shared split");
    });

    // Reading a map takes time that grows with the square of its names when
    // they are made to share a hash: 1 MB of them took half a minute.
    test('more names, nesting or lists than any split has, without reading '
        'them', () {
      String file(String extra) =>
          '{"format":"tracker.splits","version":2,'
          '"splits":[{"title":"A"}],"x":$extra}';
      for (final extra in [
        jsonEncode({for (var i = 0; i < 101; i++) '$i': 0}),
        '${'[' * 32}${']' * 32}',
      ]) {
        expectRefused(file(extra), "isn't a shared split");
        expectRefused(_codeOf(file(extra)), "isn't a shared split");
      }
      // A million empty lists fit in the size limit and took a second to read.
      final lists = file('[${List.filled(100001, '[]').join(',')}]');
      expectRefused(lists, 'too big');
      expectRefused(_codeOf(lists), 'too big');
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
        'cannot be read',
      );
      expectRefused(file({'title': '  '}), 'cannot be read');
      // Letters that show nothing, and what a name keeps for emoji and
      // scripts: joiners, direction marks, selectors, tags, a lone accent.
      for (final unseen in [
        '\u3164\u2800',
        '\u200D\u200C',
        '\u200E \u061C',
        '\uFE0F',
        '\u{E0041}\u{E0100}',
        '\u0301',
      ]) {
        expectRefused(file({'title': unseen}), 'cannot be read');
      }
    });

    test('a code that inflates far past any split', () {
      expectRefused(
        _codeOf(
          '{"format":"tracker.splits","version":1,"x":"${'a' * 5000000}"}',
        ),
        'too big',
      );
    });
  });

  test('a row keeps its own rest, as a file and as a code', () {
    final split = _split();
    split.splitDays.last.exercises.first.restSeconds = 240;
    final bundle = SplitBundle.of([split], _library);
    for (final text in [bundle.toFileText(), bundle.toCode()]) {
      final days = parseSharedSplits(text).splits.single.days;
      expect(
        [for (final row in days.first.rows(idOf: (i) => i)) row.restSeconds],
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
    // Few enough of everything, but too many words.
    final bundle = SplitBundle(
      exercises: const [],
      splits: [
        SharedSplit(
          title: 'Big',
          days: [
            for (var d = 0; d < maxPlanDays; d++)
              SharedDay(
                title: 'Day',
                items: [
                  for (var i = 0; i < maxSharedDaySets ~/ maxRowSets; i++)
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

  test('more than the pages can show is refused, and not sent', () {
    SplitBundle of({
      int splits = 1,
      int days = 1,
      int rows = 0,
      int sets = maxRowSets,
      int name = 1,
    }) => SplitBundle(
      exercises: [SharedExercise(title: 'E' * name)],
      splits: [
        for (var i = 0; i < splits; i++)
          SharedSplit(
            title: 'S' * name,
            days: [
              for (var d = 0; d < days; d++)
                SharedDay(
                  title: 'D' * name,
                  items: [
                    for (var r = 0; r < rows; r++)
                      SharedItem(
                        exercise: 0,
                        sets: [
                          for (var k = 0; k < sets; k++)
                            const SharedSet(reps: 5),
                        ],
                      ),
                  ],
                ),
            ],
          ),
      ],
    );
    for (final (bundle, fits) in [
      (of(splits: maxSharedSplits, days: 7), true),
      (of(splits: maxSharedSplits + 1), false),
      (of(splits: 6, days: maxPlanDays), false),
      // 200 sets a day, 20,000 in all, then more of each.
      (of(splits: 2, days: 50, rows: 2), true),
      (of(splits: 3, days: 34, rows: 2), false),
      (of(rows: 3), false),
      // The text of the Splits page, then that of a day's own page.
      (of(splits: 2, days: 14, name: maxNameLength), true),
      (of(splits: 2, days: 15, name: maxNameLength), false),
      (of(rows: 29, sets: 1, name: maxNameLength), true),
      (of(rows: 30, sets: 1, name: maxNameLength), false),
    ]) {
      expect(bundle.fitsShare, fits);
      for (final text in [bundle.toFileText(), bundle.toCode()]) {
        expect(
          () => parseSharedSplits(text),
          fits ? returnsNormally : throwsA(isA<SplitShareException>()),
        );
      }
    }
  });

  test('a name is one line of whole characters', () {
    // JSON can spell half a character. Isar stores it, then can never read the
    // library again.
    final read = parseSharedSplits(
      r'''
{"format": "tracker.splits", "version": 2,
 "exercises": [{"title": "Bench\udfff\n\n\u0000press", "description": "a\r\nb\ud800",
                "primaryMuscles": ["chest", "chest"]}],
 "splits": [{"title": "\u202ePush\u2028\u200bPull \ud83d\udcaa", "days": []}]}''',
    );
    final exercise = read.exercises.single;
    expect(exercise.title, 'Bench\uFFFD   press');
    expect(exercise.description, 'a\nb\uFFFD');
    expect(exercise.primaryMuscles, [Muscle.chest]);
    expect(read.splits.single.title, 'Push Pull \u{1F4AA}');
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

  test('text larger than any real one never gets in', () {
    final huge = 'a${'\u0301' * 100000}';
    expect(clipText(huge, maxNameLength), isEmpty);
    expect(clipText('Bench $huge press', maxNameLength), 'Bench ');
    // Each as large as a character gets, but not all of a text: it has two
    // units for each character it may have. The marks would freeze the page
    // that shows them. The joined emoji and the Korean letters are drawn side
    // by side: 200 of either would be a name a hundred lines tall.
    for (final large in [
      'a${'\u0301' * 31}',
      List.filled(11, '\u{1F4AA}').join('\u200D'),
      '${'\u1100' * 31}\u1161',
    ]) {
      expect(large.characters, hasLength(1));
      expect(clipText(large * 200, 200), large * 12);
    }

    SplitBundle read(String title, String instructions) => parseSharedSplits(
      SplitBundle(
        splits: [
          SharedSplit(
            title: title,
            days: [
              SharedDay(
                title: 'Push',
                items: [
                  SharedItem(
                    exercise: 0,
                    sets: [SharedSet(reps: 8, instructions: instructions)],
                  ),
                ],
              ),
            ],
          ),
        ],
        exercises: const [SharedExercise(title: 'Bench')],
      ).toCode(),
    );
    expect(() => read(huge, ''), throwsA(isA<SplitShareException>()));
    final split = read('Push $huge', 'Slow $huge').splits.single;
    expect(split.title, 'Push');
    expect(split.days.single.items.single.sets.single.instructions, 'Slow');
  });

  test('ordinary text is kept whole, and cut between characters', () {
    for (final text in [
      'e\u0301',
      '👨🏽‍👩🏽‍👧🏽‍👦🏽',
      '👩🏽‍❤️‍💋‍👨🏿',
      '🏴󠁧󠁢󠁥󠁮󠁧󠁿',
      '🇫🇷',
      'Tập ngực',
      'क्षत्रिय व्यायाम',
      'ที่นี่ ออกกำลังกาย',
      'تَمَارِينُ الصَّدْرِ',
    ]) {
      // As much of it as a name has room for.
      final times = min(
        maxNameLength ~/ text.characters.length,
        maxNameLength * maxUnitsPerCharacter ~/ text.length,
      );
      expect(clipText(text * times, maxNameLength), text * times);
      final cut = clipText(text * 300, maxNameLength).characters;
      expect(cut.length, greaterThanOrEqualTo(times));
      expect((text * 300).characters.take(cut.length), cut);
    }
  });

  group('a share, added', () {
    final bundle = SplitBundle.of([_split()], _library);

    BackupMerge add(
      SplitBundle bundle, {
      List<Exercise> library = const [],
      List<WorkoutSplit> splits = const [],
      ImportChoices choices = const ImportChoices(),
    }) => planBackupMerge(
      Backup.ofShare(bundle),
      Backup(
        exportedAt: DateTime(2026),
        exercises: library,
        gyms: const [],
        splits: splits,
        sessions: const [],
      ),
      free: (exercise: 77, gym: 1, split: 50),
      choices: choices,
    );
    List<(int, String)> added(BackupMerge merge) => [
      for (final e in merge.exercises) (e.id, e.title),
    ];

    test('has a name shared twice once, but once per kind', () {
      SharedExercise press(String title, {bool timed = false}) =>
          SharedExercise(title: title, timed: timed);
      final merge = add(
        _planning([
          press('My Press'),
          press('My  Press', timed: true),
          press('my press'),
        ]),
      );
      expect(added(merge), [(77, 'My Press'), (78, 'My  Press 2')]);
      expect(merge.exerciseIds, {1: 77, 2: 78, 3: 77});
    });

    test('matches exercises by name, ignoring case, spaces, what does not '
        'show and the alphabet of a letter drawn the same', () {
      // A joiner, a direction mark, a tag, a Cyrillic "e" and a Greek "P"
      // would each make a second "Bench press" that reads like the first.
      expect(
        normalizedName('  b\u0435\u200Dnch \u200E  \u03A1RESS\u{E0041}'),
        'bench press',
      );
      // A name in such an alphabet still compares without case.
      expect(
        normalizedName('\u041A\u0440\u043E\u0441\u0441'),
        normalizedName('\u043A\u0440\u043E\u0441\u0441'),
      );
      final merge = add(
        bundle,
        library: [
          _exercise(40, '  b\u0435\u200Dnch \u200E  \u03A1RESS\u{E0041}'),
          _exercise(41, 'Lat pulldown'),
        ],
      );
      expect(added(merge), [(77, 'Overhead press')]);
      final days = merge.splits.single.splitDays;
      expect(days.first.exercises.map((e) => e.exerciseId), [40, 77]);
      expect(days.first.exercises.first.sets.first.isWarmup, isTrue);
      expect(
        days.last.exercises.map(
          (e) => (e.exerciseId, e.pattern, e.supersetWithNext),
        ),
        [(41, null, true), (null, MovementPattern.bicepsCurl, false)],
      );
    });

    test('never matches a timed exercise to a counted one', () {
      final timed = SplitBundle.of(
        [_split()],
        {
          for (final e in _library.values)
            e.id: _exercise(e.id, e.title, timed: e.title == 'Bench press'),
        },
      );
      final others = [
        _exercise(41, 'Lat pulldown'),
        _exercise(42, 'Overhead press'),
      ];
      expect(
        added(add(timed, library: [_exercise(40, 'Bench press'), ...others])),
        [(77, 'Bench press 2')],
      );
      // Imported again, it finds the one it added.
      expect(
        added(
          add(
            timed,
            library: [
              _exercise(40, 'Bench press'),
              _exercise(43, 'Bench press 2', timed: true),
              ...others,
            ],
          ),
        ),
        isEmpty,
      );
    });

    test('never numbers onto a name the file has, and clips a long one', () {
      final long = 'a' * maxNameLength;
      final merge = add(
        _planning(const [
          SharedExercise(title: 'Hold', timed: true),
          SharedExercise(title: 'Hold 2', timed: true),
        ]),
        library: [_exercise(1, 'Hold')],
      );
      expect(added(merge), [(77, 'Hold 3'), (78, 'Hold 2')]);

      final numbered = matchExercise(long, true, {
        nameAndKind(long, false): 1,
      }, const {});
      expect(numbered.title, hasLength(maxNameLength));
      expect(numbered.title, endsWith(' 2'));
    });

    test('matches the kind it needs among library names used twice', () {
      final merge = add(
        _planning(const [SharedExercise(title: 'Hold', timed: true)]),
        library: [_exercise(1, 'Hold'), _exercise(2, 'hold', timed: true)],
      );
      expect(merge.exerciseIds, {1: 2});
    });

    test('leaves out an exercise no day plans', () {
      final merge = add(
        const SplitBundle(
          exercises: [SharedExercise(title: 'Junk')],
          splits: [SharedSplit(title: 'A')],
        ),
      );
      expect(merge.exercises, isEmpty);
    });

    test('numbers a split whose name is taken', () {
      final merge = add(
        SplitBundle.of([_split(), _split()], _library),
        splits: [
          WorkoutSplit(title: 'push pull legs')..id = 1,
          WorkoutSplit(title: 'Push Pull Legs 2')..id = 2,
        ],
      );
      expect(merge.splits.map((s) => s.title), [
        'Push Pull Legs 3',
        'Push Pull Legs 4',
      ]);
    });

    test('asks about a split that is here, and adds nothing it has not to', () {
      final here = add(bundle);
      // Under another name, and still the same plan.
      final mine = here.splits.single..title = 'My PPL';
      BackupMerge again(ImportPick? pick) => add(
        bundle,
        library: here.exercises,
        splits: [mine],
        choices: pick == null
            ? const ImportChoices()
            : const ImportChoices().withPick([
                (kind: ImportKind.split, id: 1),
              ], pick),
      );

      final asked = again(null);
      expect(asked.questions.single.pick, ImportPick.mine);
      expect(asked.questions.single.options, [
        ImportPick.keepBoth,
        ImportPick.mine,
      ]);
      expect(asked.isEmpty, isTrue);
      expect(again(ImportPick.keepBoth).splits.map((s) => s.title), [
        'Push Pull Legs',
      ]);
    });

    test('brings only the exercises of what is taken from it', () {
      final mine = WorkoutSplit(
        title: 'Push Pull Legs',
        splitDays: [WorkoutSplitDay(id: 1, title: 'Legs', order: 0)],
        lastDayId: 1,
      )..id = 9;
      BackupMerge pick(ImportPick pick) => add(
        bundle,
        library: [_exercise(40, 'BB Bench Press')],
        splits: [mine],
        choices: const ImportChoices().withPick([
          (kind: ImportKind.split, id: 1),
        ], pick),
      );

      final kept = pick(ImportPick.mine);
      expect(kept.isEmpty, isTrue);
      // Not even a question about an exercise it would have needed.
      expect(kept.questions, hasLength(1));

      final merged = pick(ImportPick.merge);
      expect(merged.questions.map((q) => q.kind), [
        ImportKind.exercise,
        ImportKind.split,
      ]);
      expect(added(merged).map((e) => e.$2), contains('Bench press'));
      expect(merged.changedSplits.single.id, 9);
    });
  });
}
