import 'dart:async';

import 'package:flutter/services.dart';
import 'package:tracker/data/services/app_log.dart';

/// Splits handed to the app by the system: a `.tracksplit` file opened from
/// AirDrop, Quick Share, Files or a chat, or a `trackersplit:` link from a
/// QR code. The platform side (`AppDelegate.swift`, `MainActivity.kt`) keeps
/// each one's bytes until it is taken, so one that opened the app is not
/// lost before Flutter listens.
///
/// Platforms without the channel (desktop, tests) never hand anything.
class IncomingShares {
  IncomingShares({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_name);

  static const _name = 'tracker/incoming';

  final MethodChannel _channel;

  /// Every shared file or link, the one that opened the app first; null for
  /// one the system could not read. More are only taken once the listener is
  /// done with these: the platform side limits what waits there.
  Stream<Uint8List?> get files async* {
    final arrived = StreamController<void>()..add(null);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') arrived.add(null);
    });
    await for (final _ in arrived.stream) {
      for (final bytes in await _take()) {
        yield bytes;
      }
    }
  }

  Future<List<Uint8List?>> _take() async {
    try {
      return await _channel.invokeListMethod<Uint8List?>('take') ?? const [];
    } on MissingPluginException {
      // Not on this platform.
    } catch (error, stackTrace) {
      AppLog.error('incoming-share', error, stackTrace);
    }
    return const [];
  }
}
