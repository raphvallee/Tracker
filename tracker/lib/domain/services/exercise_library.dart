import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/fuzzy_search.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;
import 'package:tracker/domain/services/split_rotation.dart';

/// How every list orders names: A to Z whatever the case, and names that
/// differ only in case uppercase first.
int compareNames(String a, String b) {
  final folded = a.toLowerCase().compareTo(b.toLowerCase());
  return folded != 0 ? folded : a.compareTo(b);
}

/// The muscle groups in the order the library lists them.
const muscleGroupOrder = <MuscleGroup>[
  MuscleGroup.chest,
  MuscleGroup.back,
  MuscleGroup.legs,
  MuscleGroup.shoulders,
  MuscleGroup.arms,
  MuscleGroup.abdominals,
];

/// Equipment in the order the library lists it.
const _equipmentOrder = <Equipment>[
  Equipment.machine,
  Equipment.cable,
  Equipment.dumbbell,
  Equipment.barbell,
  Equipment.bodyweight,
];

String muscleGroupLabel(MuscleGroup group) => switch (group) {
  MuscleGroup.abdominals => 'Abdominals',
  MuscleGroup.arms => 'Arms',
  MuscleGroup.shoulders => 'Shoulders',
  MuscleGroup.back => 'Back',
  MuscleGroup.legs => 'Legs',
  MuscleGroup.chest => 'Chest',
};

/// A muscle's everyday name, the only one shown: "Lats", "Front delts",
/// "Quads".
String muscleLabel(Muscle muscle) => switch (muscle) {
  Muscle.abdominals => 'Abs',
  Muscle.obliques => 'Obliques',
  Muscle.biceps => 'Biceps',
  Muscle.triceps => 'Triceps',
  Muscle.frontDelts => 'Front delts',
  Muscle.sideDelts => 'Side delts',
  Muscle.rearDelts => 'Rear delts',
  Muscle.lowerBack => 'Lower back',
  Muscle.lats => 'Lats',
  Muscle.traps => 'Traps',
  Muscle.upperChest => 'Upper chest',
  Muscle.chest => 'Mid chest',
  Muscle.glutes => 'Glutes',
  Muscle.gastroc => 'Calves',
  Muscle.soleus => 'Lower calves',
  Muscle.hamstrings => 'Hamstrings',
  Muscle.quadriceps => 'Quads',
  Muscle.adductors => 'Adductors',
  Muscle.forearms => 'Forearms',
};

/// [exercises] under each muscle group their target muscles belong to: an
/// exercise for two muscles of one group is listed once.
Map<MuscleGroup, List<Exercise>> groupExercisesByMuscle(
  List<Exercise> exercises,
) {
  final grouped = <MuscleGroup, List<Exercise>>{};
  for (final exercise in exercises) {
    for (final group in _groupsOf(exercise)) {
      grouped.putIfAbsent(group, () => []).add(exercise);
    }
  }
  return grouped;
}

Set<MuscleGroup> _groupsOf(Exercise exercise) => {
  for (final muscle in exercise.primaryMuscle) Muscle.muscleToGroup[muscle]!,
};

/// The last time an exercise was trained, and its top set that day (see
/// [topSetOf]). A day with only warm-ups of it does not count.
class ExerciseActivity {
  const ExerciseActivity({required this.lastTrained, required this.topSet});

  final DateTime lastTrained;
  final WorkoutSet topSet;
}

/// Each exercise logged in [sessions], by id, with its latest workout.
Map<int, ExerciseActivity> exerciseActivityOf(
  Iterable<WorkoutSession> sessions, {
  required Set<int> timed,
}) {
  final newestFirst = sessions.toList()
    ..sort((a, b) => b.startTime.compareTo(a.startTime));
  final found = <int, ExerciseActivity>{};
  for (final session in newestFirst) {
    for (final logged in groupByExercise(session.sets)) {
      if (found.containsKey(logged.exerciseId)) continue;
      if (topSetOf(logged.sets, timed: timed.contains(logged.exerciseId))
          case final top?) {
        found[logged.exerciseId] = ExerciseActivity(
          lastTrained: session.startTime,
          topSet: top,
        );
      }
    }
  }
  return found;
}

/// Where each session started from a split day sits in its split, for
/// [currentSplitOf].
List<SplitDayVisit> splitVisitsOf(Iterable<WorkoutSession> sessions) => [
  for (final session in sessions)
    if ((session.splitId, session.splitDayId) case (
      final splitId?,
      final dayId?,
    ))
      SplitDayVisit(
        splitId: splitId,
        dayId: dayId,
        startTime: session.startTime,
      ),
];

/// What the library is sorted into: muscle groups, movements, or equipment.
enum ExerciseGrouping { muscle, movement, equipment }

/// One line of a group's breakdown: how many of its exercises work a muscle
/// (for movements and equipment, a muscle group).
class LibraryPart {
  const LibraryPart({required this.label, required this.total});

  final String label;
  final int total;

  @override
  bool operator ==(Object other) =>
      other is LibraryPart && label == other.label && total == other.total;

  @override
  int get hashCode => Object.hash(label, total);

  @override
  String toString() => 'LibraryPart($label, $total)';
}

/// A muscle group, movement or piece of equipment and its exercises, A to Z.
class LibraryGroup {
  const LibraryGroup({
    required this.key,
    required this.title,
    required this.exercises,
    required this.parts,
    this.movement,
  });

  /// Stays the same for the same group across reloads: "muscle-back",
  /// "movement-squat".
  final String key;
  final String title;
  final List<Exercise> exercises;
  final List<LibraryPart> parts;

  /// The movement this group is for; null for a muscle group or equipment.
  final MovementPattern? movement;
}

/// The exercise library with when each exercise was last trained and which
/// ones the current split uses: what the Exercises tab shows, worked out
/// once per load.
class ExerciseLibrary {
  ExerciseLibrary({
    required List<Exercise> exercises,
    this.activity = const {},
    this.split,
    required this.now,
  }) : exercises = List.unmodifiable(
         [...exercises]..sort((a, b) => compareNames(a.title, b.title)),
       ),
       _inSplit = {
         for (final day in split?.splitDays ?? const <WorkoutSplitDay>[])
           for (final item in day.exercises) ?item.exerciseId,
       };

  /// The library from what is saved. Its split is the one the Workout tab
  /// trains from: [currentSplitId]'s, else the last trained (see
  /// [currentSplitOf]).
  factory ExerciseLibrary.read({
    required List<Exercise> exercises,
    required Iterable<WorkoutSession> sessions,
    List<WorkoutSplit> splits = const [],
    int? currentSplitId,
    required DateTime now,
  }) => ExerciseLibrary(
    exercises: exercises,
    activity: exerciseActivityOf(
      sessions,
      timed: {
        for (final exercise in exercises)
          if (exercise.timed) exercise.id,
      },
    ),
    split: currentSplitOf(
      splits,
      splitVisitsOf(sessions),
      currentSplitId: currentSplitId,
    ),
    now: now,
  );

  /// Every exercise, A to Z.
  final List<Exercise> exercises;

  /// The latest workout of each exercise ever logged, by exercise id.
  final Map<int, ExerciseActivity> activity;

  /// The current split; null when there are no splits.
  final WorkoutSplit? split;
  final DateTime now;

  final Set<int> _inSplit;
  final Map<ExerciseGrouping, List<LibraryGroup>> _groups = {};
  List<Exercise>? _recent;

  bool get isEmpty => exercises.isEmpty;

  ExerciseActivity? activityOf(Exercise exercise) => activity[exercise.id];

  /// Planned on some day of the current split.
  bool inSplit(Exercise exercise) => _inSplit.contains(exercise.id);

  /// The exercises ever trained, the most recently trained first, the ones
  /// of one workout A to Z.
  List<Exercise> get recentlyTrained => _recent ??= List.unmodifiable(
    exercises.where((e) => activity.containsKey(e.id)).toList()..sort((a, b) {
      final byDate = activity[b.id]!.lastTrained.compareTo(
        activity[a.id]!.lastTrained,
      );
      return byDate != 0 ? byDate : compareNames(a.title, b.title);
    }),
  );

  /// The library sorted by [grouping], empty groups left out.
  List<LibraryGroup> groupsBy(ExerciseGrouping grouping) =>
      _groups[grouping] ??= List.unmodifiable(
        switch (grouping) {
          ExerciseGrouping.muscle => _byMuscle(),
          ExerciseGrouping.movement => [
            for (final movement in MovementPattern.values)
              _group(
                'movement-${movement.name}',
                movement.label,
                exercises.where((e) => e.movementPatterns.contains(movement)),
                movement: movement,
              ),
          ],
          ExerciseGrouping.equipment => [
            for (final equipment in _equipmentOrder)
              _group(
                'equipment-${equipment.name}',
                equipment.displayName,
                exercises.where((e) => e.equipment.contains(equipment)),
              ),
          ],
        }.whereType<LibraryGroup>(),
      );

  List<LibraryGroup?> _byMuscle() => [
    for (final group in muscleGroupOrder)
      _group(
        'muscle-${group.name}',
        muscleGroupLabel(group),
        exercises.where((e) => _groupsOf(e).contains(group)),
        parts: (members) => [
          for (final MapEntry(key: muscle, value: of)
              in Muscle.muscleToGroup.entries)
            if (of == group)
              _part(
                muscleLabel(muscle),
                members.where((e) => e.primaryMuscle.contains(muscle)),
              ),
        ],
      ),
    // Only an exercise from a file can lack one: listed, so it can be given.
    _group(
      'muscle-none',
      'No muscle set',
      exercises.where((e) => e.primaryMuscle.isEmpty),
      parts: (_) => const [],
    ),
  ];

  /// A group of [members], broken down by [parts] (by muscle group unless
  /// given); null when it has no exercises.
  LibraryGroup? _group(
    String key,
    String title,
    Iterable<Exercise> members, {
    List<LibraryPart?> Function(List<Exercise> members)? parts,
    MovementPattern? movement,
  }) {
    final list = List<Exercise>.unmodifiable(members);
    if (list.isEmpty) return null;
    final breakdown =
        parts?.call(list) ??
        [
          for (final group in muscleGroupOrder)
            _part(
              muscleGroupLabel(group),
              list.where((e) => _groupsOf(e).contains(group)),
            ),
        ];
    return LibraryGroup(
      key: key,
      title: title,
      exercises: list,
      parts: List.unmodifiable(breakdown.whereType<LibraryPart>()),
      movement: movement,
    );
  }

  LibraryPart? _part(String label, Iterable<Exercise> members) {
    final total = members.length;
    return total == 0 ? null : LibraryPart(label: label, total: total);
  }

  /// The exercises [text] finds. First the names that hold it as typed, its
  /// shorthand spelled out, then
  /// the names with a word for each typed word, then the exercises that need
  /// the equipment, a primary or secondary muscle, a primary muscle's group or
  /// a movement to match them all. The last two forgive typos; each part is A
  /// to Z. Text with no letter a to z or digit only finds exercise and machine
  /// names that hold it.
  List<Exercise> search(String text) {
    final typed = normalizedName(text);
    if (typed.isEmpty) return exercises;
    final query = FuzzyQuery(typed);
    final needle = _needleOf(typed, query);
    final asTyped = <Exercise>[];
    final byName = <Exercise>[];
    final byOther = <Exercise>[];
    for (final exercise in exercises) {
      final (title, name, all) = _wordsFor(exercise);
      if (title.contains(needle)) {
        asTyped.add(exercise);
        continue;
      }
      if (!query.isEmpty && query.findsAll(name)) {
        byName.add(exercise);
      } else if ((!query.isEmpty && query.findsAll(all)) ||
          _namesIn(exercise).any((name) => _holds(name, needle))) {
        byOther.add(exercise);
      }
    }
    return [...asTyped, ...byName, ...byOther];
  }

  /// What a name has to hold to match [typed] as it stands. Shorthand is
  /// compared as what it stands for: "bb" is barbell, not the middle of
  /// "dumbbell".
  static String _needleOf(String typed, FuzzyQuery query) {
    final words = query.words.join(' ');
    return words == searchWords(typed).join(' ') ? typed : words;
  }

  static bool _holds(String name, String needle) =>
      normalizedName(name).contains(needle);

  /// Splits every exercise into its words now, so the first letter typed does
  /// not pay for it: call when a search field gets focus.
  void prepareSearch() => exercises.forEach(_wordsFor);

  /// Each exercise prepared for search so far, by id: its [normalizedName],
  /// the name's words, and all the words it is found by.
  final Map<int, (String, List<String>, List<String>)> _words = {};

  (String, List<String>, List<String>) _wordsFor(Exercise exercise) =>
      _words[exercise.id] ??= _wordsOf(exercise);

  static (String, List<String>, List<String>) _wordsOf(Exercise exercise) {
    final name = searchWords(exercise.title);
    return (
      normalizedName(exercise.title),
      name,
      [...name, ..._otherWords(exercise)],
    );
  }

  /// The person's own names in [exercise]: its machines' and variants'.
  static Iterable<String> _namesIn(Exercise exercise) => [
    for (final machine in exercise.machines)
      if (machine.name.isNotEmpty) machine.name,
    for (final variant in exercise.variants) variant.name,
  ];

  /// The machine or variant of [exercise] that the search [text] names, when
  /// its own name does not match: why it was found.
  static String? machineFoundBy(String text, Exercise exercise) {
    if (_namesIn(exercise).isEmpty) return null;
    final typed = normalizedName(text);
    if (typed.isEmpty) return null;
    final query = FuzzyQuery(typed);
    final needle = _needleOf(typed, query);
    bool finds(String name) =>
        _holds(name, needle) ||
        (!query.isEmpty && query.findsAll(searchWords(name)));
    if (finds(exercise.title)) return null;
    return _namesIn(exercise).where(finds).firstOrNull;
  }

  static Iterable<String> _otherWords(Exercise exercise) => searchWords(
    [
      for (final equipment in exercise.equipment) equipment.displayName,
      for (final muscle in [
        ...exercise.primaryMuscle,
        ...?exercise.secondaryMuscle,
      ]) ...[
        muscleLabel(muscle),
        // "soleus" is typed too, though it is shown as "Lower calves".
        muscle.name,
      ],
      for (final group in _groupsOf(exercise)) muscleGroupLabel(group),
      for (final pattern in exercise.movementPatterns) pattern.label,
      ..._namesIn(exercise),
    ].join(' '),
  );
}
