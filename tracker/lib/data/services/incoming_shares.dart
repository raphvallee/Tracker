import 'dart:async';

import 'package:flutter/services.dart';
import 'package:tracker/data/services/app_log.dart';

/// Splits handed to the app by the system: a `.tracksplit` file opened from
/// AirDrop, Quick Share, Files or a chat, or a `trackersplit:` link from a
/// QR code. The platform side (`AppDelegate.swift`, `MainActivity.kt`) keeps
/// each one's text until it is taken, so one that opened the app is not
/// lost before Flutter listens.
///
/// Platforms without the channel (desktop, tests) never hand anything.
class IncomingShares {
  IncomingShares({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_name);

  static const _name = 'tracker/incoming';

  final MethodChannel _channel;
  StreamController<String>? _controller;

  /// Every shared text, the one that opened the app first.
  Stream<String> get texts {
    final controller = _controller ??= StreamController<String>.broadcast(
      onListen: () {
        _channel.setMethodCallHandler((call) async {
          if (call.method == 'available') await _take();
        });
        unawaited(_take());
      },
    );
    return controller.stream;
  }

  Future<void> _take() async {
    try {
      final taken = await _channel.invokeListMethod<String>('take');
      for (final text in taken ?? const <String>[]) {
        _controller?.add(text);
      }
    } on MissingPluginException {
      // Not on this platform.
    } catch (error, stackTrace) {
      AppLog.error('incoming-share', error, stackTrace);
    }
  }
}
