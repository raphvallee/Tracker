import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';

/// Asks for one day from [first] to [today], both included. Resolves to its
/// local midnight, or null when the sheet is swiped away.
Future<DateTime?> showDaySheet(
  BuildContext context, {
  required String title,
  required DateTime initial,
  required DateTime first,
  required DateTime today,
}) async {
  final days = await showEditSheet<_Days>(
    context,
    builder: (_) => _DaySheet(
      title: title,
      initial: (initial, null),
      first: first,
      today: today,
      range: false,
    ),
  );
  return days?.$1;
}

/// Asks for the days from one to another, from [first] to [today], both
/// included. One day alone is a range of that day. Resolves to local
/// midnights, or null when the sheet is swiped away.
Future<({DateTime from, DateTime to})?> showDayRangeSheet(
  BuildContext context, {
  required String title,
  required ({DateTime from, DateTime to})? initial,
  required DateTime first,
  required DateTime today,
}) async {
  final days = await showEditSheet<_Days>(
    context,
    builder: (_) => _DaySheet(
      title: title,
      initial: (initial?.from, initial?.to),
      first: first,
      today: today,
      range: true,
    ),
  );
  return switch (days) {
    (final from?, final to) => (from: from, to: to ?? from),
    _ => null,
  };
}

/// The first and the last day picked. The last is null until it is picked,
/// and always for a single day.
typedef _Days = (DateTime?, DateTime?);

class _DaySheet extends StatefulWidget {
  const _DaySheet({
    required this.title,
    required this.initial,
    required this.first,
    required this.today,
    required this.range,
  });

  final String title;
  final _Days initial;
  final DateTime first;
  final DateTime today;
  final bool range;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  static const double _maxWidth = 440;
  static const double _dayHeight = 40;

  /// The calendar's cells and header do not grow with the text. This much
  /// larger still fits them at 320 px, "September 2026" included.
  static const double _maxDayScale = 1.5;
  static const double _maxHeaderScale = 1.15;

  /// About how tall the calendar is: its header over seven rows.
  static const double _calendarHeight = 336;

  late _Days _days = (_local(widget.initial.$1), _local(widget.initial.$2));

  // Kept: the calendar would start over with a new one.
  late final FGridCalendarControl _months = _control();

  FGridCalendarControl _control() {
    final today = widget.today;
    // The calendar refuses a month outside its limits, which a changed clock
    // can ask for.
    final first = widget.first.isAfter(today) ? today : widget.first;
    final shown = widget.initial.$1 ?? today;
    return FGridCalendarControl(
      start: first,
      end: today,
      today: today,
      initial: shown.isBefore(first)
          ? first
          : shown.isAfter(today)
          ? today
          : shown,
    );
  }

  /// The calendar counts in UTC days, the app in local ones.
  static DateTime? _local(DateTime? day) =>
      day == null ? null : DateTime(day.year, day.month, day.day);

  void _pick(_Days days) =>
      setState(() => _days = (_local(days.$1), _local(days.$2)));

  String get _picked {
    final format = dateFormatOf(context);
    String label(DateTime day) =>
        shortDateLabel(day, format, now: widget.today);
    return switch (_days) {
      (final from?, final to?) when from != to =>
        '${label(from)} to ${label(to)}',
      (final from?, null) when widget.range =>
        '${label(from)}. Tap another day for a range.',
      (final from?, _) => label(from),
      _ => 'Tap the first day, then the last.',
    };
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    title: widget.title,
    description: _picked,
    actionLabel: 'Done',
    onAction: _days.$1 == null ? null : () => closeOwnRoute(context, _days),
    child: LaterFrame(
      frames: 1,
      height: _calendarHeight,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _calendar(math.min(constraints.maxWidth, _maxWidth)),
      ),
    ),
  );

  Widget _calendar(double width) => MaxWidth(
    max: _maxWidth,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxDayScale,
      child: DateFormatLocale(
        format: dateFormatOf(context),
        child: FCalendar.grid(
          headerBuilder: (_, _, _, header) => MediaQuery.withClampedTextScaling(
            maxScaleFactor: _maxHeaderScale,
            child: header,
          ),
          control: _months,
          selectionControl: widget.range
              ? FDateSelectionControl.liftedOpenRange(
                  value: _days,
                  onChange: _pick,
                )
              : FDateSelectionControl.liftedSingle(
                  value: _days.$1,
                  toggleable: false,
                  onChange: (day) => _pick((day, null)),
                ),
          // Every month as tall as the longest one: Done never moves.
          fixedWeeks: true,
          style: .delta(
            decoration: const .value(BoxDecoration()),
            padding: const .value(EdgeInsets.zero),
            dayPickerStyle: .delta(
              daySize: Size(width / DateTime.daysPerWeek, _dayHeight),
              firstDayOfWeek: () => DateTime.monday,
            ),
            monthPickerStyle: .delta(monthSize: Size(width / 3, _dayHeight)),
            yearPickerStyle: .delta(yearSize: Size(width / 3, _dayHeight)),
          ),
        ),
      ),
    ),
  );
}
