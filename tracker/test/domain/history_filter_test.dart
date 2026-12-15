import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/fuzzy_search.dart';
import 'package:tracker/domain/services/history_filter.dart';

void main() {
  const names = {1: 'Bench Press', 2: 'Squat', 3: 'Incline Bench Press'};
  final now = DateTime(2026, 11, 12, 12);

  HistoryEntry entry({
    int id = 1,
    required DateTime start,
    int minutes = 60,
    List<int> exercises = const [1],
    int working = 3,
    int? splitId = 1,
    int? dayIndex = 0,
    int? gymId = 1,
    String title = 'Push',
  }) {
    final sets = <WorkoutSet>[
      for (final exercise in exercises) ...[
        for (var i = 0; i < working; i++)
          WorkoutSet(exerciseId: exercise, weight: 80, reps: 8),
      ],
    ];
    final session = WorkoutSession(
      title: title,
      startTime: start,
      endTime: start.add(Duration(minutes: minutes)),
      gymId: gymId,
      sets: sets,
      splitId: splitId,
      splitDayIndex: dayIndex,
    )..id = id;
    return HistoryEntry.of(
      session,
      splitName: splitId == null ? null : 'Push Pull Legs',
      dayName: splitId == null ? null : title,
      gymName: 'Iron Temple',
      exerciseNames: names,
    );
  }

  group('HistoryFilter', () {
    final tuesday = entry(start: DateTime(2026, 11, 10, 18), minutes: 75);
    final friday = entry(
      id: 2,
      start: DateTime(2026, 11, 6, 18),
      minutes: 40,
      exercises: [1, 2],
      working: 5,
      dayIndex: 2,
      gymId: 2,
      title: 'Legs',
    );
    final free = entry(
      id: 3,
      start: DateTime(2025, 12, 30, 9),
      splitId: null,
      dayIndex: null,
      title: 'Arms',
    );
    final all = [tuesday, friday, free];

    List<int> ids(HistoryFilter filter) => [
      for (final e in all)
        if (filter.matches(e, now)) e.id,
    ];

    test('parts combine, and count toward the badge', () {
      const filter = HistoryFilter(
        splitIds: {1},
        weekdays: {DateTime.tuesday},
        minMinutes: 60,
      );
      expect(filter.activeCount, 3);
      expect(ids(filter), [1]);
    });
  });

  group('searchHistory', () {
    final legs = entry(
      start: DateTime(2026, 11, 10),
      exercises: [2],
      title: 'Legs',
    );
    final push = entry(id: 2, start: DateTime(2026, 11, 9));

    test('a typo still finds the workout', () {
      final found = searchHistory(
        [legs, push],
        query: FuzzyQuery('sqaut'),
        filter: HistoryFilter.none,
        now: now,
      );
      expect(found, [legs]);
    });

    test('search and filters both apply', () {
      final found = searchHistory(
        [legs, push],
        query: FuzzyQuery('iron templ'),
        filter: const HistoryFilter(exerciseIds: {1}),
        now: now,
      );
      expect(found, [push]);
    });
  });
}
