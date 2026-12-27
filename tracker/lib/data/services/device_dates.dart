import 'package:flutter/services.dart';
import 'package:tracker/data/services/app_log.dart';

/// How the device writes dates and times; null for what it does not say.
typedef DeviceDateFormat = ({bool? hour24, bool? monthFirst});

/// The date and time format picked in the device's own settings, which
/// Flutter leaves out (the order of dates) or, on iOS, only sends again by
/// chance (the 24-hour switch). `AppDelegate.swift` and `MainActivity.kt`
/// read them; Android says nothing about the switch, as Flutter follows it
/// there by itself.
///
/// Platforms without the channel (desktop, tests) say nothing.
class DeviceDates {
  const DeviceDates();

  static const _channel = MethodChannel('tracker/dates');

  static const DeviceDateFormat unknown = (hour24: null, monthFirst: null);

  Future<DeviceDateFormat> read() async {
    try {
      final format = await _channel.invokeMapMethod<String, Object?>('read');
      final hour24 = format?['hour24'];
      final monthFirst = format?['monthFirst'];
      return (
        hour24: hour24 is bool ? hour24 : null,
        monthFirst: monthFirst is bool ? monthFirst : null,
      );
    } on MissingPluginException {
      // Not on this platform.
    } catch (error, stackTrace) {
      AppLog.error('device-dates', error, stackTrace);
    }
    return unknown;
  }

  /// Runs [onChange] when the device says its format changed while the app
  /// runs; null stops it.
  void listen(void Function()? onChange) => _channel.setMethodCallHandler(
    onChange == null
        ? null
        : (call) async {
            if (call.method == 'changed') onChange();
          },
  );
}
