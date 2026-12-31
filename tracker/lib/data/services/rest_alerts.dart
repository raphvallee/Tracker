import 'package:flutter/services.dart';
import 'package:tracker/data/services/app_log.dart';

/// Whether the phone lets the app say that a rest is over.
enum RestAlertAccess {
  /// It has not asked the person yet.
  unasked,
  allowed,
  refused,
}

/// The notification that a rest is over, for a phone that is locked or shows
/// another app. The system keeps it and shows it by itself, as the app does not
/// run then: `AppDelegate.swift` and `RestAlerts.kt`. Nothing leaves the phone.
///
/// Platforms without the channel (desktop, tests) never show one.
class RestAlerts {
  const RestAlerts();

  static const _channel = MethodChannel('tracker/rest');

  /// Has the system say it in [wait], in place of any it was to say before.
  /// False when it will not: the caller is then on its own.
  Future<bool> schedule(Duration wait) async =>
      await _call<bool>('schedule', wait.inMilliseconds) ?? false;

  /// Takes back what [schedule] asked for, shown already or not.
  Future<void> clear() => _call<void>('clear');

  /// Null where there are no such notifications.
  Future<RestAlertAccess?> access() async =>
      RestAlertAccess.values.asNameMap()[await _call<String>('access')];

  /// Asks the person, unless that was done before. The system asks once.
  Future<RestAlertAccess?> ask() async =>
      RestAlertAccess.values.asNameMap()[await _call<String>('ask')];

  /// The phone's own page to turn them on or off.
  Future<void> openSettings() => _call<void>('settings');

  /// Runs [onOpen] when one is tapped, and now if one opened the app.
  Future<void> listen(void Function() onOpen) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await _take(onOpen);
    });
    await _take(onOpen);
  }

  Future<void> _take(void Function() onOpen) async {
    if (await _call<bool>('takeOpened') ?? false) onOpen();
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      // Not on this platform.
    } catch (error, stackTrace) {
      AppLog.error('rest-alerts', error, stackTrace);
    }
    return null;
  }
}
