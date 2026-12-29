import 'dart:io';
import 'dart:typed_data';

/// The app needs about 2 MB to open its files, and the database grows by 1 MB
/// at a time.
const _roomMiB = 8;

/// What the system answers when there is no room: ENOSPC on iOS, Android,
/// macOS and Linux, then the two codes of Windows.
const _noRoom = {28, 112, 39};

/// Whether the device has next to no room left for what the app saves in
/// [directory].
///
/// Writes a file and removes it: Dart cannot ask how much is free, and Apple
/// wants a declared reason from an app that does. For a moment it takes the
/// room that is left, so never call this while something is being saved.
Future<bool> isDeviceFull(String directory) async {
  final file = File('$directory/room.tmp');
  RandomAccessFile? open;
  try {
    open = await file.open(mode: FileMode.write);
    // In pieces: each one is copied on the UI thread.
    final piece = Uint8List(1024 * 1024);
    for (var i = 0; i < _roomMiB; i++) {
      await open.writeFrom(piece);
    }
    return false;
  } on FileSystemException catch (error) {
    return _noRoom.contains(error.osError?.errorCode);
  } finally {
    try {
      await open?.close();
      await file.delete();
    } on FileSystemException {
      // It was never made.
    }
  }
}
