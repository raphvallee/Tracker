import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/services/app_log.dart';

/// Opens the saved state in [directory]. Damage to it, after a power cut while
/// it was written, costs only the records it hit: Hive on its own drops every
/// record after the first bad one, the running workout too, and says nothing.
/// The file as it was stays beside it, as `hydrated_box.broken`.
Future<HydratedStorage> openSavedState(String directory) async {
  final box = File('$directory/hydrated_box.hive');
  final bytes = box.existsSync() ? await box.readAsBytes() : Uint8List(0);
  final intact = _intactRecords(bytes);
  if (intact.length == bytes.length) return _openOrSetAside(directory);

  AppLog.error(
    'saved-state',
    'Damaged: ${intact.length} of ${bytes.length} bytes can be read',
  );
  // Before Hive cuts the file: without room for the copy nothing is touched.
  await File('$directory/hydrated_box.broken').writeAsBytes(bytes, flush: true);
  // Opened first, so that only the copy of the app that has it repairs it.
  await (await _openOrSetAside(directory)).close();
  await box.writeAsBytes(intact, flush: true);
  return _openOrSetAside(directory);
}

/// Opens the saved state, or a new one when Hive cannot read it at all: the
/// workouts are in the database, and nobody should be locked out of them.
Future<HydratedStorage> _openOrSetAside(String directory) async {
  Future<HydratedStorage> open() => HydratedStorage.build(
    storageDirectory: HydratedStorageDirectory(directory),
  );
  try {
    return await open();
  } on IOException {
    // Not damaged: a second copy of the app has it, or the disk fails.
    rethrow;
  } catch (error, stackTrace) {
    AppLog.error('saved-state', error, stackTrace);
    await File('$directory/hydrated_box.hive')
        .rename('$directory/hydrated_box.broken');
    return open();
  }
}

/// The records of a Hive box that are whole, one after the other: each is its
/// length, its content and a checksum. After damage the next one is searched
/// for. A later record of a key replaces an earlier one, so what is left is
/// the newest state that can be read.
Uint8List _intactRecords(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int? endOf(int start) {
    if (bytes.length - start < _shortestRecord) return null;
    final length = data.getUint32(start, Endian.little);
    final end = start + length;
    if (length < _shortestRecord || end > bytes.length) return null;
    final checksum = data.getUint32(end - 4, Endian.little);
    return getCrc32(Uint8List.sublistView(bytes, start, end - 4)) == checksum
        ? end
        : null;
  }

  final intact = BytesBuilder(copy: false);
  var at = 0;
  while (at < bytes.length) {
    final end = endOf(at);
    if (end != null) {
      intact.add(Uint8List.sublistView(bytes, at, end));
    }
    at = end ?? at + 1;
  }
  return intact.takeBytes();
}

/// The length and the checksum alone, four bytes each.
const _shortestRecord = 8;
