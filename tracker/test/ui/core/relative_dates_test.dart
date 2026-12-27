import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';

void main() {
  const dayFirst = DateTimeFormat(hour24: true, monthFirst: false);
  const monthFirst = DateTimeFormat(hour24: false, monthFirst: true);
  final now = DateTime(2026, 12, 20, 12);

  test('times read on either clock, noon and midnight included', () {
    for (final (hour, minute, on24, on12) in [
      (0, 5, '00:05', '12:05\u00A0AM'),
      (9, 30, '09:30', '9:30\u00A0AM'),
      (12, 5, '12:05', '12:05\u00A0PM'),
      (18, 4, '18:04', '6:04\u00A0PM'),
    ]) {
      final time = DateTime(2026, 11, 9, hour, minute);
      expect(timeLabel(time, dayFirst), on24);
      expect(timeLabel(time, monthFirst), on12);
    }
  });

  test('dates read in either order, with the year when it is not this one', () {
    final (thisYear, lastYear) = (DateTime(2026, 11, 9), DateTime(2025, 11, 9));
    String short(DateTime date, DateTimeFormat format) =>
        shortDateLabel(date, format, now: now);
    expect(short(thisYear, dayFirst), 'Mon 9 Nov');
    expect(short(thisYear, monthFirst), 'Mon, Nov 9');
    expect(short(lastYear, dayFirst), 'Sun 9 Nov 2025');
    expect(short(lastYear, monthFirst), 'Sun, Nov 9, 2025');
    expect(dayLabel(lastYear, dayFirst, now: now), '9 Nov 2025');
    expect(dayLabel(thisYear, monthFirst, now: now), 'Nov 9');
  });

  test('a range names the day of its end only when it is another day', () {
    final start = DateTime(2026, 11, 9, 18, 4);
    String range(DateTime? end, DateTimeFormat format) =>
        timeRangeLabel(start, end, format, now: now);
    final sameDay = DateTime(2026, 11, 9, 19, 16);
    expect(range(sameDay, dayFirst), 'Mon 9 Nov, 18:04 to 19:16');
    expect(
      range(sameDay, monthFirst),
      'Mon, Nov 9, 6:04\u00A0PM to 7:16\u00A0PM',
    );
    expect(
      range(DateTime(2026, 11, 10, 0, 5), monthFirst),
      'Mon, Nov 9, 6:04\u00A0PM to Tue, Nov 10, 12:05\u00A0AM',
    );
    expect(range(null, dayFirst), 'Mon 9 Nov, 18:04');
  });
}
