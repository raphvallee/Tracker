import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/split_share.dart';

/// A place where two plans differ, named by what stays when the split here is
/// edited or an exercise gets another id: the place in the other plan, or,
/// for what only this one has, the day's id and the row's exercise.
typedef PlanLineId = ({
  int? theirDay,
  int? theirRow,
  int? myDay,
  Object? myRow,
});

/// One difference between two plans of a split, worded for people.
class PlanLine {
  const PlanLine({
    required this.id,
    required this.label,
    required this.mine,
    required this.theirs,
    required this.hasMine,
    required this.hasTheirs,
    required this.takesTheirs,
  });

  final PlanLineId id;

  /// "Push, Bench Press".
  final String label;

  /// What each side plans; null when it is not in that one.
  final String? mine;
  final String? theirs;

  /// Whether that side plans anything here.
  final bool hasMine;
  final bool hasTheirs;

  /// Which side the merged split takes.
  final bool takesTheirs;
}

/// A split as it comes out, with the other plan's day ids -> its own.
typedef SplitVersion = ({WorkoutSplit split, Map<int, int> dayIds});

/// Two plans of a split side by side, and what can come of them.
class SplitComparison {
  const SplitComparison({
    required this.lines,
    required this.same,
    required this.reordered,
    required this.mine,
    required this.merged,
    required this.replaced,
  });

  final List<PlanLine> lines;

  /// How many rows are the same in both.
  final int same;

  /// Whether days, rows or supersets come in another order. That is no line
  /// of its own: a merged split keeps the order it has here.
  final bool reordered;

  /// The split here as it is.
  final SplitVersion mine;

  /// The split here with every line as chosen.
  final SplitVersion merged;

  /// The split here with the other plan as a whole.
  final SplitVersion replaced;

  bool get isSame => lines.isEmpty && !reordered;

  /// Whether the other plan has nothing that is not here, as after a merge.
  bool get bringsNothing => lines.every((line) => !line.hasTheirs);
}

/// What a row's exercise is called and whether its targets are seconds.
typedef PlannedExercise = ({String name, bool timed});

/// Compares the split [mine] with [other], another version of it whose rows
/// name exercises by the ids they have here. Days are the same by name, rows
/// by exercise or movement.
///
/// Each line is taken from the side [sides] says. By default the merged split
/// keeps what is here and gains what only the other has. A variant [other]
/// does not name is no difference.
SplitComparison compareSplits(
  WorkoutSplit mine,
  WorkoutSplit other, {
  Map<Object, bool> sides = const {},
  required PlannedExercise Function(int exerciseId) exerciseOf,
  required String? Function(int exerciseId, int variantId) variantOf,
}) => _Comparing(sides, exerciseOf, variantOf).compare(mine, other);

class _Comparing {
  _Comparing(this.sides, this.exerciseOf, this.variantOf);

  final Map<Object, bool> sides;
  final PlannedExercise Function(int exerciseId) exerciseOf;
  final String? Function(int exerciseId, int variantId) variantOf;

  int _same = 0;
  bool _reordered = false;

  SplitComparison compare(WorkoutSplit mine, WorkoutSplit other) {
    final myDays = _byOrder(mine.splitDays, (day) => day.order);
    final theirDays = _byOrder(other.splitDays, (day) => day.order);
    final pairs = _pairs(myDays, theirDays, (day) => normalizedName(day.title));
    final note = _noteLine(
      (theirDay: null, theirRow: null, myDay: null, myRow: null),
      'Description',
      mine.description,
      other.description,
    );
    final days = _Woven<WorkoutSplitDay>(maxPlanDays);
    for (final (i, day) in myDays.indexed) {
      final match = pairs[i];
      if (match != null) {
        final (:merged, :lines) = _mergeDay(day, theirDays[match], match);
        days.addOwn(merged, match: match, lines: lines);
        continue;
      }
      final line = _line(
        (theirDay: null, theirRow: null, myDay: day.id, myRow: null),
        day.title,
        _dayText(day),
        null,
      );
      days.addOwn(_copy(day), keep: !line.takesTheirs, lines: [line]);
    }
    days.weave(theirDays, (j, day, fits) {
      final line = _line(
        (theirDay: j, theirRow: null, myDay: null, myRow: null),
        day.title,
        null,
        _dayText(day),
        fits: fits,
      );
      return (item: _copy(day, id: 0), keep: line.takesTheirs, line: line);
    });

    final same = {
      for (final MapEntry(key: i, value: j) in pairs.entries)
        theirDays[j].id: myDays[i].id,
    };
    final merged = _version(
      mine,
      days.kept,
      title: mine.title,
      description: note != null && note.takesTheirs
          ? other.description
          : mine.description,
    );
    final replacement = [
      for (final day in theirDays) _copy(day, id: same[day.id] ?? 0),
    ];
    final replaced = _version(
      mine,
      replacement,
      title: other.title,
      description: other.description,
    );
    return SplitComparison(
      lines: [?note, ...days.lines],
      same: _same,
      reordered: _reordered,
      mine: (split: mine, dayIds: same),
      merged: (
        split: merged,
        dayIds: {
          ...same,
          for (final MapEntry(key: j, value: day) in days.woven.entries)
            theirDays[j].id: day.id,
        },
      ),
      replaced: (
        split: replaced,
        dayIds: {
          for (final (j, day) in replacement.indexed) theirDays[j].id: day.id,
        },
      ),
    );
  }

  ({WorkoutSplitDay merged, List<PlanLine> lines}) _mergeDay(
    WorkoutSplitDay day,
    WorkoutSplitDay other,
    int j,
  ) {
    final myRows = _byOrder(day.exercises, (row) => row.order);
    final theirRows = _byOrder(other.exercises, (row) => row.order);
    Object keyOf(ExerciseItem row) => row.exerciseId ?? row.pattern ?? 0;
    final pairs = _pairs(myRows, theirRows, keyOf);
    String label(ExerciseItem row) => '${day.title}, ${_exercise(row).name}';
    final note = _noteLine(
      (theirDay: j, theirRow: null, myDay: day.id, myRow: null),
      '${day.title}, description',
      day.description,
      other.description,
    );
    final rows = _Woven<ExerciseItem>(maxDayRows);
    for (final (k, row) in myRows.indexed) {
      final match = pairs[k];
      if (match == null) {
        final key = keyOf(row);
        final before = myRows.take(k).where((other) => keyOf(other) == key);
        final line = _line(
          (
            theirDay: null,
            theirRow: null,
            myDay: day.id,
            myRow: (key, before.length),
          ),
          label(row),
          _rowText(row, null),
          null,
        );
        rows.addOwn(row, keep: !line.takesTheirs, lines: [line]);
        continue;
      }
      final theirs = theirRows[match];
      if (row.supersetWithNext != theirs.supersetWithNext) _reordered = true;
      if (_sameRow(row, theirs)) {
        _same++;
        rows.addOwn(row, match: match);
        continue;
      }
      final line = _line(
        (theirDay: j, theirRow: match, myDay: null, myRow: null),
        label(row),
        _rowText(row, theirs),
        _rowText(theirs, row),
      );
      rows.addOwn(
        line.takesTheirs
            ? _row(
                theirs,
                variantId: theirs.variantId ?? row.variantId,
                supersetWithNext: row.supersetWithNext,
              )
            : row,
        match: match,
        lines: [line],
      );
    }
    final matched = pairs.values.toSet();
    PlanLineId idOf(int k) =>
        (theirDay: j, theirRow: k, myDay: null, myRow: null);
    rows.weave(
      theirRows,
      (k, row, fits) {
        final line = _line(
          idOf(k),
          label(row),
          null,
          _rowText(row, null),
          fits: fits,
        );
        // Still a superset when the rest of it comes along.
        final linked =
            row.supersetWithNext &&
            k + 1 < theirRows.length &&
            !matched.contains(k + 1);
        return (
          item: _row(row, supersetWithNext: linked),
          keep: line.takesTheirs,
          line: line,
        );
      },
      // Never in the middle of a superset.
      staysWithNext: (row) => row.supersetWithNext,
    );
    final dropped = Set.identity()..addAll(rows.dropped);
    return (
      merged: WorkoutSplitDay(
        id: day.id,
        title: day.title,
        description: note != null && note.takesTheirs
            ? other.description
            : day.description,
        exercises: keptExerciseRows(
          rows.all,
          keeps: (row) => !dropped.contains(row),
        ),
      ),
      lines: [?note, ...rows.lines],
    );
  }

  PlanLine _line(
    PlanLineId id,
    String label,
    String? mine,
    String? theirs, {
    bool fits = true,
  }) => PlanLine(
    id: id,
    label: label,
    mine: mine,
    theirs: theirs,
    hasMine: mine != null,
    hasTheirs: theirs != null,
    takesTheirs: fits && (sides[id] ?? mine == null),
  );

  PlanLine? _noteLine(PlanLineId id, String label, String mine, String theirs) {
    final (own, other) = (mine.trim(), theirs.trim());
    if (own == other) return null;
    return PlanLine(
      id: id,
      label: label,
      mine: own.isEmpty ? 'None' : _short(own),
      theirs: other.isEmpty ? 'None' : _short(other),
      hasMine: own.isNotEmpty,
      hasTheirs: other.isNotEmpty,
      takesTheirs: sides[id] ?? own.isEmpty,
    );
  }

  PlannedExercise _exercise(ExerciseItem row) => switch (row) {
    ExerciseItem(:final pattern?) => (name: pattern.label, timed: false),
    ExerciseItem(:final exerciseId?) => exerciseOf(exerciseId),
    _ => (name: '', timed: false),
  };

  String _dayText(WorkoutSplitDay day) => switch (day.exercises.length) {
    0 => 'No exercises',
    1 => '1 exercise',
    final n => '$n exercises',
  };

  /// "1 × 10 warm-up, 3 × 6-8", with what else [other] says differently.
  String _rowText(ExerciseItem row, ExerciseItem? other) {
    final timed = _exercise(row).timed;
    final sets = _targets(row);
    final runs = <(SetTarget, int)>[];
    for (final set in sets) {
      final last = runs.lastOrNull;
      if (last != null && last.$1.sameReps(set)) {
        runs.last = (set, last.$2 + 1);
      } else {
        runs.add((set, 1));
      }
    }
    final text = [
      if (runs.isEmpty) 'No sets',
      for (final (set, count) in runs)
        '$count × ${timed ? set.timeLabel : set.label}'
            '${set.warmup ? ' warm-up' : ''}',
      if (other != null) ...[
        if (_rest(row) != _rest(other))
          _rest(row) == 0 ? 'default rest' : 'rest ${restLabel(_rest(row))}',
        if (row.variantId != other.variantId)
          switch (row) {
            ExerciseItem(:final exerciseId?, :final variantId?) =>
              'on ${variantOf(exerciseId, variantId) ?? 'any variant'}',
            _ => 'on any variant',
          },
      ],
    ].join(', ');
    if (other == null) return text;
    final theirs = _targets(other);
    // Often the same one for every set.
    final instructions = <String, List<String>>{};
    for (final (i, set) in sets.indexed) {
      if (set.instructions.isEmpty) continue;
      if (i < theirs.length && theirs[i].instructions == set.instructions) {
        continue;
      }
      (instructions[set.instructions] ??= []).add(setNameAt(sets, i));
    }
    return _short(
      [
        text,
        for (final MapEntry(key: how, value: names) in instructions.entries)
          '${_upperFirst(names.join(', '))}: ${_withoutStop(how)}',
      ].join('. '),
    );
  }

  static int _rest(ExerciseItem row) => row.restSeconds ?? 0;

  static List<SetTarget> _targets(ExerciseItem row) => [
    for (final set in _byOrder(row.sets, (set) => set.order))
      SetTarget.fromPlanned(set),
  ];

  bool _sameRow(ExerciseItem row, ExerciseItem theirs) {
    final (own, other) = (_targets(row), _targets(theirs));
    if (own.length != other.length || _rest(row) != _rest(theirs)) return false;
    if (theirs.variantId != null && theirs.variantId != row.variantId) {
      return false;
    }
    for (final (i, set) in own.indexed) {
      if (set != other[i]) return false;
    }
    return true;
  }

  /// The places in [mine] -> those in [theirs] of what is the same by [key].
  /// Of several, the first goes with the first.
  Map<int, int> _pairs<T>(
    List<T> mine,
    List<T> theirs,
    Object Function(T item) key,
  ) {
    final places = <Object, List<int>>{};
    for (final (j, item) in theirs.indexed) {
      (places[key(item)] ??= []).add(j);
    }
    final pairs = <int, int>{};
    var last = -1;
    for (final (i, item) in mine.indexed) {
      final left = places[key(item)];
      if (left == null || left.isEmpty) continue;
      final j = pairs[i] = left.removeAt(0);
      if (j < last) _reordered = true;
      last = j;
    }
    return pairs;
  }
}

/// What is here with what only the other plan has woven in, each after what
/// it follows there. At most [limit] are kept.
class _Woven<T> {
  _Woven(this.limit);

  final int limit;
  final List<({T item, bool keep, List<PlanLine> lines, int? match})> _entries =
      [];

  /// The added ones that are kept, by their place in the other plan.
  final Map<int, T> woven = {};

  void addOwn(
    T item, {
    bool keep = true,
    int? match,
    List<PlanLine> lines = const [],
  }) => _entries.add((item: item, keep: keep, lines: lines, match: match));

  void weave(
    List<T> theirs,
    ({T item, bool keep, PlanLine line}) Function(int j, T item, bool fits)
    entryOf, {
    bool Function(T item)? staysWithNext,
  }) {
    final matched = {for (final entry in _entries) ?entry.match};
    var room = limit - kept.length;
    var at = 0;
    for (final (j, item) in theirs.indexed) {
      if (matched.contains(j)) {
        at = _entries.indexWhere((entry) => entry.match == j) + 1;
        while (staysWithNext != null &&
            at < _entries.length &&
            staysWithNext(_entries[at - 1].item)) {
          at++;
        }
        continue;
      }
      final (item: added, :keep, :line) = entryOf(j, item, room > 0);
      if (keep) {
        room--;
        woven[j] = added;
      }
      _entries.insert(at++, (
        item: added,
        keep: keep,
        lines: [line],
        match: null,
      ));
    }
  }

  List<T> get all => [for (final entry in _entries) entry.item];
  List<T> get kept => [
    for (final entry in _entries)
      if (entry.keep) entry.item,
  ];
  List<T> get dropped => [
    for (final entry in _entries)
      if (!entry.keep) entry.item,
  ];
  List<PlanLine> get lines => [for (final entry in _entries) ...entry.lines];
}

/// [text] as far as one side of a line has room for it. A row can have
/// instructions for a hundred sets: a stranger's froze the page that compares
/// them for minutes.
String _short(String text) => text.length <= maxDescriptionLength
    ? text
    : '${clipText(text, maxDescriptionLength ~/ maxUnitsPerCharacter)}...';

/// [text] without the full stop it ends with. A pattern for that would be
/// tried from every place of a text of a stranger's that is all full stops.
String _withoutStop(String text) {
  var end = text.length;
  while (end > 0 && (text[end - 1] == '.' || text[end - 1].trim().isEmpty)) {
    end--;
  }
  return text.substring(0, end);
}

String _upperFirst(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';

List<T> _byOrder<T>(List<T> items, int Function(T item) order) {
  final sorted = [...items.indexed]
    ..sort((a, b) {
      final by = order(a.$2).compareTo(order(b.$2));
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in sorted) item];
}

ExerciseItem _row(
  ExerciseItem row, {
  int? variantId,
  required bool supersetWithNext,
}) => ExerciseItem(
  exerciseId: row.exerciseId,
  variantId: variantId ?? row.variantId,
  pattern: row.pattern,
  restSeconds: row.restSeconds,
  supersetWithNext: supersetWithNext,
  sets: row.sets,
);

WorkoutSplitDay _copy(WorkoutSplitDay day, {int? id}) => WorkoutSplitDay(
  id: id ?? day.id,
  title: day.title,
  description: day.description,
  exercises: day.exercises,
);

/// [split] with another plan, its new days with ids of their own.
WorkoutSplit _version(
  WorkoutSplit split,
  List<WorkoutSplitDay> days, {
  required String title,
  required String description,
}) {
  for (final (i, day) in days.indexed) {
    day.order = i;
  }
  return WorkoutSplit(
      title: title,
      description: description,
      order: split.order,
      lastDayId: split.lastDayId,
      splitDays: days,
    )
    ..id = split.id
    ..assignDayIds();
}
