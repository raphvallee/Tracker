import 'dart:io';

import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/services/app_log.dart';

/// Opens the saved state in [directory]. One that cannot be read, after a
/// power cut while it was written, is kept beside a new one: the workouts are
/// in the database, and nobody should be locked out of them.
Future<HydratedStorage> openSavedState(String directory) async {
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
