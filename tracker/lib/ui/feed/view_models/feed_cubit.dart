import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_session.dart';

enum FeedStatus { loading, ready, error }

class FeedState {
  const FeedState({this.status = FeedStatus.loading, this.sessions = const []});

  final FeedStatus status;

  /// With [FeedStatus.error], the ones last read, if any.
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
  int _reads = 0;

  /// Done once the first read has worked or failed.
  Future<void> load({int limit = 3, DateTime? blockStart}) async {
    final repo = repository;
    if (repo == null) return;
    // Another block's workouts are not the ones asked for. A failed read
    // stays said while it is tried again.
    if (blockStart != _blockStart ||
        (state.sessions.isEmpty && state.status != FeedStatus.error)) {
      emit(const FeedState());
    }
    _limit = limit;
    _blockStart = blockStart;
    await _subscribe(repo, limit, blockStart);
  }

  Future<void> retry() => load(limit: _limit, blockStart: _blockStart);

  /// Re-subscribes scoped to a new training block start (null reads
  /// everything), unless it is the one already in view.
  void setBlockStart(DateTime? blockStart) {
    if (blockStart == _blockStart && _subscription != null) return;
    unawaited(load(limit: _limit, blockStart: blockStart));
  }

  Future<void> _subscribe(
    TrackerRepository repo,
    int limit,
    DateTime? blockStart,
  ) async {
    final read = ++_reads;
    await _subscription?.cancel();
    if (isClosed || read != _reads) return;
    _subscription = null;
    final first = Completer<void>();
    void answered() {
      if (!first.isCompleted) first.complete();
    }

    try {
      final sessionsRepo = blockStart == null
          ? repo.sessions
          : repo.sessions.since(blockStart);
      final stream = sessionsRepo.watchRecent(limit: limit);
      _subscription = stream.listen(
        (sessions) {
          emit(FeedState(status: FeedStatus.ready, sessions: sessions));
          answered();
        },
        onError: (Object error, StackTrace stackTrace) {
          AppLog.error('feed', error, stackTrace);
          emit(FeedState(status: FeedStatus.error, sessions: state.sessions));
          answered();
        },
      );
      await first.future;
    } catch (error, stackTrace) {
      AppLog.error('feed', error, stackTrace);
      emit(FeedState(status: FeedStatus.error, sessions: state.sessions));
    }
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
