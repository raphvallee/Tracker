/// A timed set being held (a plank) in the running workout, or one just
/// stopped and not logged yet. It is part of the saved workout state, so
/// leaving the exercise or restarting the app never stops the clock.
class ActiveHold {
  const ActiveHold({
    required this.exerciseId,
    required this.start,
    this.target,
    this.weight = 0,
    this.held,
  });

  final int exerciseId;

  /// When the clock reads 0:00. It lies [leadIn] after the tap that started
  /// it; until then it counts down.
  final DateTime start;

  /// The planned time in seconds; null without one.
  final int? target;

  /// The weight added, in kilograms; 0 without one.
  final double weight;

  /// The seconds held, once stopped; null while it runs.
  final int? held;

  /// The time to get in position.
  static const Duration leadIn = Duration(seconds: 3);

  bool get isRunning => held == null;

  /// When the target is reached; null without one.
  DateTime? get due => switch (target) {
    final target? => start.add(Duration(seconds: target)),
    null => null,
  };

  HoldReading readAt(DateTime now) {
    final held = this.held;
    final ms = held != null
        ? held * 1000
        : now.difference(start).inMilliseconds;
    return ms < 0
        ? HoldReading._(countdown: (-ms / 1000).ceil(), target: target)
        : HoldReading._(seconds: ms ~/ 1000, target: target);
  }

  ActiveHold stoppedAt(int seconds) => ActiveHold(
    exerciseId: exerciseId,
    start: start,
    target: target,
    weight: weight,
    held: seconds,
  );

  /// Null for anything that is not a hold.
  static ActiveHold? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final (id, start, target, weight, held) = (
      json['exerciseId'],
      json['start'],
      json['target'],
      json['weight'],
      json['held'],
    );
    final startsAt = start is String
        ? DateTime.tryParse(start)?.toLocal()
        : null;
    if (id is! int || startsAt == null) return null;
    return ActiveHold(
      exerciseId: id,
      start: startsAt,
      target: target is int ? target : null,
      weight: weight is num ? weight.toDouble() : 0,
      held: held is int ? held : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId,
    'start': start.toUtc().toIso8601String(),
    'target': target,
    'weight': weight,
    'held': held,
  };

  @override
  bool operator ==(Object other) =>
      other is ActiveHold &&
      exerciseId == other.exerciseId &&
      start == other.start &&
      target == other.target &&
      weight == other.weight &&
      held == other.held;

  @override
  int get hashCode => Object.hash(exerciseId, start, target, weight, held);
}

/// What a hold's clock shows at one moment.
class HoldReading {
  const HoldReading._({this.countdown = 0, this.seconds = 0, this.target});

  /// Seconds left to get in position: 3, 2, 1, then 0 while holding.
  final int countdown;

  /// Seconds held.
  final int seconds;

  final int? target;

  bool get isCountingDown => countdown > 0;

  /// How much of the target is held, 0 to 1; null without a target.
  double? get progress => switch (target) {
    final target? when target > 0 => (seconds / target).clamp(0.0, 1.0),
    _ => null,
  };
}
