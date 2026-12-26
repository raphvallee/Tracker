import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/workout_dates.dart';

void main() {
  group('CalendarGrid math', () {
    test('Monday-start grid, correct leading blanks and day count', () {
      final grid = CalendarGrid(2026, 3);
      expect(grid.days, hasLength(42));
      expect(grid.days.sublist(0, 6).where((d) => d != null), isEmpty);
      expect(grid.days[6], 1);
      expect(grid.days[36], 31);
      expect(grid.days.sublist(37).where((d) => d != null), isEmpty);
    });
  });

  group('WorkoutDateIndex', () {
    test('matches a full local-date scan for every month and the streak', () {
      // Random history over ~3 years, including future sessions and several
      // per day; Isar-like local DateTimes built from UTC instants.
      final random = Random(42);
      final now = DateTime.now();
      final starts = <DateTime>[
        for (var i = 0; i < 1500; i++)
          DateTime.fromMicrosecondsSinceEpoch(
            now.microsecondsSinceEpoch +
                (30 * Duration.secondsPerDay -
                        random.nextInt(1100 * Duration.secondsPerDay)) *
                    Duration.microsecondsPerSecond +
                random.nextInt(Duration.microsecondsPerSecond),
            isUtc: true,
          ).toLocal(),
        // An unbroken run ending today, so the streak crosses months.
        for (var d = 0; d < 45; d++)
          DateTime(now.year, now.month, now.day - d, 7 + d % 12),
      ];
      final index = WorkoutDateIndex.fromSessions([
        for (final start in starts) WorkoutSession(startTime: start),
      ]);

      for (var m = -40; m <= 2; m++) {
        final month = DateTime(now.year, now.month + m);
        final expected = {
          for (final start in starts)
            if (start.year == month.year && start.month == month.month)
              start.day,
        };
        expect(
          index.workoutDaysIn(month.year, month.month),
          expected,
          reason: '${month.year}-${month.month}',
        );
      }
      expect(index.currentStreak(), greaterThanOrEqualTo(45));
    });
  });

  group('WorkoutDateIndex as a list', () {
    test('agrees with a full scan on a long random history', () {
      final random = Random(11);
      final starts = <DateTime>[];
      var day = DateTime(2026, 11, 9, 20);
      for (var i = 0; i < 400; i++) {
        starts.add(day);
        day = day.subtract(Duration(hours: 6 + random.nextInt(60)));
      }
      final index = WorkoutDateIndex(starts);
      for (var i = 0; i < starts.length; i++) {
        final start = starts[i];
        expect(index.monthKeyAt(i), start.year * 100 + start.month);
        final sameMonth = starts
            .where((s) => s.year == start.year && s.month == start.month)
            .length;
        expect(index.countInMonth(start.year, start.month), sameMonth);
        final first = starts.indexWhere(
          (s) =>
              s.year == start.year &&
              s.month == start.month &&
              s.day == start.day,
        );
        expect(index.firstIndexOn(start), first);
      }
    });
  });

  group('currentStreak', () {
    test('backs up to the last workout day when today has none', () {
      final today = DateUtils.dateOnly(DateTime.now());
      final set = <DateTime>{
        DateTime(today.year, today.month, today.day - 1),
        DateTime(today.year, today.month, today.day - 2),
      };
      final index = WorkoutDateIndex.fromSessions([
        for (final day in set) WorkoutSession(startTime: day),
      ]);
      expect(index.currentStreak(), 2);
    });
  });
}
