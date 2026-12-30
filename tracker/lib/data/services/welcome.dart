import 'dart:async';

import 'package:hydrated_bloc/hydrated_bloc.dart' show Storage;
import 'package:tracker/data/repositories/tracker_repository.dart';

const _welcomedKey = 'welcomed';

/// Whether the welcome guide still has to be shown: on the first open, and
/// again until it was finished or skipped. Its own record, not a setting: a
/// restored backup must not bring the guide back.
class Welcome {
  Welcome._(this._storage, {required this._due});

  /// Not over workouts or splits that are here already, as from a version of
  /// the app without the guide.
  static Future<Welcome> of(
    TrackerRepository repository,
    Storage storage,
  ) async => Welcome._(
    storage,
    due:
        storage.read(_welcomedKey) != true &&
        repository.sessions.getStartTimesSync().isEmpty &&
        (await repository.splits.getAll()).isEmpty,
  );

  final Storage _storage;

  bool get due => _due;
  bool _due;

  final Completer<void> _over = Completer();

  /// Completes once the guide is over, for what has to wait for it.
  Future<void> get over => _due ? _over.future : Future.value();

  Future<void> finish() async {
    if (!_due) return;
    _due = false;
    _over.complete();
    await _storage.write(_welcomedKey, true);
  }
}
