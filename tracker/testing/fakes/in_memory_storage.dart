import 'dart:convert';
import 'dart:io';

import 'package:tracker/data/services/test_mode.dart';

/// Saved state backed by an in-memory map, for widget/pages tests.
///
/// HydratedStorage (Hive/file) performs real I/O behind a static lock that
/// cannot complete or be rebuilt across the widget-test fake-async zone once a
/// HydratedCubit has been pumped - so repeated pumps in one file hang. An
/// in-memory implementation avoids that entirely and is functionally equivalent
/// for pages that don't need real persistence.
typedef InMemoryStorage = MemoryStorage;

/// Refuses to write while it is [full], as a device without room does.
class FullStorage extends InMemoryStorage {
  bool full = false;

  @override
  Future<void> write(String key, dynamic value) async {
    if (full) throw const FileSystemException('No space left on device');
    // As it would be read back after a restart.
    await super.write(key, jsonDecode(jsonEncode(value)));
  }
}
