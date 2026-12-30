import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/services/calendar_dates.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "today", "yesterday", a weekday within the last week, else "3 Mar" or
/// "Mar 3" (with the year when it is not this year's).
String dayLabel(DateTime date, DateTimeFormat format, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = calendarDaysBetween(date, today);
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return weekdayName(date);
  return dayMonthYearLabel(date, format, now: today);
}

/// "today", "yesterday", "3 days ago", "2 weeks ago", "5 months ago".
String agoLabel(DateTime date, {DateTime? now}) {
  final days = calendarDaysBetween(date, now ?? DateTime.now());
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 14) return '$days days ago';
  if (days < 60) return '${days ~/ 7} weeks ago';
  if (days < 730) return '${days ~/ 30} months ago';
  return '${days ~/ 365} years ago';
}

/// How long something ran: "under a minute", "12 min", "1 h 5 min".
String lengthLabel(Duration length) {
  final minutes = length.isNegative ? 0 : length.inMinutes;
  if (minutes < 1) return 'under a minute';
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h $rest min';
}

const _shortWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// "Monday".
String weekdayName(DateTime date) => _weekdays[date.weekday - 1];

/// "Mon".
String weekdayLabel(DateTime date) => _shortWeekdays[date.weekday - 1];

/// "November".
String monthName(int month) => _monthNames[month - 1];

/// "Nov".
String shortMonthName(int month) => _months[month - 1];

/// "9 Nov" or "Nov 9".
String dayMonthLabel(DateTime date, DateTimeFormat format) {
  final month = shortMonthName(date.month);
  return format.monthFirst ? '$month ${date.day}' : '${date.day} $month';
}

/// [dayMonthLabel], with the year when it is not this year's: "9 Nov 2025"
/// or "Nov 9, 2025".
String dayMonthYearLabel(
  DateTime date,
  DateTimeFormat format, {
  DateTime? now,
}) {
  final label = dayMonthLabel(date, format);
  if (date.year == (now ?? DateTime.now()).year) return label;
  return format.monthFirst ? '$label, ${date.year}' : '$label ${date.year}';
}

/// "November", with the year when it is not this year's: "November 2025".
String monthLabel(int year, int month, {DateTime? now}) =>
    year == (now ?? DateTime.now()).year
    ? monthName(month)
    : '${monthName(month)} $year';

/// "Mon 9 Nov" or "Mon, Nov 9", with the year when it is not this year's:
/// "Mon 9 Nov 2025" or "Mon, Nov 9, 2025".
String shortDateLabel(DateTime date, DateTimeFormat format, {DateTime? now}) =>
    '${weekdayLabel(date)}${format.monthFirst ? ',' : ''} '
    '${dayMonthYearLabel(date, format, now: now)}';

/// "18:04" or "6:04 PM", whose space never breaks over two lines.
String timeLabel(DateTime time, DateTimeFormat format) {
  final minute = _twoDigits(time.minute);
  if (format.hour24) return '${_twoDigits(time.hour)}:$minute';
  final hour = time.hour % 12;
  return '${hour == 0 ? 12 : hour}:$minute\u00A0'
      '${time.hour < 12 ? 'AM' : 'PM'}';
}

/// "Mon 9 Nov, 18:04" or "Mon, Nov 9, 6:04 PM".
String dateTimeLabel(DateTime time, DateTimeFormat format, {DateTime? now}) =>
    '${shortDateLabel(time, format, now: now)}, ${timeLabel(time, format)}';

/// "Mon 9 Nov, 18:04 to 19:16"; an end on another day names its date too.
String timeRangeLabel(
  DateTime start,
  DateTime? end,
  DateTimeFormat format, {
  DateTime? now,
}) {
  final from = dateTimeLabel(start, format, now: now);
  // An end equal to the start was never measured (see sessionLength).
  if (end == null || end == start) return from;
  final sameDay =
      end.year == start.year &&
      end.month == start.month &&
      end.day == start.day;
  return '$from to '
      '${sameDay ? timeLabel(end, format) : dateTimeLabel(end, format, now: now)}';
}
