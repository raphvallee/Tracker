import 'dart:math' as math;

import 'package:tracker/domain/models/hold_time.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';

/// A planned set's rep target: fixed reps ([maxReps] null) or a range, for
/// a working set or a [warmup], and how to do it ([instructions]).
class SetTarget {
  const SetTarget(this.minReps, [this.maxReps])
    : warmup = false,
      instructions = '';

  const SetTarget.warmup(this.minReps, [this.maxReps])
    : warmup = true,
      instructions = '';

  const SetTarget._(
    this.minReps,
    this.maxReps, {
    required this.warmup,
    required this.instructions,
  });

  /// Ranges whose max does not exceed the min read as fixed reps.
  factory SetTarget.fromPlanned(PlannedSet set) => SetTarget(
    set.minReps,
    set.maxReps != null && set.maxReps! > set.minReps ? set.maxReps : null,
  ).withWarmup(set.isWarmup).withInstructions(set.instructions ?? '');

  static SetTarget? fromJson(Object? json) {
    if (json is! List || json.isEmpty || json.first is! int) return null;
    final min = json.first as int;
    final max = json.length > 1 && json[1] is int ? json[1] as int : null;
    if (min < 1) return null;
    return SetTarget(min, max != null && max > min ? max : null)
        .withWarmup(json.length > 2 && json[2] == true)
        .withInstructions(
          json.length > 3 && json[3] is String ? json[3] as String : '',
        );
  }

  final int minReps;
  final int? maxReps;

  /// Not one of the exercise's working sets.
  final bool warmup;

  /// How to do the set, in the words of who planned it; empty without any.
  final String instructions;

  bool get isRange => maxReps != null;

  String get label => maxReps == null ? '$minReps' : '$minReps-$maxReps';

  /// [label] for a timed exercise, whose targets are seconds: "0:45",
  /// "0:30-1:00".
  String get timeLabel => maxReps == null
      ? holdLabel(minReps)
      : '${holdLabel(minReps)}-${holdLabel(maxReps!)}';

  String get unit => !isRange && minReps == 1 ? 'rep' : 'reps';

  /// "8-12 reps", "1 rep", "10 warm-up reps".
  String get description => warmup ? '$label warm-up $unit' : '$label $unit';

  /// [description], or for a timed exercise its time: "0:45", "0:30
  /// warm-up".
  String describe({required bool timed}) => !timed
      ? description
      : warmup
      ? '$timeLabel warm-up'
      : timeLabel;

  SetTarget withWarmup(bool warmup) =>
      SetTarget._(minReps, maxReps, warmup: warmup, instructions: instructions);

  SetTarget withInstructions(String instructions) => SetTarget._(
    minReps,
    maxReps,
    warmup: warmup,
    instructions: clipText(instructions.trim(), maxInstructionsLength).trim(),
  );

  /// Whether [other] asks for the same reps and kind of set, whatever its
  /// [instructions].
  bool sameReps(SetTarget other) =>
      minReps == other.minReps &&
      maxReps == other.maxReps &&
      warmup == other.warmup;

  PlannedSet toPlanned(int order) => PlannedSet(
    order: order,
    minReps: minReps,
    maxReps: maxReps,
    isWarmup: warmup,
    instructions: instructions.isEmpty ? null : instructions,
  );

  List<Object?> toJson() => [
    minReps,
    maxReps,
    if (warmup || instructions.isNotEmpty) warmup,
    if (instructions.isNotEmpty) instructions,
  ];

  @override
  bool operator ==(Object other) =>
      other is SetTarget &&
      sameReps(other) &&
      instructions == other.instructions;

  @override
  int get hashCode => Object.hash(minReps, maxReps, warmup, instructions);
}

/// The target a timed exercise starts on: half a minute held.
const timedSetTarget = SetTarget(30);

/// [sets] asking for [target] instead, warm-ups and instructions kept: for
/// an exercise whose targets changed between reps and seconds.
List<PlannedSet> retargeted(List<PlannedSet> sets, SetTarget target) => [
  for (final set in sets)
    target
        .withWarmup(set.isWarmup)
        .withInstructions(set.instructions ?? '')
        .toPlanned(set.order),
];

/// "3 sets of 8-12 reps", or every target in order when they differ; warm-ups
/// lead: "2 warm-ups, then 3 sets of 8-12 reps". For a [timed] exercise the
/// targets are times: "3 sets of 0:45".
String setsSummary(List<SetTarget> sets, {required bool timed}) {
  if (sets.isEmpty) return 'No sets';
  final warmups = [
    for (final set in sets)
      if (set.warmup) set,
  ];
  final working = [
    for (final set in sets)
      if (!set.warmup) set,
  ];
  if (warmups.isEmpty) return _summary(working, 'set', timed);
  if (working.isEmpty) return _summary(warmups, 'warm-up', timed);
  final count = warmups.length == 1
      ? '1 warm-up'
      : '${warmups.length} warm-ups';
  return '$count, then ${_summary(working, 'set', timed)}';
}

/// What the set at [index] of [sets] is called: "set 2", its place among the
/// working sets, or "warm-up", numbered when there are several.
String setNameAt(List<SetTarget> sets, int index) {
  final warmup = sets[index].warmup;
  final number = sets.take(index + 1).where((s) => s.warmup == warmup).length;
  if (!warmup) return 'set $number';
  return sets.where((s) => s.warmup).length == 1
      ? 'warm-up'
      : 'warm-up $number';
}

String _summary(List<SetTarget> sets, String noun, bool timed) {
  final count = sets.length == 1 ? '1 $noun' : '${sets.length} ${noun}s';
  if (sets.every((set) => set.sameReps(sets.first))) {
    return '$count of '
        '${sets.first.withWarmup(false).describe(timed: timed)}';
  }
  if (timed) return '$count: ${sets.map((set) => set.timeLabel).join(', ')}';
  return '$count: ${sets.map((set) => set.label).join(', ')} reps';
}

/// One row of a [DayDraft]: a fixed exercise, or a movement whose exercise
/// is chosen at each workout.
class ExerciseDraft implements SupersetRow<ExerciseDraft> {
  const ExerciseDraft({
    required int this.exerciseId,
    this.origin,
    this.reordered = false,
    this.sets = const [],
    this.restSeconds,
    this.supersetWithNext = false,
    this.variantId,
  }) : pattern = null;

  const ExerciseDraft.movement(
    MovementPattern this.pattern, {
    this.sets = const [],
  }) : exerciseId = null,
       origin = null,
       reordered = false,
       restSeconds = null,
       supersetWithNext = false,
       variantId = null;

  const ExerciseDraft._({
    required this.exerciseId,
    required this.pattern,
    this.origin,
    this.reordered = false,
    this.sets = const [],
    this.restSeconds,
    this.supersetWithNext = false,
    this.variantId,
  });

  factory ExerciseDraft.fromItem(
    ExerciseItem item, {
    int? origin,
    required SetTarget fallback,
  }) => ExerciseDraft._(
    exerciseId: item.exerciseId,
    pattern: item.pattern,
    origin: origin,
    sets: item.sets.isEmpty
        ? [fallback]
        : [for (final set in item.sets) SetTarget.fromPlanned(set)],
    // As Save and the review read it, so a draft edited back equals its base.
    restSeconds: ownRest(item.restSeconds),
    supersetWithNext: item.supersetWithNext,
    variantId: item.variantId,
  );

  factory ExerciseDraft.fromJson(Map<String, dynamic> json) => ExerciseDraft._(
    exerciseId: json['exerciseId'] is int ? json['exerciseId'] as int : null,
    pattern: MovementPattern.values.asNameMap()[json['pattern']],
    origin: json['origin'] is int ? json['origin'] as int : null,
    reordered: json['reordered'] == true,
    sets: json['sets'] is List
        ? (json['sets'] as List)
              .map(SetTarget.fromJson)
              .whereType<SetTarget>()
              .toList(growable: false)
        : const [],
    restSeconds: json['restSeconds'] is int ? json['restSeconds'] as int : null,
    supersetWithNext: json['supersetWithNext'] == true,
    variantId: json['variantId'] is int ? json['variantId'] as int : null,
  );

  /// The fixed exercise; null for a movement.
  final int? exerciseId;

  /// The movement planned in place of an exercise; null for an exercise.
  final MovementPattern? pattern;

  /// What the row is called; [nameOf] names an exercise by id.
  String nameWith(String Function(int exerciseId) nameOf) =>
      pattern?.label ?? nameOf(exerciseId ?? 0);

  /// Position in the saved day this exercise came from; null when it was
  /// added in the draft.
  final int? origin;

  /// Dragged to another place in the draft. A hint for the review, not
  /// content (equality ignores it): when a move reads two ways, as when two
  /// neighbours swap, the review names the exercise that was dragged.
  final bool reordered;

  final List<SetTarget> sets;

  /// The rest after each set, in seconds; null (or 0, in old splits)
  /// follows the default rest.
  final int? restSeconds;

  @override
  final bool supersetWithNext;

  /// The exercise's variant to do it on; null for any.
  final int? variantId;

  ExerciseDraft copyWith({List<SetTarget>? sets, bool? reordered}) =>
      ExerciseDraft._(
        exerciseId: exerciseId,
        pattern: pattern,
        origin: origin,
        reordered: reordered ?? this.reordered,
        sets: sets ?? this.sets,
        restSeconds: restSeconds,
        supersetWithNext: supersetWithNext,
        variantId: variantId,
      );

  @override
  ExerciseDraft withSuperset(bool withNext) => withNext == supersetWithNext
      ? this
      : ExerciseDraft._(
          exerciseId: exerciseId,
          pattern: pattern,
          origin: origin,
          reordered: reordered,
          sets: sets,
          restSeconds: restSeconds,
          supersetWithNext: withNext,
          variantId: variantId,
        );

  /// The exercise resting [seconds] after each set; null follows the
  /// default rest. Old splits hold 0 for the default: it stays as it is.
  ExerciseDraft withRest(int? seconds) {
    int? own(int? value) => value != null && value > 0 ? value : null;
    if (own(seconds) == own(restSeconds)) return this;
    return ExerciseDraft._(
      exerciseId: exerciseId,
      pattern: pattern,
      origin: origin,
      reordered: reordered,
      sets: sets,
      restSeconds: own(seconds),
      supersetWithNext: supersetWithNext,
      variantId: variantId,
    );
  }

  /// The exercise done on its variant [variantId]; null for any.
  ExerciseDraft onVariant(int? variantId) => ExerciseDraft._(
    exerciseId: exerciseId,
    pattern: pattern,
    origin: origin,
    reordered: reordered,
    sets: sets,
    restSeconds: restSeconds,
    supersetWithNext: supersetWithNext,
    variantId: variantId,
  );

  ExerciseDraft withSet(int index, SetTarget target) {
    if (index < 0 || index >= sets.length) return this;
    return copyWith(sets: [...sets]..[index] = target);
  }

  /// Whether no set can be added.
  bool get isFull => sets.length >= maxRowSets;

  /// Adds a working set copying the reps of the last working one (see
  /// [setToCopy], [fallback] when there is none), without its instructions.
  ExerciseDraft addSet(SetTarget fallback) => isFull
      ? this
      : copyWith(
          sets: [
            ...sets,
            (sets.isEmpty
                    ? fallback
                    : setToCopy(sets, isWarmup: (set) => set.warmup))
                .withWarmup(false)
                .withInstructions(''),
          ],
        );

  ExerciseDraft removeSet(int index) {
    if (index < 0 || index >= sets.length || sets.length <= 1) return this;
    return copyWith(sets: [...sets]..removeAt(index));
  }

  /// [to] is the set's place once it has left [from].
  ExerciseDraft moveSet(int from, int to) {
    if (from < 0 || from >= sets.length) return this;
    final list = [...sets];
    final moved = list.removeAt(from);
    return copyWith(sets: list..insert(to.clamp(0, list.length), moved));
  }

  /// Every set of [target]'s type (warm-up or working) takes its reps
  /// and instructions.
  ExerciseDraft withTargetForType(SetTarget target) => copyWith(
    sets: [
      for (final set in sets)
        if (set.warmup == target.warmup) target else set,
    ],
  );

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId,
    'pattern': pattern?.name,
    'origin': origin,
    'reordered': reordered,
    'sets': [for (final set in sets) set.toJson()],
    'restSeconds': restSeconds,
    if (supersetWithNext) 'supersetWithNext': true,
    'variantId': ?variantId,
  };

  @override
  bool operator ==(Object other) =>
      other is ExerciseDraft &&
      exerciseId == other.exerciseId &&
      pattern == other.pattern &&
      origin == other.origin &&
      restSeconds == other.restSeconds &&
      supersetWithNext == other.supersetWithNext &&
      variantId == other.variantId &&
      _listEquals(sets, other.sets);

  @override
  int get hashCode => Object.hash(
    exerciseId,
    pattern,
    origin,
    restSeconds,
    supersetWithNext,
    variantId,
    Object.hashAll(sets),
  );
}

/// One day of a [SplitDraft].
class DayDraft {
  const DayDraft({
    required this.title,
    this.id = 0,
    this.origin,
    this.reordered = false,
    this.description = '',
    this.exercises = const [],
  });

  factory DayDraft.fromJson(Map<String, dynamic> json) => DayDraft(
    title: json['title'] is String ? json['title'] as String : '',
    id: json['id'] is int ? json['id'] as int : 0,
    origin: json['origin'] is int ? json['origin'] as int : null,
    reordered: json['reordered'] == true,
    description: json['description'] is String
        ? json['description'] as String
        : '',
    exercises: json['exercises'] is List
        ? (json['exercises'] as List)
              .whereType<Map>()
              .map((e) => ExerciseDraft.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
        : const [],
  );

  /// [WorkoutSplitDay.id] of the saved day; 0 for one added in the draft.
  final int id;

  /// Position in the saved split this day came from; null when it was added
  /// in the draft.
  final int? origin;

  /// Dragged to another place in the draft; see [ExerciseDraft.reordered].
  final bool reordered;

  final String title;
  final String description;
  final List<ExerciseDraft> exercises;

  int get workingSetCount => _count(warmup: false);

  int get warmupCount => _count(warmup: true);

  int _count({required bool warmup}) => exercises.fold(
    0,
    (total, exercise) =>
        total + exercise.sets.where((set) => set.warmup == warmup).length,
  );

  DayDraft copyWith({
    String? title,
    String? description,
    List<ExerciseDraft>? exercises,
    bool? reordered,
  }) => DayDraft(
    id: id,
    origin: origin,
    reordered: reordered ?? this.reordered,
    title: title ?? this.title,
    description: description ?? this.description,
    exercises: exercises ?? this.exercises,
  );

  /// Whether no row can be added.
  bool get isFull => exercises.length >= maxDayRows;

  /// Adds a row doing [exerciseId], even when the day does it already: a
  /// day may list an exercise twice.
  DayDraft addExercise(int exerciseId, List<SetTarget> sets) => isFull
      ? this
      : copyWith(
          exercises: [
            ...exercises,
            ExerciseDraft(exerciseId: exerciseId, sets: sets),
          ],
        );

  /// The [patterns] a row can still be added for.
  List<MovementPattern> fitting(Iterable<MovementPattern> patterns) =>
      patterns.take(math.max(0, maxDayRows - exercises.length)).toList();

  /// Adds a row per movement that is [fitting], each planning [sets].
  DayDraft addMovements(
    Iterable<MovementPattern> patterns,
    List<SetTarget> sets,
  ) => copyWith(
    exercises: [
      ...exercises,
      for (final pattern in fitting(patterns))
        ExerciseDraft.movement(pattern, sets: sets),
    ],
  );

  DayDraft removeExercise(int index) {
    if (index < 0 || index >= exercises.length) return this;
    return copyWith(exercises: exercises.withoutRow(index));
  }

  /// Puts back the exercise [baseDay] holds at [origin], among the kept
  /// exercises that came before it in the saved day, and back in its saved
  /// superset when a row of it is beside it.
  DayDraft restoreExercise(DayDraft baseDay, int origin) {
    if (origin < 0 || origin >= baseDay.exercises.length) return this;
    if (exercises.any((exercise) => exercise.origin == origin)) return this;
    if (isFull) return this;
    final saved = baseDay.exercises;
    final at = exercises
        .where((e) => e.origin != null && e.origin! < origin)
        .length;
    final run = saved.runOf(origin);
    bool mate(int i) {
      if (i < 0 || i >= exercises.length) return false;
      final other = exercises[i].origin;
      return other != null && run.contains(other);
    }

    // Beside what is left of its superset, wherever that was dragged.
    final mates = [
      for (var i = 0; i < exercises.length; i++)
        if (mate(i)) i,
    ];
    var index = mates.isEmpty
        ? _insertionIndex(exercises.map((e) => e.origin), at)
        : mates.firstWhere(
            (i) => exercises[i].origin! > origin,
            orElse: () => mates.last + 1,
          );
    // Never into the middle of a superset it was not in.
    while (mates.isEmpty &&
        index > 0 &&
        index < exercises.length &&
        exercises[index - 1].supersetWithNext) {
      index++;
    }
    final list = [...exercises];
    var withNext = mate(index);
    if (mate(index - 1)) {
      withNext = withNext || list[index - 1].supersetWithNext;
      list[index - 1] = list[index - 1].withSuperset(true);
    } else if (index > 0 && list[index - 1].supersetWithNext) {
      withNext = true;
    }
    return copyWith(
      exercises: list
        ..insert(
          index,
          saved[origin].withSuperset(withNext && index < exercises.length),
        ),
    );
  }

  /// Moves the exercise or superset at [from] to [to], both places among
  /// the day's [SupersetRows.runs]. What moved is marked
  /// [ExerciseDraft.reordered].
  DayDraft reorderRun(int from, int to) {
    final runs = exercises.runs;
    if (from < 0 || from >= runs.length) return this;
    if (to.clamp(0, runs.length - 1) == from) return this;
    return copyWith(exercises: _marked(runs[from]).withRunMoved(from, to));
  }

  /// Makes the exercise at [index] and the row below it one superset.
  DayDraft supersetWithNext(int index) {
    if (index < 0 || index >= exercises.length - 1) return this;
    return updateExercise(index, (e) => e.withSuperset(true));
  }

  DayDraft leaveSuperset(int index) {
    if (index < 0 || index >= exercises.length) return this;
    return copyWith(exercises: exercises.withRowTakenOut(index));
  }

  List<ExerciseDraft> _marked(RowRun run) => [
    for (final (i, exercise) in exercises.indexed)
      run.contains(i) ? exercise.copyWith(reordered: true) : exercise,
  ];

  DayDraft updateExercise(
    int index,
    ExerciseDraft Function(ExerciseDraft exercise) change,
  ) {
    if (index < 0 || index >= exercises.length) return this;
    return copyWith(
      exercises: [...exercises]..[index] = change(exercises[index]),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'origin': origin,
    'reordered': reordered,
    'title': title,
    'description': description,
    'exercises': [for (final exercise in exercises) exercise.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is DayDraft &&
      id == other.id &&
      origin == other.origin &&
      // Names are saved trimmed.
      title.trim() == other.title.trim() &&
      description == other.description &&
      _listEquals(exercises, other.exercises);

  @override
  int get hashCode => Object.hash(
    id,
    origin,
    title.trim(),
    description,
    Object.hashAll(exercises),
  );
}

/// An editable copy of a saved split. Days and exercises remember where they
/// sat in the saved split ([DayDraft.origin], [ExerciseDraft.origin]), so the
/// draft can be compared with it change by change.
class SplitDraft {
  const SplitDraft({
    required this.splitId,
    required this.title,
    this.description = '',
    this.days = const [],
  });

  /// A row saved without sets plans one [fallback] set.
  factory SplitDraft.fromSplit(
    WorkoutSplit split, {
    SetTarget fallback = const SetTarget(8, 12),
  }) => SplitDraft(
    splitId: split.id,
    title: split.title,
    description: split.description,
    days: [
      for (final (i, day) in split.splitDays.indexed)
        DayDraft(
          id: day.id,
          origin: i,
          title: day.title,
          description: day.description,
          exercises: [
            for (final (j, item) in day.exercises.indexed)
              if (j < day.exercises.length - 1)
                ExerciseDraft.fromItem(item, origin: j, fallback: fallback)
              // Nothing follows the last row, so it links to nothing.
              else
                ExerciseDraft.fromItem(
                  item,
                  origin: j,
                  fallback: fallback,
                ).withSuperset(false),
          ],
        ),
    ],
  );

  factory SplitDraft.fromJson(Map<String, dynamic> json) => SplitDraft(
    splitId: json['splitId'] is int ? json['splitId'] as int : 0,
    title: json['title'] is String ? json['title'] as String : '',
    description: json['description'] is String
        ? json['description'] as String
        : '',
    days: json['days'] is List
        ? (json['days'] as List)
              .whereType<Map>()
              .map((d) => DayDraft.fromJson(Map<String, dynamic>.from(d)))
              .toList(growable: false)
        : const [],
  );

  final int splitId;
  final String title;
  final String description;
  final List<DayDraft> days;

  SplitDraft copyWith({
    String? title,
    String? description,
    List<DayDraft>? days,
  }) => SplitDraft(
    splitId: splitId,
    title: title ?? this.title,
    description: description ?? this.description,
    days: days ?? this.days,
  );

  /// Whether no day can be added.
  bool get isFull => days.length >= maxPlanDays;

  SplitDraft addDay(String title) => isFull
      ? this
      : copyWith(
          days: [
            ...days,
            DayDraft(title: title),
          ],
        );

  SplitDraft removeDay(int index) {
    if (index < 0 || index >= days.length) return this;
    return copyWith(days: [...days]..removeAt(index));
  }

  /// Puts back the day [base] holds at [origin], among the kept days that
  /// came before it in the saved split.
  SplitDraft restoreDay(SplitDraft base, int origin) {
    if (origin < 0 || origin >= base.days.length) return this;
    if (days.any((day) => day.origin == origin)) return this;
    if (isFull) return this;
    final at = days.where((d) => d.origin != null && d.origin! < origin).length;
    final index = _insertionIndex(days.map((d) => d.origin), at);
    return copyWith(days: [...days]..insert(index, base.days[origin]));
  }

  /// [newIndex] is the index after removing the moved day, which is marked
  /// [DayDraft.reordered].
  SplitDraft reorderDay(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= days.length) return this;
    final list = [...days];
    final moved = list.removeAt(oldIndex);
    final at = newIndex.clamp(0, list.length);
    if (at == oldIndex) return this;
    list.insert(at, moved.copyWith(reordered: true));
    return copyWith(days: list);
  }

  SplitDraft updateDay(int index, DayDraft Function(DayDraft day) change) {
    if (index < 0 || index >= days.length) return this;
    return copyWith(days: [...days]..[index] = change(days[index]));
  }

  /// Every set planned for [exerciseId] asking for [target] instead, warm-ups
  /// and instructions kept: its targets changed between reps and seconds.
  SplitDraft retargeted(int exerciseId, SetTarget target) => copyWith(
    days: [
      for (final day in days)
        day.copyWith(
          exercises: [
            for (final row in day.exercises)
              row.exerciseId != exerciseId
                  ? row
                  : row.copyWith(
                      sets: [
                        for (final set in row.sets)
                          target
                              .withWarmup(set.warmup)
                              .withInstructions(set.instructions),
                      ],
                    ),
          ],
        ),
    ],
  );

  /// Writes this draft's content into [split], keeping its id and order.
  void writeTo(WorkoutSplit split) {
    split
      ..title = title
      ..description = description
      ..splitDays = [
        for (final (i, day) in days.indexed)
          WorkoutSplitDay(
            id: day.id,
            // As the pages call it. A shared split whose day has no name is
            // refused by the app that gets it.
            title: day.title.trim().isEmpty ? 'Untitled day' : day.title.trim(),
            description: day.description,
            order: i,
            exercises: [
              for (final (j, exercise) in day.exercises.indexed)
                ExerciseItem(
                  exerciseId: exercise.exerciseId,
                  variantId: exercise.variantId,
                  pattern: exercise.pattern,
                  order: j,
                  restSeconds: exercise.restSeconds,
                  supersetWithNext:
                      exercise.supersetWithNext && j < day.exercises.length - 1,
                  sets: [
                    for (final (k, set) in exercise.sets.indexed)
                      set.toPlanned(k),
                  ],
                ),
            ],
          ),
      ];
  }

  Map<String, dynamic> toJson() => {
    'splitId': splitId,
    'title': title,
    'description': description,
    'days': [for (final day in days) day.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SplitDraft &&
      splitId == other.splitId &&
      title == other.title &&
      description == other.description &&
      _listEquals(days, other.days);

  @override
  int get hashCode =>
      Object.hash(splitId, title, description, Object.hashAll(days));
}

/// The list index right after the first [keptBefore] kept items (items with
/// a non-null origin).
int _insertionIndex(Iterable<int?> origins, int keptBefore) {
  var kept = 0;
  var index = 0;
  for (final origin in origins) {
    if (kept == keptBefore) break;
    if (origin != null) kept++;
    index++;
  }
  return index;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
