/// A row of a plan that can go straight into the next one, with no rest in
/// between: a superset is a run of such rows. The link lives on the rows, so
/// a superset is always rows next to each other, in the order they are done.
abstract interface class SupersetRow<T> {
  /// Goes straight into the row below it, in one superset.
  bool get supersetWithNext;

  T withSuperset(bool withNext);
}

/// Rows of a plan that stay together: a superset, or one exercise alone.
class RowRun {
  const RowRun(this.start, this.length);

  final int start;
  final int length;

  /// The first row after it.
  int get end => start + length;

  int get last => end - 1;

  bool get isSuperset => length > 1;

  bool contains(int index) => index >= start && index < end;

  @override
  bool operator ==(Object other) =>
      other is RowRun && start == other.start && length == other.length;

  @override
  int get hashCode => Object.hash(start, length);

  @override
  String toString() => 'RowRun($start, $length)';
}

/// The runs of rows whose [SupersetRow.supersetWithNext] are [links]. The
/// last row has no next one, whatever its link says.
List<RowRun> rowRuns(List<bool> links) {
  final runs = <RowRun>[];
  var start = 0;
  for (var i = 0; i < links.length; i++) {
    if (links[i] && i < links.length - 1) continue;
    runs.add(RowRun(start, i - start + 1));
    start = i + 1;
  }
  return runs;
}

/// Edits of a plan that keep its supersets whole.
extension SupersetRows<T extends SupersetRow<T>> on List<T> {
  List<RowRun> get runs =>
      rowRuns([for (final row in this) row.supersetWithNext]);

  /// The run the row at [index] is in.
  RowRun runOf(int index) => runs.firstWhere((run) => run.contains(index));

  /// Without the row at [index]; the ones left of its superset stay together.
  List<T> withoutRow(int index) {
    final rows = [...this];
    final gone = rows.removeAt(index);
    if (index > 0 && !gone.supersetWithNext) {
      rows[index - 1] = rows[index - 1].withSuperset(false);
    }
    return rows;
  }

  /// With the run at [from] moved to [to], its place among the other runs.
  List<T> withRunMoved(int from, int to) {
    final order = runs;
    final moved = order.removeAt(from);
    order.insert(to.clamp(0, order.length), moved);
    return [for (final run in order) ...sublist(run.start, run.end)];
  }

  /// With the row at [index], in no superset yet, done right after the run
  /// that [into] is in.
  List<T> withRowJoined(int index, int into) {
    final run = runOf(into);
    if (run.contains(index) || runOf(index).isSuperset) return this;
    final rows = [...this];
    rows[run.last] = rows[run.last].withSuperset(true);
    rows.insert(run.end, this[index].withSuperset(false));
    return rows..removeAt(index < run.start ? index : index + 1);
  }

  /// With the row at [index] out of its superset: above what is left of it
  /// when it came first, below it otherwise. Of two rows, both are alone.
  List<T> withRowTakenOut(int index) {
    final run = runOf(index);
    if (!run.isSuperset) return this;
    final rows = [...this];
    if (run.length == 2) {
      rows[run.start] = rows[run.start].withSuperset(false);
      return rows;
    }
    final row = rows.removeAt(index).withSuperset(false);
    if (index == run.start) return rows..insert(index, row);
    rows[run.last - 1] = rows[run.last - 1].withSuperset(false);
    return rows..insert(run.last, row);
  }

  /// With every row of the run that [index] is in on its own.
  List<T> withRunApart(int index) {
    final run = runOf(index);
    return [
      for (final (i, row) in indexed)
        run.contains(i) ? row.withSuperset(false) : row,
    ];
  }
}
