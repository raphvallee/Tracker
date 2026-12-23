/// One set of a superset: the exercise it belongs to ([lane], its place in
/// the superset), its [row] among that exercise's sets, and its [round].
typedef SupersetSet = ({int lane, int row, int round});

/// The round of a set after [workingBefore] working sets of its exercise: a
/// superset goes through every exercise once per round. Warm-ups come before
/// the rounds, in round 0.
int supersetRound({required int workingBefore, required bool isWarmup}) =>
    isWarmup ? workingBefore : workingBefore + 1;

/// The sets of a superset in the order they are done: each exercise's
/// warm-ups, then round after round. [warmups] says, per exercise, which of
/// its rows are warm-ups.
List<SupersetSet> supersetOrder(List<List<bool>> warmups) {
  final sets = <SupersetSet>[];
  for (final (lane, rows) in warmups.indexed) {
    var working = 0;
    for (final (row, isWarmup) in rows.indexed) {
      sets.add((
        lane: lane,
        row: row,
        round: supersetRound(workingBefore: working, isWarmup: isWarmup),
      ));
      if (!isWarmup) working++;
    }
  }
  return sets..sort((a, b) {
    final round = a.round.compareTo(b.round);
    if (round != 0) return round;
    final lane = a.lane.compareTo(b.lane);
    return lane != 0 ? lane : a.row.compareTo(b.row);
  });
}

/// Whether the [round]th working set of one exercise ends that round of its
/// superset: no other exercise ([others], with their working sets) still has
/// its own to do. Within a round there is no rest.
bool endsRound(
  int round, {
  required Iterable<({int logged, int planned})> others,
}) => others.every(
  (other) => other.logged >= round || other.logged >= other.planned,
);
