import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/session_merge.dart';
import 'package:tracker/domain/services/split_merge.dart';

/// What a backup or a shared split brings, in the order it is asked about: a
/// later answer never changes an earlier question.
enum ImportKind { gym, exercise, split, workout }

/// A record of the file, by its id there.
typedef ImportItem = ({ImportKind kind, int id});

/// What becomes of something of the file that looks like something here.
enum ImportPick {
  /// The two become one.
  merge,

  /// The file's is added next to the one here.
  keepBoth,

  /// The one here stays as it is.
  mine,

  /// The file's takes the place of the one here.
  theirs,
}

/// The answers given so far while a file is imported. Whatever is not
/// answered changes nothing that is here.
class ImportChoices {
  const ImportChoices({
    this.picks = const {},
    this.sides = const {},
    this.names = const {},
    this.leftOut = const {},
  });

  final Map<ImportItem, ImportPick> picks;

  /// Line by line, whether the file's side is taken: by [PlanLine.id] in a
  /// split that is merged, by [SetLine.id] in a workout. A line not in here
  /// goes by its default, or by the workout's pick.
  final Map<ImportItem, Map<Object, bool>> sides;

  /// Names typed for what is added or merged.
  final Map<ImportItem, String> names;

  /// What is not imported. What something imported needs comes anyway.
  final Set<ImportItem> leftOut;

  /// Another pick starts over: the lines and the name were chosen for the
  /// one before. A workout's pick is for all of its sets, so the same one
  /// again takes back those chosen one by one.
  ImportChoices withPick(Iterable<ImportItem> items, ImportPick pick) {
    final changed = {
      for (final item in items)
        if (picks[item] != pick) item,
    };
    return ImportChoices(
      picks: {...picks, for (final item in items) item: pick},
      sides: _without(sides, {
        ...changed,
        for (final item in items)
          if (item.kind == ImportKind.workout) item,
      }),
      names: _without(names, changed),
      leftOut: leftOut,
    );
  }

  /// [pick] says what [item] is while its line [id] is chosen: a line of a
  /// split only counts in a merged one.
  ImportChoices withSide(
    ImportItem item,
    Object id, {
    required ImportPick pick,
    required bool theirs,
  }) => ImportChoices(
    picks: {...picks, item: pick},
    sides: {
      ...sides,
      item: {...?sides[item], id: theirs},
    },
    names: names,
    leftOut: leftOut,
  );

  /// As if [item] was never asked about.
  ImportChoices withoutPick(ImportItem item) => ImportChoices(
    picks: _without(picks, {item}),
    sides: _without(sides, {item}),
    names: _without(names, {item}),
    leftOut: leftOut,
  );

  /// A blank [name] is the one it would get by itself.
  ImportChoices withName(ImportItem item, String name) => ImportChoices(
    picks: picks,
    sides: sides,
    names: name.trim().isEmpty
        ? _without(names, {item})
        : {...names, item: name.trim()},
    leftOut: leftOut,
  );

  ImportChoices withLeftOut(
    Iterable<ImportItem> items, {
    required bool leftOut,
  }) => ImportChoices(
    picks: picks,
    sides: sides,
    names: names,
    leftOut: leftOut
        ? {...this.leftOut, ...items}
        : this.leftOut.difference(items.toSet()),
  );

  static Map<ImportItem, T> _without<T>(
    Map<ImportItem, T> map,
    Set<ImportItem> items,
  ) => {
    for (final entry in map.entries)
      if (!items.contains(entry.key)) entry.key: entry.value,
  };
}

/// Something of the file that looks like something here, and what is done
/// with it as things stand.
sealed class ImportQuestion {
  const ImportQuestion({required this.id, required this.pick});

  final int id;
  final ImportPick pick;

  ImportKind get kind;
  List<ImportPick> get options;

  /// The record here it is about.
  int get mineId;

  ImportItem get item => (kind: kind, id: id);
}

const _oneOrTwo = [ImportPick.merge, ImportPick.keepBoth];

/// A gym of the same name as one here, and nothing that says it is that one.
class GymQuestion extends ImportQuestion {
  const GymQuestion({
    required super.id,
    required super.pick,
    required this.mine,
    required this.theirs,
    required this.name,
    required this.myUse,
    required this.theirUse,
  });

  final Gym mine;
  final Gym theirs;

  /// What it is called afterwards: the merged one, or the one added.
  final String name;
  final ({int workouts, DateTime? last}) myUse;
  final ({int workouts, DateTime? last}) theirUse;

  @override
  ImportKind get kind => ImportKind.gym;

  @override
  int get mineId => mine.id;

  @override
  List<ImportPick> get options => _oneOrTwo;
}

/// An exercise with nearly the name of one here.
class ExerciseQuestion extends ImportQuestion {
  const ExerciseQuestion({
    required super.id,
    required super.pick,
    required this.mine,
    required this.theirs,
    required this.name,
    required this.myUse,
    required this.theirUse,
  });

  final Exercise mine;
  final Exercise theirs;

  /// What it is called afterwards: the merged one, or the one added.
  final String name;
  final ExerciseUse myUse;
  final ExerciseUse theirUse;

  @override
  ImportKind get kind => ImportKind.exercise;

  @override
  int get mineId => mine.id;

  @override
  List<ImportPick> get options => _oneOrTwo;
}

/// What an exercise was logged with: enough to tell whether two are one.
typedef ExerciseUse = ({int sets, WorkoutSet? best, DateTime? last});

/// A split of the same name as one here with another plan, or a shared one
/// that is already here.
class SplitQuestion extends ImportQuestion {
  const SplitQuestion({
    required super.id,
    required super.pick,
    required this.mine,
    required this.title,
    required this.name,
    required this.comparison,
  });

  final WorkoutSplit mine;

  /// Its name in the file.
  final String title;

  /// What it is called afterwards: the merged one, or the one added.
  final String name;
  final SplitComparison comparison;

  /// Whether merging takes something of the one here away.
  bool get mergesOverMine =>
      pick == ImportPick.merge &&
      comparison.lines.any((line) => line.takesTheirs && line.hasMine);

  @override
  ImportKind get kind => ImportKind.split;

  @override
  int get mineId => mine.id;

  @override
  List<ImportPick> get options => optionsOf(comparison);

  static List<ImportPick> optionsOf(SplitComparison comparison) => [
    if (comparison.lines.isNotEmpty) ImportPick.merge,
    ImportPick.keepBoth,
    ImportPick.mine,
    if (!comparison.isSame) ImportPick.theirs,
  ];
}

/// A workout that is here too, with other numbers or without some of its
/// sets. Sets that only the one here has are left alone.
class WorkoutQuestion extends ImportQuestion {
  const WorkoutQuestion({
    required super.id,
    required super.pick,
    required this.mine,
    required this.lines,
    required this.same,
  });

  final WorkoutSession mine;
  final List<SetLine> lines;

  /// How many sets both have.
  final int same;

  /// Whether some lines are one side's and some the other's.
  bool get mixed =>
      lines.any((l) => l.takesTheirs) && lines.any((l) => !l.takesTheirs);

  /// Whether a number logged here is replaced, not only sets added.
  bool get replacesMine =>
      lines.any((line) => line.takesTheirs && line.mine != null);

  @override
  ImportKind get kind => ImportKind.workout;

  @override
  int get mineId => mine.id;

  @override
  List<ImportPick> get options => const [ImportPick.mine, ImportPick.theirs];
}
