import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';

/// For a page that reads saved data once and keeps it: [refreshData] runs
/// again when that data changes, whichever tab or page changed it. While the
/// page's tab is hidden it waits, and catches up once the tab is shown.
///
/// The first read stays the page's own.
mixin DataRefresh<T extends StatefulWidget> on State<T> {
  final List<StreamSubscription<void>> _changes = [];
  bool _listening = false;
  ValueListenable<bool>? _tab;
  bool _stale = false;
  bool _refreshing = false;

  /// The changes that make what the page read out of date.
  List<Stream<void>> dataChanges(TrackerRepository repo);

  /// Reads again. Never runs twice at once: changes made meanwhile are
  /// caught up with by one more read.
  FutureOr<void> refreshData();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tab ??= TabVisibilityScope.shownOf(context)?..addListener(_onTab);
    final repo = RepositoryScope.maybeOf(context);
    if (!_listening && repo != null) {
      _listening = true;
      for (final changes in dataChanges(repo)) {
        _changes.add(changes.listen((_) => _onChange(), onError: _onError));
      }
    }
  }

  bool get _shown => _tab?.value ?? true;

  void _onTab() {
    if (_stale && _shown) unawaited(_catchUp());
  }

  @override
  void dispose() {
    _tab?.removeListener(_onTab);
    for (final subscription in _changes) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _onChange() => markStale();

  /// What was read is out of date for a reason of the page's own.
  @protected
  void markStale() {
    _stale = true;
    unawaited(_catchUp());
  }

  Future<void> _catchUp() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      while (_stale && _shown && mounted) {
        _stale = false;
        await refreshData();
      }
    } catch (error, stackTrace) {
      _onError(error, stackTrace);
    } finally {
      _refreshing = false;
    }
  }

  void _onError(Object error, StackTrace stackTrace) =>
      AppLog.error('data-refresh', error, stackTrace);
}
