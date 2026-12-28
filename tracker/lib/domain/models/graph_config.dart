/// What a graph shows for its exercise. Saved by name: new values go last.
enum GraphMetric {
  /// Each session's best set, worked out to one rep.
  best1rm,

  /// The most weight on the bar each session, any reps.
  peakWeight,

  /// Weight × reps of every working set, per week or month.
  volume,

  /// The best estimated 1RM ever lifted: it only climbs on a new record.
  record1rm,

  /// A timed exercise's longest hold each session, in seconds. The only
  /// measure a timed exercise has, and one only it has.
  longestHold;

  /// Whether an exercise held for a time ([timed]) or done for reps can
  /// show it. One only ever done with help ([assisted]) has no volume.
  bool fits({required bool timed, bool assisted = false}) =>
      timed == (this == longestHold) && !(assisted && this == volume);
}

/// How far back the graphs look. One range is shared by every graph.
enum GraphTimeframe { all, lastMonth, last3Months, lastYear }

/// Which workouts the graphs lead with while a training block runs. Saved by
/// name.
enum GraphScope {
  /// The current training block, next to the best ever.
  block,

  /// Every workout, next to the current block.
  overall,
}

/// A graph of one exercise. It names itself after the exercise and what it
/// shows, so there is nothing to type.
class GraphConfig {
  const GraphConfig({
    required this.exerciseId,
    this.metric = GraphMetric.best1rm,
    this.variantId,
  });

  final int exerciseId;
  final GraphMetric metric;

  /// The variant of the exercise it is about; null for the one done most.
  final int? variantId;

  /// This graph, on the measure an exercise that is [timed], [assisted] or
  /// neither starts on when it cannot show the saved one (its kind changed
  /// since).
  GraphConfig fitting({required bool timed, bool assisted = false}) =>
      metric.fits(timed: timed, assisted: assisted)
      ? this
      : copyWith(metric: timed ? GraphMetric.longestHold : GraphMetric.best1rm);

  GraphConfig copyWith({GraphMetric? metric}) => GraphConfig(
    exerciseId: exerciseId,
    metric: metric ?? this.metric,
    variantId: variantId,
  );

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId,
    'metric': metric.name,
    'variantId': ?variantId,
  };

  @override
  bool operator ==(Object other) =>
      other is GraphConfig &&
      exerciseId == other.exerciseId &&
      metric == other.metric &&
      variantId == other.variantId;

  @override
  int get hashCode => Object.hash(exerciseId, metric, variantId);

  // ignore: sort_constructors_first
  factory GraphConfig.fromJson(Map<String, dynamic> json) {
    // Graphs saved before every graph had its own exercise ("All
    // exercises") carry no id and are dropped by the caller.
    final exerciseId = json['exerciseId'];
    if (exerciseId is! int || exerciseId <= 0) {
      throw const FormatException('Graph exercise is required');
    }
    return GraphConfig(
      exerciseId: exerciseId,
      metric:
          GraphMetric.values.asNameMap()[json['metric']] ?? GraphMetric.best1rm,
      variantId: switch (json['variantId']) {
        final int id => id,
        _ => null,
      },
    );
  }
}
