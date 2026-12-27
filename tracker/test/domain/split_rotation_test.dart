import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_rotation.dart';

WorkoutSplit _split(int id, List<String> days, {int order = 0}) => WorkoutSplit(
  title: 'Split $id',
  order: order,
  splitDays: [
    for (final (i, day) in days.indexed) WorkoutSplitDay(title: day, id: i + 1),
  ],
)..id = id;

/// A visit of the day at position [day] as the split was made.
SplitDayVisit _visit(int split, int day, int date) => SplitDayVisit(
  splitId: split,
  dayId: day + 1,
  startTime: DateTime(2026, 3, date),
);

void main() {
  final ppl = _split(1, ['Push', 'Pull', 'Legs']);
  final upperLower = _split(2, ['Upper', 'Lower'], order: 1);

  group('upNext', () {
    test('a split never trained starts at its first day', () {
      final next = upNext([ppl, upperLower], const []);
      expect(next!.split, ppl);
      expect(next.dayIndex, 0);
      expect(next.lastDone, isEmpty);
    });

    test('follows the day after the last one trained, wrapping around', () {
      expect(upNext([ppl], [_visit(1, 0, 1)])!.dayIndex, 1);
      expect(upNext([ppl], [_visit(1, 0, 1), _visit(1, 1, 3)])!.dayIndex, 2);
      expect(
        upNext([ppl], [_visit(1, 2, 5), _visit(1, 1, 3)])!.dayIndex,
        0,
        reason: 'visits come in any order',
      );
    });

    test('the current split wins over the most recent one', () {
      final next = upNext(
        [ppl, upperLower],
        [_visit(1, 0, 1), _visit(2, 0, 4)],
        currentSplitId: 1,
      );
      expect(next!.split, ppl);
      expect(next.dayIndex, 1);
    });

    test('a deleted current split falls back to the most recent one', () {
      final next = upNext([ppl], [_visit(1, 1, 2)], currentSplitId: 99);
      expect(next!.split, ppl);
      expect(next.dayIndex, 2);
    });

    test('a removed day still moves the rotation on', () {
      expect(upNext([ppl], [_visit(1, 5, 2)])!.dayIndex, 0);
    });

    test('follows a day, not its place, after days move or go', () {
      // Legs moved first and Push removed; Pull was trained last.
      final edited = _split(1, const [])
        ..splitDays = [ppl.splitDays[2], ppl.splitDays[1]];
      final visits = [_visit(1, 1, 3), _visit(1, 0, 1)];
      final next = upNext([edited], visits)!;
      expect(next.day!.title, 'Legs');
      expect(next.lastDone, {2: DateTime(2026, 3, 3)});
    });

    test('a removed day keeps its id to itself', () {
      final split = _split(1, ['Push', 'Pull'])..assignDayIds();
      split.splitDays = [split.splitDays.first];
      split
        ..splitDays = [...split.splitDays, WorkoutSplitDay(title: 'Legs')]
        ..assignDayIds();
      expect(split.splitDays.map((day) => day.id), [1, 3]);
    });

    test('no splits, or a split without days', () {
      expect(upNext(const [], [_visit(1, 0, 1)]), isNull);
      final empty = _split(3, const []);
      final next = upNext([empty], const []);
      expect(next!.dayIndex, isNull);
      expect(next.day, isNull);
    });
  });
}
