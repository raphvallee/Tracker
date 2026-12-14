/// What runs beside the next step once a set is logged.
enum RestClock {
  /// Counts up from the last logged set.
  stopwatch,

  /// Counts the exercise's rest down to 0:00, then counts up from the full
  /// rest.
  timer,
}
