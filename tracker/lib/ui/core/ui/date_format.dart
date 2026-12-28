import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/data/services/device_dates.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';

/// Wrapped around the app: what the device says about dates and times, read
/// again whenever the app comes back to the front.
class DeviceDatesScope extends StatefulWidget {
  const DeviceDatesScope({
    super.key,
    this.device = const DeviceDates(),
    this.initial,
    required this.child,
  });

  final DeviceDates device;

  /// What was read before the first frame; null when that took too long.
  final DeviceDateFormat? initial;

  final Widget child;

  @override
  State<DeviceDatesScope> createState() => _DeviceDatesScopeState();
}

class _DeviceDatesScopeState extends State<DeviceDatesScope>
    with WidgetsBindingObserver {
  late DeviceDateFormat _format = widget.initial ?? DeviceDates.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.device.listen(_read);
    if (widget.initial == null) _read();
  }

  @override
  void dispose() {
    widget.device.listen(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read();
  }

  /// The region may be another one, which [_regionMonthFirst] reads.
  @override
  void didChangeLocales(List<Locale>? locales) {
    setState(() {});
    _read();
  }

  void _read() => unawaited(
    widget.device.read().then((format) {
      if (mounted && format != _format) setState(() => _format = format);
    }),
  );

  @override
  Widget build(BuildContext context) => _InheritedDeviceDates(
    format: (
      hour24: _format.hour24,
      monthFirst: _format.monthFirst ?? _regionMonthFirst(),
    ),
    child: widget.child,
  );
}

/// The device's own region: the app's locale is always English.
bool _regionMonthFirst() =>
    monthFirstIn(WidgetsBinding.instance.platformDispatcher.locale.countryCode);

class _InheritedDeviceDates extends InheritedWidget {
  const _InheritedDeviceDates({required this.format, required super.child});

  final DeviceDateFormat format;

  @override
  bool updateShouldNotify(_InheritedDeviceDates oldWidget) =>
      format != oldWidget.format;
}

/// How dates and times are written, for the labels in `relative_dates.dart`:
/// as Settings says, or as the device does. Read while building, [context]
/// builds again when either changes; safe to read from a callback too.
DateTimeFormat dateFormatOf(BuildContext context) {
  final settings = settingsOf(context, DisplaySetting.dates);
  final device = _deviceFormatOf(context);
  return DateTimeFormat(
    hour24: switch (settings?.timeFormat ?? TimeFormat.system) {
      TimeFormat.system =>
        device?.hour24 ?? MediaQuery.alwaysUse24HourFormatOf(context),
      TimeFormat.twelveHour => false,
      TimeFormat.twentyFourHour => true,
    },
    monthFirst: monthFirstOf(context, settings?.dateOrder ?? DateOrder.system),
  );
}

/// Whether [order] puts the month first on this device.
bool monthFirstOf(BuildContext context, DateOrder order) => switch (order) {
  DateOrder.system =>
    _deviceFormatOf(context)?.monthFirst ?? _regionMonthFirst(),
  DateOrder.dayFirst => false,
  DateOrder.monthFirst => true,
};

DeviceDateFormat? _deviceFormatOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_InheritedDeviceDates>()?.format;

/// Has the Forui calendars and pickers in [child] write and speak dates in
/// [format]: they only know the formats of a locale.
class DateFormatLocale extends StatelessWidget {
  const DateFormatLocale({
    super.key,
    required this.format,
    required this.child,
  });

  final DateTimeFormat format;
  final Widget child;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    locale: switch (format) {
      DateTimeFormat(monthFirst: true) => const Locale('en', 'US'),
      DateTimeFormat(hour24: true) => const Locale('en', 'GB'),
      // The British one has no 12-hour clock.
      _ => const Locale('en', 'AU'),
    },
    child: child,
  );
}
