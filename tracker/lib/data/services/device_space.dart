import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tracker/data/services/app_log.dart';

/// The app needs about 2 MB to open its files, and the database grows by 1 MB
/// at a time.
const _roomMiB = 8;

/// What the system answers when there is no room: ENOSPC on iOS, Android,
/// macOS and Linux, then the two codes of Windows.
const _noRoom = {28, 112, 39};

/// Whether the device has next to no room left for what the app saves in
/// [_directory]: a workout logged then may be gone with the app.
class DeviceSpace extends ChangeNotifier {
  DeviceSpace(this._directory);

  final String _directory;

  /// As of the last [check].
  bool get full => _full;
  bool _full = false;

  /// The person was told and uses the app anyway. Until there is room again.
  bool get openedAnyway => _openedAnyway;
  bool _openedAnyway = false;

  Future<bool>? _checking;

  void openAnyway() {
    _openedAnyway = true;
    notifyListeners();
  }

  /// Looks again, and returns [full].
  ///
  /// Writes a file and removes it: Dart cannot ask how much is free, and Apple
  /// wants a declared reason from an app that does. For a moment it takes the
  /// room that is left, so never call this while something is being saved.
  Future<bool> check() =>
      _checking ??= _look().whenComplete(() => _checking = null);

  Future<bool> _look() async {
    _full = await _isFull();
    if (!_full) _openedAnyway = false;
    notifyListeners();
    return _full;
  }

  Future<bool> _isFull() async {
    final file = File('$_directory/room.tmp');
    RandomAccessFile? open;
    try {
      open = await file.open(mode: FileMode.write);
      // In pieces: each one is copied on the UI thread.
      final piece = Uint8List(1024 * 1024);
      for (var i = 0; i < _roomMiB; i++) {
        await open.writeFrom(piece);
      }
      return false;
    } on FileSystemException catch (error, stackTrace) {
      if (_noRoom.contains(error.osError?.errorCode)) return true;
      AppLog.error('device-space', error, stackTrace);
      return false;
    } finally {
      try {
        await open?.close();
        await file.delete();
      } on FileSystemException {
        // It was never made.
      }
    }
  }
}
