/// Date arithmetic on calendar fields. Elapsed time is the wrong measure for
/// days: the day the clocks change is 23 or 25 hours long.
library;

/// How many calendar days [to] is after [from], whatever their clock times.
/// Negative when [to] is on an earlier day.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Midnight [months] calendar months before [date]'s day. A day the target
/// month does not have becomes its last one: a month before 31 March is the
/// end of February, not early March.
DateTime monthsBack(DateTime date, int months) {
  final lastDay = DateTime(date.year, date.month - months + 1, 0);
  return date.day < lastDay.day
      ? DateTime(lastDay.year, lastDay.month, date.day)
      : lastDay;
}
