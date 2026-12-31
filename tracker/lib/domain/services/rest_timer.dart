/// Rests are set 15 seconds at a time.
const restStepSeconds = 15;

/// The shortest rest that can be set.
const minRestSeconds = 15;

/// The longest rest that can be set: ten minutes.
const maxRestSeconds = 600;

/// The default rest until one is picked in Settings.
const initialDefaultRestSeconds = 120;

/// The usual rests, offered in one tap.
const restPresets = <int>[60, 90, 120, 180, 300];

/// A planned rest of an exercise: its own when positive, null when it
/// follows the default (old splits may hold 0).
int? ownRest(int? seconds) => seconds != null && seconds > 0 ? seconds : null;

/// [seconds] within [minRestSeconds] to [maxRestSeconds], on a 15 second
/// step.
int clampRest(int seconds) {
  final stepped = (seconds / restStepSeconds).round() * restStepSeconds;
  return stepped.clamp(minRestSeconds, maxRestSeconds);
}

/// When a rest of [rest] after the last set ([lastSetAt]) is over, to say so;
/// null when there is nothing to say. That is without a workout, a set or a
/// timer ([rest] is null for a stopwatch), and while a set is held: a buzz then
/// would read as its target.
DateTime? restOverAt({
  required bool inProgress,
  required DateTime? lastSetAt,
  required Duration? rest,
  required bool holding,
}) => !inProgress || holding || lastSetAt == null || rest == null
    ? null
    : lastSetAt.add(rest);

/// "2:00", "0:45", "10:00"; "1:02:13" past an hour.
String restLabel(int seconds) {
  final total = seconds < 0 ? 0 : seconds;
  final hours = total ~/ 3600;
  final minutes = (total ~/ 60) % 60;
  final rest = (total % 60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$rest'
      : '$minutes:$rest';
}

/// What a rest timer shows at one moment of a rest.
class RestReading {
  const RestReading({
    required this.seconds,
    required this.done,
    required this.left,
  });

  /// The time on the clock: what is left of the rest, then once it is done,
  /// the whole rest so far.
  final int seconds;

  /// The rest has run out.
  final bool done;

  /// How much of the rest is left, from 1 at the set to 0 at the end.
  final double left;
}

/// What a timer for a rest of [restSeconds] shows [elapsed] after the set:
/// the rest counted down to 0:00, then the time since the set, so a 2:00
/// rest reads 2:00, 1:59 ... 0:01, 0:00, then 2:01, 2:02.
RestReading readRest(Duration elapsed, int restSeconds) {
  final rest = restSeconds < 1 ? 1 : restSeconds;
  final ms = elapsed.isNegative ? 0 : elapsed.inMilliseconds;
  final whole = ms ~/ 1000;
  if (ms < rest * 1000) {
    return RestReading(
      seconds: rest - whole,
      done: false,
      left: 1 - ms / (rest * 1000),
    );
  }
  return RestReading(seconds: whole <= rest ? 0 : whole, done: true, left: 0);
}
