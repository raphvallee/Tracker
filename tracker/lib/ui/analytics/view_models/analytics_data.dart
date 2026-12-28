import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';

/// What the graphs are drawn from: every session, exercise and gym, read
/// once. Each graph's series is worked out once per range and day.
///
/// When [blockStart] is given, the sessions are those of the current
/// training block only (filtered in Isar by [load], and by [blockStart]
/// again in each series, so a directly built [AnalyticsData] carrying
/// older sessions still restarts its records at the block).
class AnalyticsData {
  AnalyticsData({
    this.sessions = const [],
    this.exercises = const [],
    this.gyms = const [],
    this.blockStart,
  });

  static Future<AnalyticsData> load(
    TrackerRepository repo, {
    DateTime? blockStart,
  }) async {
    final sessionsRepo = blockStart == null
        ? repo.sessions
        : repo.sessions.since(blockStart);
    final (sessions, exercises, gyms) = await (
      sessionsRepo.getAll(),
      repo.exercises.getAll(),
      repo.gyms.getAll(),
    ).wait;
    return AnalyticsData(
      sessions: sessions,
      exercises: exercises,
      gyms: gyms,
      blockStart: blockStart,
    );
  }

  final List<WorkoutSession> sessions;
  final List<Exercise> exercises;
  final List<Gym> gyms;

  /// When the training block these sessions belong to started; null when
  /// there is none (everything counts).
  final DateTime? blockStart;

  late final HomeWeights weights = HomeWeights(gyms, exercises);

  late final Map<int, String> gymNames = {
    for (final gym in gyms) gym.id: gym.name,
  };

  late final Map<int, Exercise> _exercises = {
    for (final exercise in exercises) exercise.id: exercise,
  };

  String exerciseName(int id) => _exercises[id]?.title ?? unknownExerciseName;

  /// The name of the variant [config] shows, when its exercise has several.
  String? variantName(GraphConfig config) =>
      (_exercises[config.exerciseId]?.variants.length ?? 0) < 2
      ? null
      : _variantOf(config)?.name;

  /// What [config] is of: its exercise, and which variant of several.
  String nameOf(GraphConfig config) =>
      [exerciseName(config.exerciseId), ?variantName(config)].join(', ');

  /// The variant [config] shows: its own, else the one done most, as weights
  /// of two never share a line. Null for an exercise without any.
  ExerciseVariant? _variantOf(GraphConfig config) {
    final exercise = _exercises[config.exerciseId];
    if (exercise == null || !convertsAcrossGyms(exercise)) return null;
    return variantById(exercise, config.variantId) ??
        variantById(
          exercise,
          _mainVariants[exercise.id] ??= mainVariantOf(exercise, sessions),
        );
  }

  final Map<int, int?> _mainVariants = {};

  final Map<(int, int), List<WorkoutSession>> _variantSessions = {};

  /// The sessions a graph of [exerciseId]'s [variantId] is drawn from.
  List<WorkoutSession> _sessionsOf(int? exerciseId, int? variantId) {
    final exercise = _exercises[exerciseId];
    return exercise == null || variantId == null
        ? sessions
        : _variantSessions[(exercise.id, variantId)] ??= sessionsOfVariant(
            sessions,
            exercise,
            variantId,
          );
  }

  late final Set<int> _timed = {
    for (final exercise in exercises)
      if (exercise.timed) exercise.id,
  };

  final Map<(int, int)?, Set<int>> _assisted = {};

  /// Whether [exerciseId] was only ever done with help, on [variantId] of one
  /// that comes in some: a variant can be assisted where another is loaded.
  bool isAssisted(int? exerciseId, int? variantId) =>
      (_assisted[exerciseId == null || variantId == null
              ? null
              : (exerciseId, variantId)] ??= assistedExercisesIn(
            _sessionsOf(exerciseId, variantId),
          ))
          .contains(exerciseId);

  bool hasExercise(int id) => _exercises.containsKey(id);

  /// [config] with a measure its exercise can show, on the variant it does.
  GraphConfig fitting(GraphConfig config) {
    if (!hasExercise(config.exerciseId)) return config;
    final variantId = _variantOf(config)?.id;
    return GraphConfig(
      exerciseId: config.exerciseId,
      metric: config
          .fitting(
            timed: _timed.contains(config.exerciseId),
            assisted: isAssisted(config.exerciseId, variantId),
          )
          .metric,
      variantId: variantId,
    );
  }

  WorkoutSession? session(int id) {
    for (final session in sessions) {
      if (session.id == id) return session;
    }
    return null;
  }

  final Map<
    (int?, int?, GraphMetric, GraphTimeframe, DateTime, DateTime?),
    GraphSeries
  >
  _series = {};

  /// [metric] of [exerciseId] (every exercise when null), or of its
  /// [variantId], over [range] up to [now], worked out once per day.
  /// [notBefore] overrides the block start this data was loaded with, for a
  /// page opened since the block moved.
  GraphSeries series({
    required int? exerciseId,
    required GraphMetric metric,
    required GraphTimeframe range,
    int? variantId,
    DateTime? now,
    DateTime? notBefore,
  }) {
    final at = now ?? DateTime.now();
    final from = notBefore ?? blockStart;
    return _series[(
      exerciseId,
      variantId,
      metric,
      range,
      DateTime(at.year, at.month, at.day),
      from,
    )] ??= graphSeries(
      sessions: _sessionsOf(exerciseId, variantId),
      exerciseId: exerciseId,
      metric: metric,
      range: range,
      now: at,
      notBefore: from,
      weights: weights,
      assisted: isAssisted(exerciseId, variantId),
    );
  }

  final Map<
    (int, int?, GraphMetric, GraphTimeframe, DateTime, DateTime, GraphScope),
    GraphSeries
  >
  _compared = {};

  /// The saved graph [config] over [range]. With a training block running
  /// since [blockStart] it leads with [scope] and carries the other reading
  /// as its comparison, so this data has to hold every session ([load]ed
  /// without a block).
  GraphSeries graph(
    GraphConfig config,
    GraphTimeframe range, {
    DateTime? blockStart,
    GraphScope scope = GraphScope.block,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final GraphConfig(:metric, :variantId) = fitting(config);
    GraphSeries read(GraphTimeframe range, {DateTime? notBefore}) => series(
      exerciseId: config.exerciseId,
      variantId: variantId,
      metric: metric,
      range: range,
      now: at,
      notBefore: notBefore,
    );
    if (blockStart == null) return read(range);
    return _compared[(
      config.exerciseId,
      variantId,
      metric,
      range,
      DateTime(at.year, at.month, at.day),
      blockStart,
      scope,
    )] ??= read(range, notBefore: scope == GraphScope.block ? blockStart : null)
        .compared(
          GraphComparison(
            scope: scope,
            blockStart: blockStart,
            overall: graphOverall(
              sessions: _sessionsOf(config.exerciseId, variantId),
              exerciseId: config.exerciseId,
              metric: metric,
              period: graphPeriodOf(range),
              now: at,
              weights: weights,
            ),
            // The newest value in the block, however short the range is; volume
            // reads the same weeks or months as the graph.
            block: read(
              metric == GraphMetric.volume ? range : GraphTimeframe.all,
              notBefore: blockStart,
            ).latest,
          ),
        );
  }

  /// When the oldest workout started; null without any.
  late final DateTime? firstWorkout = sessions.isEmpty
      ? null
      : sessions
            .map((session) => session.startTime)
            .reduce((a, b) => b.isBefore(a) ? b : a);
}
