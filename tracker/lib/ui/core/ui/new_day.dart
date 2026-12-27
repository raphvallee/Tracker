import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/domain/services/calendar_dates.dart';

/// For a page that shows "today", "yesterday" or a streak: [onNewDay] runs
/// when the date changes under it. One timer waits for midnight, and a
/// return to the app checks again, since a timer does not count the time a
/// phone sleeps.
mixin NewDay<T extends StatefulWidget> on State<T> {
  late DateTime _day;
  Timer? _midnight;
  late final AppLifecycleListener _resume;

  @protected
  void onNewDay();

  /// The clock the day is read from.
  @protected
  DateTime now() => DateTime.now();

  @override
  void initState() {
    super.initState();
    _day = now();
    _resume = AppLifecycleListener(onResume: _check);
    _wait();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _resume.dispose();
    super.dispose();
  }

  void _wait() {
    _midnight?.cancel();
    final at = now();
    _midnight = Timer(
      DateTime(at.year, at.month, at.day + 1).difference(at),
      _check,
    );
  }

  void _check() {
    final at = now();
    final changed = calendarDaysBetween(_day, at) != 0;
    _day = at;
    _wait();
    if (changed) onNewDay();
  }
}
