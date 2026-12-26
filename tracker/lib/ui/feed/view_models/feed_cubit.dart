import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_session.dart';

enum FeedStatus { loading, ready, error }

class FeedState {
  const FeedState({this.status = FeedStatus.loading, this.sessions = const []});

  final FeedStatus status;
  final List<WorkoutSession> sessions;
}

class FeedCubit extends Cubit<FeedState> {
  FeedCubit({this.repository}) : super(const FeedState());

  final TrackerRepository? repository;

  StreamSubscription<List<WorkoutSession>>? _subscription;

  /// The training block the current subscription reads from, and its limit,
  /// so [retry] and a block change re-subscribe the same way.
  DateTime? _blockStart;
  int _limit = 3;

  /// Numbers the subscriptions: a load overtaken while the last one was being
  /// cancelled must not listen, or nothing would ever cancel its listener.
  int _loads = 0;

  void load({int limit = 3, DateTime? blockStart}) {
    final repo = repository;
    if (repo == null) return;
    _limit = limit;
    _blockStart = blockStart;
    unawaited(_subscribe(repo, limit, blockStart));
  }

  void retry() => load(limit: _limit, blockStart: _blockStart);

  /// Re-subscribes scoped to a new training block start (null reads
  /// everything), unless it is the one already in view.
  void setBlockStart(DateTime? blockStart) {
    if (blockStart == _blockStart && _subscription != null) return;
    load(limit: _limit, blockStart: blockStart);
  }

  Future<void> _subscribe(
    TrackerRepository repo,
    int limit,
    DateTime? blockStart,
  ) async {
    final load = ++_loads;
    final old = _subscription;
    _subscription = null;
    await old?.cancel();
    if (load != _loads || isClosed) return;
    emit(const FeedState());
    try {
      final sessionsRepo = blockStart == null
          ? repo.sessions
          : repo.sessions.since(blockStart);
      final stream = sessionsRepo.watchRecent(limit: limit);
      _subscription = stream.listen(
        (sessions) =>
            emit(FeedState(status: FeedStatus.ready, sessions: sessions)),
        onError: (Object error, StackTrace stackTrace) {
          AppLog.error('feed', error, stackTrace);
          emit(const FeedState(status: FeedStatus.error));
        },
      );
    } catch (error, stackTrace) {
      AppLog.error('feed', error, stackTrace);
      emit(const FeedState(status: FeedStatus.error));
    }
  }

  @override
  Future<void> close() async {
    _loads++;
    await _subscription?.cancel();
    return super.close();
  }
}
