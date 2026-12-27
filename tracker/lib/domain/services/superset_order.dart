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

/// How many warm-ups one exercise does by the end of [round], [warmups] saying
/// which of its sets are warm-ups.
int warmupsBy(int round, List<bool> warmups) =>
    supersetOrder([warmups])
        .where((set) => set.round <= round && warmups[set.row])
        .length;

/// Whether [round] of a superset is done, the warm-ups' round 0 included: no
/// one of its [exercises] still has a set of it to do. One whose working sets
/// are all logged has nothing left. Within a round there is no rest.
bool endsRound(
  int round, {
  required Iterable<({int logged, int planned, bool warmupsLeft})> exercises,
}) => exercises.every(
  (e) =>
      (e.planned > 0 && e.logged >= e.planned) ||
      (!e.warmupsLeft && (e.logged >= round || e.logged >= e.planned)),
);
