import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/domain/services/superset_order.dart';

/// What a workout started without a plan is called, from its start to History.
const freeWorkoutName = 'Free workout';

class ActiveSet {
  const ActiveSet({
    required this.exerciseId,
    required this.exerciseName,
    this.weight = 0,
    this.reps = 0,
    this.type = SetType.working,
    this.order = 0,
    this.rpe,
    this.loggedAt,
    this.restBeforeSeconds,
    this.note,
    this.machineId,
  });

  factory ActiveSet.fromJson(Map<String, dynamic> json) => ActiveSet(
    exerciseId: _intValue(json['exerciseId']),
    exerciseName: json['exerciseName'] is String
        ? json['exerciseName'] as String
        : '',
    weight: _doubleValue(json['weight']),
    reps: _doubleValue(json['reps']),
    type: SetType.values.asNameMap()[json['type']] ?? SetType.working,
    order: _intValue(json['order']),
    rpe: json['rpe'] is num ? (json['rpe'] as num).toDouble() : null,
    loggedAt: json['loggedAt'] is String
        ? DateTime.tryParse(json['loggedAt'] as String)?.toLocal()
        : null,
    restBeforeSeconds: json['restBeforeSeconds'] is int
        ? json['restBeforeSeconds'] as int
        : null,
    note: _noteFrom(json),
    machineId: json['machineId'] is int ? json['machineId'] as int : null,
  );

  /// The set with [seconds] as its [restBeforeSeconds], null included.
  ActiveSet withRest(int? seconds) => ActiveSet(
    exerciseId: exerciseId,
    exerciseName: exerciseName,
    weight: weight,
    reps: reps,
    type: type,
    order: order,
    rpe: rpe,
    loggedAt: loggedAt,
    restBeforeSeconds: seconds,
    note: note,
    machineId: machineId,
  );

  ActiveSet onMachine(int machineId) => ActiveSet(
    exerciseId: exerciseId,
    exerciseName: exerciseName,
    weight: weight,
    reps: reps,
    type: type,
    order: order,
    rpe: rpe,
    loggedAt: loggedAt,
    restBeforeSeconds: restBeforeSeconds,
    note: note,
    machineId: machineId,
  );

  /// The set as a saved workout keeps it.
  WorkoutSet toWorkoutSet() => WorkoutSet(
    exerciseId: exerciseId,
    weight: weight,
    reps: reps,
    type: type,
    order: order,
    rpe: rpe,
    loggedAt: loggedAt,
    restBeforeSeconds: restBeforeSeconds,
    note: note?.text,
    noteNextTime: note?.nextTime ?? false,
    machineId: machineId,
  );

  @override
  bool operator ==(Object other) =>
      other is ActiveSet &&
      exerciseId == other.exerciseId &&
      exerciseName == other.exerciseName &&
      weight == other.weight &&
      reps == other.reps &&
      type == other.type &&
      order == other.order &&
      rpe == other.rpe &&
      loggedAt == other.loggedAt &&
      restBeforeSeconds == other.restBeforeSeconds &&
      note == other.note &&
      machineId == other.machineId;

  @override
  int get hashCode => Object.hash(
    exerciseId,
    exerciseName,
    weight,
    reps,
    type,
    order,
    rpe,
    loggedAt,
    restBeforeSeconds,
    note,
    machineId,
  );
  final int exerciseId;
  final String exerciseName;
  final double weight;
  final double reps;
  final SetType type;
  final int order;

  /// How hard the set was, as RPE (0 to 10); null when not rated.
  final double? rpe;

  /// Saved with the set: see [WorkoutSet.loggedAt] and
  /// [WorkoutSet.restBeforeSeconds].
  final DateTime? loggedAt;
  final int? restBeforeSeconds;
  final SetNote? note;

  /// See [WorkoutSet.machineId].
  final int? machineId;

  bool get isWarmup => type == SetType.warmup;

  ActiveSet copyWith({
    double? weight,
    double? reps,
    SetType? type,
    int? order,
    Object? rpe = _unset,
    int? restBeforeSeconds,
    Object? note = _unset,
  }) => ActiveSet(
    exerciseId: exerciseId,
    exerciseName: exerciseName,
    weight: weight ?? this.weight,
    reps: reps ?? this.reps,
    type: type ?? this.type,
    order: order ?? this.order,
    rpe: identical(rpe, _unset) ? this.rpe : rpe as double?,
    loggedAt: loggedAt,
    restBeforeSeconds: restBeforeSeconds ?? this.restBeforeSeconds,
    note: identical(note, _unset) ? this.note : note as SetNote?,
    machineId: machineId,
  );

  static const _unset = Object();

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId,
    'exerciseName': exerciseName,
    'weight': weight,
    'reps': reps,
    'type': type.name,
    'order': order,
    'rpe': rpe,
    'loggedAt': loggedAt?.toUtc().toIso8601String(),
    'restBeforeSeconds': restBeforeSeconds,
    'machineId': ?machineId,
    ..._noteJson(note),
  };

  static int _intValue(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  static double _doubleValue(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
}

Map<String, dynamic> _noteJson(SetNote? note) => {
  if (note != null) ...{'note': note.text, 'noteNextTime': note.nextTime},
};

SetNote? _noteFrom(Map<dynamic, dynamic> json) {
  final text = json['note'];
  return text is String
      ? setNoteOf(text, nextTime: json['noteNextTime'] == true)
      : null;
}

/// What was typed in a set row and not logged yet, [place] being the row's
/// among the exercise's: the weight in kilograms, the reps (seconds held when
/// timed), the rating, the note, and the kind it was switched to where no plan says it.
typedef TypedSet = ({
  int place,
  double? weight,
  double? reps,
  double? rpe,
  SetNote? note,
  bool? warmup,
});

/// One exercise of the running workout, fixed by the plan or chosen for a
/// movement ([pattern]). Until a movement's exercise is chosen the row
/// [isOpen]: [exerciseId] is then a stand-in below zero, unique in the plan,
/// and [name] the movement's.
class PlanExercise implements SupersetRow<PlanExercise> {
  const PlanExercise({
    required this.exerciseId,
    required this.name,
    this.order = 0,
    this.sets = const [],
    this.restSeconds,
    this.supersetWithNext = false,
    this.pattern,
    this.swappedFrom,
    this.swappedSets,
    this.lastOrder,
    this.typed = const [],
    this.variantId,
    this.machineId,
  });

  /// The row at [order] of a plan, whose exercise is still to be chosen.
  PlanExercise.open(
    MovementPattern this.pattern, {
    required this.order,
    this.sets = const [],
    this.restSeconds,
    this.supersetWithNext = false,
  }) : exerciseId = -(order + 1),
       name = pattern.label,
       swappedFrom = null,
       swappedSets = null,
       lastOrder = null,
       typed = const [],
       variantId = null,
       machineId = null;

  factory PlanExercise.fromJson(Map<String, dynamic> json) {
    // Bind to a local first: type promotion lets `.whereType().map()` dispatch
    // statically (a dynamic receiver would erase the type argument and yield
    // a List<dynamic> that fails the parameter check).
    final rawSets = json['sets'];
    return PlanExercise(
      exerciseId: _intValue(json['exerciseId']),
      name: json['name'] is String ? json['name'] as String : '',
      order: _intValue(json['order']),
      // `sets` is newer than the v1 hydration payload; older snapshots without
      // it restore with no plan (the form simply stays empty).
      sets: rawSets is List
          ? rawSets
                .whereType<Map>()
                .map(_plannedSetFromJson)
                .toList(growable: false)
          : const [],
      restSeconds: _intValueOrNull(json['restSeconds']),
      supersetWithNext: json['supersetWithNext'] == true,
      pattern: MovementPattern.values.asNameMap()[json['pattern']],
      swappedFrom: _swappedFrom(json['swappedFrom']),
      swappedSets: switch (json['swappedSets']) {
        final List<dynamic> sets =>
          sets
              .whereType<Map>()
              .map(_plannedSetFromJson)
              .toList(growable: false),
        _ => null,
      },
      lastOrder: switch (json['lastOrder']) {
        final List<dynamic> order => order.whereType<int>().toList(
          growable: false,
        ),
        _ => null,
      },
      typed: switch (json['typed']) {
        final List<dynamic> typed => [
          for (final set in typed.whereType<Map<dynamic, dynamic>>())
            (
              place: _intValue(set['place']),
              weight: _doubleOrNull(set['weight']),
              reps: _doubleOrNull(set['reps']),
              rpe: _doubleOrNull(set['rpe']),
              note: _noteFrom(set),
              warmup: set['warmup'] is bool ? set['warmup'] as bool : null,
            ),
        ],
        _ => const [],
      },
      variantId: _intValueOrNull(json['variantId']),
      machineId: _intValueOrNull(json['machineId']),
    );
  }

  static Map<String, dynamic> _plannedSetJson(PlannedSet set) => {
    'order': set.order,
    'minReps': set.minReps,
    'maxReps': set.maxReps,
    'warmup': set.isWarmup,
    'instructions': set.instructions,
  };

  static double? _doubleOrNull(Object? value) =>
      value is num ? value.toDouble() : null;

  static ({int id, String name})? _swappedFrom(Object? json) {
    if (json is! Map) return null;
    final (id, name) = (json['id'], json['name']);
    return id is int && name is String ? (id: id, name: name) : null;
  }

  static PlannedSet _plannedSetFromJson(Map<dynamic, dynamic> json) =>
      PlannedSet(
        order: _intValue(json['order']),
        minReps: _intValue(json['minReps']),
        maxReps: _intValueOrNull(json['maxReps']),
        isWarmup: json['warmup'] == true,
        instructions: json['instructions'] is String
            ? json['instructions'] as String
            : null,
      );

  static int _intValue(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  static int? _intValueOrNull(Object? value) => value is num
      ? value.toInt()
      : value is String
      ? int.tryParse(value)
      : null;

  @override
  bool operator ==(Object other) =>
      other is PlanExercise &&
      exerciseId == other.exerciseId &&
      name == other.name &&
      order == other.order &&
      restSeconds == other.restSeconds &&
      supersetWithNext == other.supersetWithNext &&
      pattern == other.pattern &&
      swappedFrom == other.swappedFrom &&
      (swappedSets == null) == (other.swappedSets == null) &&
      _listEquals(swappedSets ?? const [], other.swappedSets ?? const []) &&
      (lastOrder == null) == (other.lastOrder == null) &&
      WorkoutState._listEquals(
        lastOrder ?? const <int>[],
        other.lastOrder ?? const <int>[],
      ) &&
      WorkoutState._listEquals(typed, other.typed) &&
      variantId == other.variantId &&
      machineId == other.machineId &&
      _listEquals(sets, other.sets);

  @override
  int get hashCode => Object.hash(
    exerciseId,
    name,
    order,
    restSeconds,
    supersetWithNext,
    pattern,
    swappedFrom,
    Object.hashAll(lastOrder ?? const <int>[]),
    Object.hashAll(typed),
    variantId,
    machineId,
    Object.hashAll(sets),
  );
  final int exerciseId;
  final String name;
  final int order;
  final List<PlannedSet> sets;

  /// The rest its split day plans after each set; null for the default.
  final int? restSeconds;

  @override
  final bool supersetWithNext;

  /// The movement the split day plans here; null for a fixed exercise.
  final MovementPattern? pattern;

  /// The exercise planned here that this one was swapped in for, for this
  /// workout only; null when nothing was swapped.
  final ({int id, String name})? swappedFrom;

  /// The sets planned before a swap to an exercise of the other kind (timed or
  /// counted) replaced them; a swap back to their kind brings them back.
  final List<PlannedSet>? swappedSets;

  /// Once the set rows were changed during the workout (one added, removed,
  /// moved or switched to a warm-up): the places of last time's sets, in the
  /// order the rows now stand beside them. [sets] then lists every row. Null
  /// while the rows are as planned.
  final List<int>? lastOrder;

  /// What was typed in its rows and waits for Log.
  final List<TypedSet> typed;

  /// The variant its split day asks for, of the exercise planned here, also
  /// while another one is swapped in; null for any.
  final int? variantId;

  /// The machine picked for the next sets, among the exercise's own at this
  /// gym; null for the one it was last done on there.
  final int? machineId;

  /// The variant to do this exercise on, as planned; null for any.
  int? get plannedVariant => swappedFrom == null ? variantId : null;

  /// Last time's sets in the order this exercise's rows stand beside them.
  PreviousPerformance? lastTime(PreviousPerformance? previous) {
    final order = lastOrder;
    return order == null ? previous : previous?.inOrder(order);
  }

  /// Rows ahead of the first planned one (see [leadingWarmupRows]).
  int leadOver(PreviousPerformance? previous) =>
      lastOrder == null ? leadingWarmupRows(sets, previous) : 0;

  /// A movement whose exercise is not chosen yet.
  bool get isOpen => exerciseId < 0;

  /// The same exercise at another place in the plan.
  PlanExercise withOrder(int order) => PlanExercise(
    exerciseId: exerciseId,
    name: name,
    order: order,
    sets: sets,
    restSeconds: restSeconds,
    supersetWithNext: supersetWithNext,
    pattern: pattern,
    swappedFrom: swappedFrom,
    lastOrder: lastOrder,
    swappedSets: swappedSets,
    typed: typed,
    variantId: variantId,
    machineId: machineId,
  );

  @override
  PlanExercise withSuperset(bool withNext) => withNext == supersetWithNext
      ? this
      : PlanExercise(
          exerciseId: exerciseId,
          name: name,
          order: order,
          sets: sets,
          restSeconds: restSeconds,
          supersetWithNext: withNext,
          pattern: pattern,
          swappedFrom: swappedFrom,
          lastOrder: lastOrder,
          swappedSets: swappedSets,
          typed: typed,
          variantId: variantId,
          machineId: machineId,
        );

  /// The same plan done with another exercise, remembering the one it was
  /// made for; that one again undoes the swap.
  PlanExercise swappedWith(int exerciseId, String name) {
    final from = swappedFrom ?? (id: this.exerciseId, name: this.name);
    return PlanExercise(
      exerciseId: exerciseId,
      name: name,
      order: order,
      sets: sets,
      restSeconds: restSeconds,
      supersetWithNext: supersetWithNext,
      swappedFrom: from.id == exerciseId ? null : from,
      variantId: variantId,
    );
  }

  /// The same row planning [sets], beside last time's in [lastOrder].
  PlanExercise withSets(List<PlannedSet> sets, List<int>? lastOrder) =>
      PlanExercise(
        exerciseId: exerciseId,
        name: name,
        order: order,
        sets: sets,
        restSeconds: restSeconds,
        supersetWithNext: supersetWithNext,
        pattern: pattern,
        swappedFrom: swappedFrom,
        lastOrder: lastOrder,
        swappedSets: swappedSets,
        typed: typed,
        variantId: variantId,
        machineId: machineId,
      );

  /// The same row with [typed] waiting for Log.
  PlanExercise withTyped(List<TypedSet> typed) => PlanExercise(
    exerciseId: exerciseId,
    name: name,
    order: order,
    sets: sets,
    restSeconds: restSeconds,
    supersetWithNext: supersetWithNext,
    pattern: pattern,
    swappedFrom: swappedFrom,
    lastOrder: lastOrder,
    swappedSets: swappedSets,
    typed: typed,
    variantId: variantId,
    machineId: machineId,
  );

  /// The same row, its next sets done on [machineId].
  PlanExercise onMachine(int? machineId) => PlanExercise(
    exerciseId: exerciseId,
    name: name,
    order: order,
    sets: sets,
    restSeconds: restSeconds,
    supersetWithNext: supersetWithNext,
    pattern: pattern,
    swappedFrom: swappedFrom,
    lastOrder: lastOrder,
    typed: typed,
    variantId: variantId,
    machineId: machineId,
  );

  /// The same row planning [sets] and keeping [swappedSets].
  PlanExercise planning(List<PlannedSet> sets, List<PlannedSet>? swappedSets) =>
      PlanExercise(
        exerciseId: exerciseId,
        name: name,
        order: order,
        sets: sets,
        restSeconds: restSeconds,
        supersetWithNext: supersetWithNext,
        pattern: pattern,
        swappedFrom: swappedFrom,
        swappedSets: swappedSets,
        lastOrder: lastOrder,
        typed: typed,
        variantId: variantId,
      );

  /// The same row with its exercises named as in [names], by id.
  PlanExercise renamed(Map<int, String> names) {
    final from = swappedFrom;
    return PlanExercise(
      exerciseId: exerciseId,
      name: names[exerciseId] ?? name,
      order: order,
      sets: sets,
      restSeconds: restSeconds,
      supersetWithNext: supersetWithNext,
      pattern: pattern,
      swappedFrom: from == null
          ? null
          : (id: from.id, name: names[from.id] ?? from.name),
      lastOrder: lastOrder,
      swappedSets: swappedSets,
      typed: typed,
      variantId: variantId,
      machineId: machineId,
    );
  }

  /// The same movement done with another exercise.
  PlanExercise withExercise(int exerciseId, String name) => PlanExercise(
    exerciseId: exerciseId,
    name: name,
    order: order,
    sets: sets,
    restSeconds: restSeconds,
    supersetWithNext: supersetWithNext,
    pattern: pattern,
  );

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId,
    'name': name,
    'order': order,
    'sets': [for (final set in sets) _plannedSetJson(set)],
    'restSeconds': restSeconds,
    if (supersetWithNext) 'supersetWithNext': true,
    'pattern': pattern?.name,
    if (swappedFrom case final from?)
      'swappedFrom': {'id': from.id, 'name': from.name},
    if (swappedSets case final kept?)
      'swappedSets': [for (final set in kept) _plannedSetJson(set)],
    'lastOrder': ?lastOrder,
    'variantId': ?variantId,
    'machineId': ?machineId,
    if (typed.isNotEmpty)
      'typed': [
        for (final set in typed)
          {
            'place': set.place,
            'weight': set.weight,
            'reps': set.reps,
            'rpe': set.rpe,
            ..._noteJson(set.note),
            'warmup': set.warmup,
          },
      ],
  };
}

bool _listEquals(List<PlannedSet> a, List<PlannedSet> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].minReps != b[i].minReps ||
        a[i].maxReps != b[i].maxReps ||
        a[i].isWarmup != b[i].isWarmup ||
        a[i].instructions != b[i].instructions) {
      return false;
    }
  }
  return true;
}

Map<int, List<ActiveSet>> _groupSets(List<ActiveSet> sets) {
  final grouped = <int, List<ActiveSet>>{};
  for (final set in sets) {
    (grouped[set.exerciseId] ??= <ActiveSet>[]).add(set);
  }
  return grouped;
}

List<PlanExercise> _parsePlan(Object? raw) => raw is List
    ? raw
          .whereType<Map>()
          .map((entry) {
            try {
              return PlanExercise.fromJson(Map<String, dynamic>.from(entry));
            } catch (_) {
              return null;
            }
          })
          .whereType<PlanExercise>()
          .toList(growable: false)
    : const [];

List<ActiveSet> _parseSets(Object? raw) => raw is List
    ? raw
          .whereType<Map>()
          .map((entry) {
            try {
              return ActiveSet.fromJson(Map<String, dynamic>.from(entry));
            } catch (_) {
              return null;
            }
          })
          .whereType<ActiveSet>()
          .toList(growable: false)
    : const [];

DateTime? _timeValue(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

final _setsByExerciseCache = Expando<Map<int, List<ActiveSet>>>();

class WorkoutSnapshot {
  const WorkoutSnapshot({
    required this.startTime,
    this.gymId,
    this.gymName,
    this.title,
    this.planTitle,
    this.splitTitle,
    this.splitId,
    this.splitDayId,
    this.plan = const [],
    this.sets = const [],
    this.hold,
    this.lastSetAt,
    this.restSeconds,
    this.sessionId,
    this.endTime,
    this.restoredAt,
  });

  factory WorkoutSnapshot.fromState(WorkoutState state) => WorkoutSnapshot(
    startTime: state.startTime ?? DateTime.now(),
    gymId: state.gymId,
    gymName: state.gymName,
    title: state.title,
    planTitle: state.planTitle,
    splitTitle: state.splitTitle,
    splitId: state.splitId,
    splitDayId: state.splitDayId,
    plan: state.plan,
    sets: state.sets,
    hold: state.hold,
    lastSetAt: state.lastSetAt,
    restSeconds: state.restSeconds,
    sessionId: state.sessionId,
    endTime: state.endTime,
    restoredAt: state.restoredAt,
  );

  factory WorkoutSnapshot.fromJson(Map<String, dynamic> json) {
    return WorkoutSnapshot(
      startTime: json['startTime'] is String
          ? (DateTime.tryParse(json['startTime'] as String)?.toLocal() ??
                DateTime.now())
          : DateTime.now(),
      gymId: WorkoutState._nullableInt(json['gymId']),
      gymName: json['gymName'] is String ? json['gymName'] as String : null,
      title: json['title'] is String ? json['title'] as String : null,
      planTitle: json['planTitle'] is String
          ? json['planTitle'] as String
          : null,
      splitTitle: json['splitTitle'] is String
          ? json['splitTitle'] as String
          : null,
      splitId: WorkoutState._nullableInt(json['splitId']),
      splitDayId: WorkoutState._nullableInt(json['splitDayId']),
      plan: _parsePlan(json['plan']),
      sets: _parseSets(json['sets']),
      hold: ActiveHold.tryFromJson(json['hold']),
      lastSetAt: json['lastSetAt'] is String
          ? DateTime.tryParse(json['lastSetAt'] as String)?.toLocal()
          : null,
      restSeconds: WorkoutState._nullableInt(json['restSeconds']),
      sessionId: WorkoutState._nullableInt(json['sessionId']),
      endTime: _timeValue(json['endTime']),
      restoredAt: _timeValue(json['restoredAt']),
    );
  }

  final DateTime startTime;

  /// As in [WorkoutState]; in the last saved workout, the end it was saved
  /// with.
  final DateTime? endTime;
  final DateTime? restoredAt;

  final int? gymId;
  final String? gymName;

  /// The name given to it in History; null for its usual one.
  final String? title;
  final String? planTitle;
  final String? splitTitle;
  final int? splitId;
  final int? splitDayId;
  final List<PlanExercise> plan;
  final List<ActiveSet> sets;

  /// The clocks that ran in it: the hold, and the rest after its last set.
  final ActiveHold? hold;
  final DateTime? lastSetAt;
  final int? restSeconds;

  /// The saved session it is a restored copy of; null before its first save.
  final int? sessionId;

  /// It as left at [now] by a save or a discard: a running hold stops there,
  /// so it never counts the time away.
  WorkoutSnapshot leftAt(DateTime now) => switch (hold) {
    final running? when running.isRunning => _with(
      plan: plan,
      hold: _stopped(running, now),
    ),
    _ => this,
  };

  bool uses(int exerciseId) =>
      plan.any(
        (row) =>
            row.exerciseId == exerciseId || row.swappedFrom?.id == exerciseId,
      ) ||
      sets.any((set) => set.exerciseId == exerciseId);

  /// What it is called where it shows on its own.
  String get name => title ?? planTitle ?? freeWorkoutName;

  /// What it is saved to History as.
  String get sessionTitle =>
      title ??
      switch ((planTitle, splitTitle)) {
        (null, _) => name,
        (final plan?, null) => plan,
        (final plan?, final split?) => '$split · $plan',
      };

  /// The same workout following [plan], with [hold].
  WorkoutSnapshot withPlan(List<PlanExercise> plan, ActiveHold? hold) =>
      _with(plan: plan, hold: hold);

  /// The same workout without what was typed and never logged.
  WorkoutSnapshot withoutTyped() => _with(
    plan: [for (final row in plan) row.withTyped(const [])],
    hold: hold,
  );

  /// This workout as [session], its saved copy, reads now that History may
  /// have changed it. Sets still to do stay to do; an exercise added there
  /// joins the plan. [names] titles the session's exercises by id.
  WorkoutSnapshot editedAs(
    WorkoutSession session, {
    required Map<int, String> names,
    required String? gymName,
  }) {
    final known = {
      for (final set in this.sets) set.exerciseId: set.exerciseName,
      for (final row in plan) row.exerciseId: row.name,
      ...names,
    };
    final saved = [...session.sets]..sort((a, b) => a.order.compareTo(b.order));
    final sets = [
      for (final (i, set) in saved.indexed)
        ActiveSet(
          exerciseId: set.exerciseId,
          exerciseName: known[set.exerciseId] ?? unknownExerciseName,
          weight: set.weight,
          reps: set.reps,
          type: set.type,
          order: i,
          rpe: set.rpe,
          loggedAt: set.loggedAt,
          restBeforeSeconds: set.restBeforeSeconds,
          note: set.setNote,
          machineId: set.machineId,
        ),
    ];
    final before = _groupSets(this.sets);
    final now = _groupSets(sets);
    final planned = {for (final row in plan) row.exerciseId};
    final rows = [
      for (final row in plan)
        _planAfter(
          row,
          before[row.exerciseId] ?? const [],
          now[row.exerciseId] ?? const [],
        ),
      for (final id in now.keys)
        if (!planned.contains(id))
          PlanExercise(exerciseId: id, name: now[id]!.first.exerciseName),
    ];
    // The rest runs from the last set: not once History changed which that is.
    final rests =
        sets.lastOrNull?.loggedAt == this.sets.lastOrNull?.loggedAt &&
        sets.length == this.sets.length;
    return WorkoutSnapshot(
      startTime: session.startTime,
      gymId: session.gymId,
      gymName: gymName,
      title: session.title == sessionTitle ? title : session.title,
      planTitle: planTitle,
      splitTitle: splitTitle,
      splitId: splitId,
      splitDayId: splitDayId,
      plan: [for (final (i, row) in rows.indexed) row.withOrder(i)],
      sets: sets,
      hold: rows.any((row) => row.exerciseId == hold?.exerciseId) ? hold : null,
      lastSetAt: rests ? lastSetAt : null,
      restSeconds: rests ? restSeconds : null,
      sessionId: session.id,
      endTime: session.endTime,
      restoredAt: restoredAt,
    );
  }

  /// [row] planning the sets logged [now] and those it still had open after
  /// [before], so its count follows sets added, deleted or switched to a
  /// warm-up since.
  static PlanExercise _planAfter(
    PlanExercise row,
    List<ActiveSet> before,
    List<ActiveSet> now,
  ) {
    final changed =
        before.length != now.length ||
        before.indexed.any((set) => set.$2.isWarmup != now[set.$1].isWarmup);
    if (row.sets.isEmpty || !changed) return row;
    final open = [...row.sets];
    final done = <PlannedSet>[];
    for (final set in before) {
      final at = open.indexWhere((planned) => planned.isWarmup == set.isWarmup);
      if (at >= 0) done.add(open.removeAt(at));
    }
    // A set added in History is one that was still open.
    for (final set in now.skip(before.length)) {
      final at = open.indexWhere((planned) => planned.isWarmup == set.isWarmup);
      if (at >= 0) done.add(open.removeAt(at));
    }
    final rows = [
      for (final (i, set) in now.indexed)
        (i < done.length ? done[i] : row.sets.last, set.isWarmup),
      for (final set in open) (set, set.isWarmup),
    ];
    return row.withSets([
      for (final (i, (like, warmup)) in rows.indexed)
        PlannedSet(
          order: i,
          minReps: like.minReps,
          maxReps: like.maxReps,
          isWarmup: warmup,
          // A set beyond the planned ones takes the last one's reps only.
          instructions: i < done.length || i >= now.length
              ? like.instructions
              : null,
        ),
    ], row.lastOrder ?? List.generate(rows.length, (i) => i));
  }

  WorkoutSnapshot _with({
    required List<PlanExercise> plan,
    required ActiveHold? hold,
  }) => WorkoutSnapshot(
    startTime: startTime,
    gymId: gymId,
    gymName: gymName,
    title: title,
    planTitle: planTitle,
    splitTitle: splitTitle,
    splitId: splitId,
    splitDayId: splitDayId,
    plan: plan,
    sets: sets,
    hold: hold,
    lastSetAt: lastSetAt,
    restSeconds: restSeconds,
    sessionId: sessionId,
    endTime: endTime,
    restoredAt: restoredAt,
  );

  Map<String, dynamic> toJson() => {
    'startTime': startTime.toUtc().toIso8601String(),
    'gymId': gymId,
    'gymName': gymName,
    'title': title,
    'planTitle': planTitle,
    'splitTitle': splitTitle,
    'splitId': splitId,
    'splitDayId': splitDayId,
    'plan': plan.map((e) => e.toJson()).toList(),
    'sets': sets.map((s) => s.toJson()).toList(),
    'hold': hold?.toJson(),
    'lastSetAt': lastSetAt?.toUtc().toIso8601String(),
    'restSeconds': restSeconds,
    'sessionId': sessionId,
    'endTime': endTime?.toUtc().toIso8601String(),
    'restoredAt': restoredAt?.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is WorkoutSnapshot &&
      startTime == other.startTime &&
      gymId == other.gymId &&
      gymName == other.gymName &&
      title == other.title &&
      planTitle == other.planTitle &&
      splitTitle == other.splitTitle &&
      splitId == other.splitId &&
      splitDayId == other.splitDayId &&
      hold == other.hold &&
      lastSetAt == other.lastSetAt &&
      restSeconds == other.restSeconds &&
      sessionId == other.sessionId &&
      endTime == other.endTime &&
      restoredAt == other.restoredAt &&
      WorkoutState._listEquals(plan, other.plan) &&
      WorkoutState._listEquals(sets, other.sets);

  @override
  int get hashCode => Object.hash(
    startTime,
    gymId,
    gymName,
    title,
    planTitle,
    splitTitle,
    splitId,
    splitDayId,
    hold,
    lastSetAt,
    Object.hash(restSeconds, sessionId, endTime, restoredAt),
    Object.hashAll(plan),
    Object.hashAll(sets),
  );
}

/// [hold], running, as stopped at [now]; null while it still counted down.
ActiveHold? _stopped(ActiveHold hold, DateTime now) {
  final reading = hold.readAt(now);
  return reading.isCountingDown
      ? null
      : hold.stoppedAt(reading.seconds.clamp(1, maximumHoldSeconds.toInt()));
}

/// What Restore from History came to.
enum RestoreResult { restored, workoutRunning, failed }

/// A logged set taken out of the running workout, and what
/// [WorkoutCubit.restoreSet] needs to put it back.
class RemovedSet {
  const RemovedSet._({
    required this.set,
    required this.workoutStart,
    required this.earlier,
    required this.latestAt,
    required this.wasLatest,
    required this.lastSetAt,
    required this.restSeconds,
    required this.next,
    required this.place,
    required this.openPlace,
    required this.planBefore,
    required this.planAfter,
  });

  final ActiveSet set;
  final DateTime? workoutStart;

  /// When the sets before it were logged, which tells them from later ones
  /// once orders have shifted.
  final Set<DateTime?> earlier;

  /// When the workout's latest set was logged.
  final DateTime? latestAt;

  /// It was the workout's latest set, with the rest clock counting from it.
  final bool wasLatest;
  final DateTime? lastSetAt;
  final int? restSeconds;

  /// The set logged after it, as it was.
  final ActiveSet? next;

  /// Its place among its exercise's logged sets, and the one its planned set
  /// moved to: the first of those still to do.
  final int place;
  final int openPlace;

  /// Its exercise's row in the plan with the set logged, and without it.
  final PlanExercise? planBefore;
  final PlanExercise? planAfter;

  /// [row] with the planned set back at [place], other changes made to it
  /// since kept.
  PlanExercise _planned(PlanExercise row) {
    final before = planBefore;
    final after = planAfter;
    if (before == null || after == null) return row;
    if (_listEquals(row.sets, after.sets) &&
        (row.lastOrder == null) == (after.lastOrder == null) &&
        WorkoutState._listEquals(
          row.lastOrder ?? const <int>[],
          after.lastOrder ?? const <int>[],
        )) {
      return row.withSets(before.sets, before.lastOrder);
    }
    final sets = [...row.sets];
    if (after.sets.elementAtOrNull(openPlace) case final planned?) {
      final at = sets.indexWhere(
        (set) => _listEquals([set], [planned]),
        math.min(openPlace, sets.length),
      );
      // Deleted or changed since: it needs a planned set of its own.
      final back = at < 0 ? planned : sets.removeAt(at);
      sets.insert(math.min(place, sets.length), back);
    }
    final last = [...?row.lastOrder];
    if (after.lastOrder?.elementAtOrNull(openPlace) case final lastTime?) {
      last
        ..remove(lastTime)
        ..insert(math.min(place, last.length), lastTime);
    }
    return row.withSets([
      for (final (i, set) in sets.indexed)
        PlannedSet(
          order: i,
          minReps: set.minReps,
          maxReps: set.maxReps,
          isWarmup: set.isWarmup,
          instructions: set.instructions,
        ),
    ], row.lastOrder == null ? null : last);
  }
}

/// A workout ended with nothing logged, as it was.
typedef EndedEmpty = WorkoutSnapshot;

class WorkoutState {
  WorkoutState({
    required this.isInProgress,
    this.startTime,
    this.gymId,
    this.gymName,
    this.title,
    this.planTitle,
    this.splitTitle,
    this.splitId,
    this.splitDayId,
    this.nextGymId,
    this.lastSetAt,
    this.restSeconds,
    this.hold,
    this.sessionId,
    this.endTime,
    this.restoredAt,
    this.saveError,
    this.savedSnapshot,
    this.savedSessionId,
    this.savedAt,
    this.discardedSnapshot,
    this.discardedAt,
    this.endedEmpty,
    List<PlanExercise> plan = const [],
    List<ActiveSet> sets = const [],
  }) : _plan = List.unmodifiable(plan),
       _sets = List.unmodifiable(sets);

  factory WorkoutState.fromJson(Map<String, dynamic> json) {
    // Hydrated-state schema versioning.
    // v1 = the original shape; v2 adds the restorable last-saved snapshot;
    // v3 adds the split link, the split title, set ratings (`rpe`) and
    // planned warm-ups (`warmup`); v4 adds the gym picked for the next
    // workout and when the last set was logged; v5 adds the rest the last
    // set's exercise plans; v6 adds the plan's movements (`pattern`);
    // v7 adds what an exercise was swapped in for (`swappedFrom`); v8 adds
    // the hold of a timed set that runs or waits to be logged; v9 adds when
    // each set was logged and the rest before it; v10 adds each set's note;
    // v11 adds a planned set's `instructions`; v12 adds supersets
    // (`supersetWithNext`). v3's `lastGymId` (the last
    // gym used, which the next workout started at) is dropped: workouts
    // start at the home gym.
    // Payloads written before versioning have no 'v' key and read as v1.
    // Unknown future versions fall back to a clean idle state instead of
    // crashing.
    switch (_nullableInt(json['v']) ?? 1) {
      case 1:
        return _fromV1(json);
      case 2:
        return _fromV2(json);
      case 3:
        return _fromV3(json);
      case 4:
        return _fromV4(json);
      case 5:
      case 6:
      case 7:
        return _fromV5(json);
      case 8:
      case 9:
      case 10:
      case 11:
      case 12:
        return _fromV8(json);
      default:
        return WorkoutState.initial();
    }
  }

  static WorkoutState _fromV2(Map<String, dynamic> json) {
    final rawSaved = json['saved'];
    return _fromV1(json).copyWith(
      savedSnapshot: rawSaved is Map
          ? WorkoutSnapshot.fromJson(Map<String, dynamic>.from(rawSaved))
          : null,
      savedSessionId: _nullableInt(json['savedSessionId']),
      savedAt: json['savedAt'] is String
          ? DateTime.tryParse(json['savedAt'] as String)?.toLocal()
          : null,
    );
  }

  static WorkoutState _fromV3(Map<String, dynamic> json) =>
      _fromV2(json).copyWith(
        splitTitle: json['splitTitle'] is String
            ? json['splitTitle'] as String
            : null,
        splitId: _nullableInt(json['splitId']),
        splitDayId: _nullableInt(json['splitDayId']),
      );

  static WorkoutState _fromV4(Map<String, dynamic> json) =>
      _fromV3(json).copyWith(
        nextGymId: _nullableInt(json['nextGymId']),
        lastSetAt: json['lastSetAt'] is String
            ? DateTime.tryParse(json['lastSetAt'] as String)?.toLocal()
            : null,
      );

  static WorkoutState _fromV5(Map<String, dynamic> json) =>
      _fromV4(json).copyWith(restSeconds: _nullableInt(json['restSeconds']));

  static WorkoutState _fromV8(Map<String, dynamic> json) =>
      _fromV5(json).copyWith(
        hold: ActiveHold.tryFromJson(json['hold']),
        sessionId: _nullableInt(json['sessionId']),
        endTime: _timeValue(json['endTime']),
        restoredAt: _timeValue(json['restoredAt']),
      );

  static WorkoutState _fromV1(Map<String, dynamic> json) {
    return WorkoutState(
      isInProgress: json['isInProgress'] is bool
          ? json['isInProgress'] as bool
          : false,
      startTime: json['startTime'] is String
          ? DateTime.tryParse(json['startTime'] as String)?.toLocal()
          : null,
      gymId: _nullableInt(json['gymId']),
      gymName: json['gymName'] is String ? json['gymName'] as String : null,
      title: json['title'] is String ? json['title'] as String : null,
      planTitle: json['planTitle'] is String
          ? json['planTitle'] as String
          : null,
      plan: _parsePlan(json['plan']),
      sets: _parseSets(json['sets']),
    );
  }

  static int? _nullableInt(Object? value) => value is num
      ? value.toInt()
      : value is String
      ? int.tryParse(value)
      : null;

  final List<PlanExercise> _plan;
  final List<ActiveSet> _sets;

  List<PlanExercise> get plan => _plan;

  List<ActiveSet> get sets => _sets;

  final bool isInProgress;
  final DateTime? startTime;

  final int? gymId;
  final String? gymName;

  /// The name a restored workout was given in History; null for its usual
  /// one.
  final String? title;

  final String? planTitle;

  /// What the running workout is called.
  String get name => title ?? planTitle ?? freeWorkoutName;

  /// Title of the split a plan workout came from; [planTitle] holds the day.
  final String? splitTitle;

  /// The split and day (by id) a plan workout was started from.
  final int? splitId;
  final int? splitDayId;

  /// The gym picked for the next workout; null starts it at the home gym.
  /// Starting a workout uses the pick up, so the one after is at home again.
  final int? nextGymId;

  /// When the running workout's last set was logged: the rest clock counts
  /// from here.
  final DateTime? lastSetAt;

  /// The rest the exercise of the last logged set plans in its split day;
  /// null for the default rest.
  final int? restSeconds;

  /// The timed set being held, or stopped and not logged yet.
  final ActiveHold? hold;

  /// The stored session the running workout is a copy of, when it is one:
  /// saving writes over it, so there is never a second one.
  final int? sessionId;

  /// When the running workout had ended before it was restored; null when
  /// that is not known.
  final DateTime? endTime;

  /// When the running workout, once finished, was restored; null for one that
  /// never finished.
  final DateTime? restoredAt;

  /// Whether saving keeps [endTime]: the workout was restored and no set has
  /// been logged since. A set taken back by Undo was logged before.
  bool get keepsEndTime {
    final restored = restoredAt;
    return restored != null &&
        !sets.any((set) => set.loggedAt?.isAfter(restored) ?? false);
  }

  /// The end a save at [now] would store.
  DateTime? endTimeAt(DateTime now) => keepsEndTime ? endTime : now;

  /// Set when the final Isar write in [WorkoutCubit.endWorkout] failed, or the
  /// running workout could not be kept ([WorkoutCubit.notKept]). Purely
  /// transient UI feedback - deliberately excluded from hydration JSON, so a
  /// restarted app never boots into a stale error banner.
  final String? saveError;

  final WorkoutSnapshot? savedSnapshot;
  final int? savedSessionId;

  final DateTime? savedAt;

  /// Snapshot of the last discarded workout and when it was discarded. Purely
  /// in-memory - like web sessionStorage, deliberately excluded from hydration
  /// JSON so it never survives an app restart. Restorable only within
  /// [discardRestoreWindow] of [discardedAt].
  final WorkoutSnapshot? discardedSnapshot;
  final DateTime? discardedAt;

  /// The last workout when it ended with nothing logged: the Workout tab
  /// offers to undo that for a moment. In memory only, and apart from
  /// [discardedSnapshot], so it never costs a discarded workout its sets.
  final EndedEmpty? endedEmpty;

  static const Duration discardRestoreWindow = Duration(minutes: 15);

  /// Whether History can restore the last saved workout, at any age.
  bool canRestoreSaved({DateTime? now}) =>
      !isInProgress && savedSnapshot != null;

  bool canRestoreDiscarded({DateTime? now}) {
    if (isInProgress || discardedSnapshot == null || discardedAt == null) {
      return false;
    }
    final at = now ?? DateTime.now();
    return at.difference(discardedAt!) < discardRestoreWindow;
  }

  /// Lazily groups the active sets for the presentation layer.
  ///
  /// The grouping is cached per immutable state instance, so rendering a plan
  /// does not repeatedly scan all sets once per exercise card. This is derived
  /// state only; it is intentionally not included in hydration serialization.
  Map<int, List<ActiveSet>> get setsByExercise =>
      _setsByExerciseCache[this] ??= UnmodifiableMapView(
        _groupSets(sets)
            .map((key, value) => MapEntry(key, List.unmodifiable(value))),
      );

  @override
  bool operator ==(Object other) =>
      other is WorkoutState &&
      isInProgress == other.isInProgress &&
      startTime == other.startTime &&
      gymId == other.gymId &&
      gymName == other.gymName &&
      title == other.title &&
      planTitle == other.planTitle &&
      splitTitle == other.splitTitle &&
      splitId == other.splitId &&
      splitDayId == other.splitDayId &&
      nextGymId == other.nextGymId &&
      lastSetAt == other.lastSetAt &&
      restSeconds == other.restSeconds &&
      hold == other.hold &&
      sessionId == other.sessionId &&
      endTime == other.endTime &&
      restoredAt == other.restoredAt &&
      saveError == other.saveError &&
      savedSnapshot == other.savedSnapshot &&
      savedSessionId == other.savedSessionId &&
      savedAt == other.savedAt &&
      discardedSnapshot == other.discardedSnapshot &&
      discardedAt == other.discardedAt &&
      endedEmpty == other.endedEmpty &&
      _listEquals(plan, other.plan) &&
      _listEquals(sets, other.sets);

  @override
  int get hashCode => Object.hash(
    isInProgress,
    startTime,
    gymId,
    gymName,
    Object.hash(title, planTitle),
    splitTitle,
    splitId,
    splitDayId,
    nextGymId,
    lastSetAt,
    restSeconds,
    hold,
    saveError,
    savedSnapshot,
    savedSessionId,
    savedAt,
    discardedSnapshot,
    // Object.hash takes twenty values at most.
    Object.hash(discardedAt, endedEmpty, sessionId, endTime, restoredAt),
    Object.hashAll(plan),
    Object.hashAll(sets),
  );

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether the running workout has the exercise [exerciseId], logged or
  /// not, or could put it back where it was swapped out.
  bool uses(int exerciseId) =>
      isInProgress &&
      (plan.any(
            (row) =>
                row.exerciseId == exerciseId ||
                row.swappedFrom?.id == exerciseId,
          ) ||
          setsByExercise.containsKey(exerciseId));

  /// Whether a set of [exerciseId] is logged in the running workout, or in a
  /// discarded or saved one that can still come back.
  bool hasLogged(int exerciseId, {DateTime? now}) {
    final at = now ?? DateTime.now();
    bool open(DateTime? since) =>
        since != null && at.difference(since) < discardRestoreWindow;
    bool logged(WorkoutSnapshot? workout) =>
        workout?.sets.any((set) => set.exerciseId == exerciseId) ?? false;
    return (isInProgress && setsByExercise.containsKey(exerciseId)) ||
        (open(discardedAt) && logged(discardedSnapshot)) ||
        ((savedAt == null || open(savedAt)) && logged(savedSnapshot));
  }

  /// Whether a discarded workout, or one ended with nothing logged, that can
  /// still come back has [exerciseId]. A running workout does not end the
  /// offer. The last saved workout is in History, so it counts there.
  bool restorableUses(int exerciseId, {DateTime? now}) {
    final at = discardedAt;
    return (at != null &&
            (now ?? DateTime.now()).difference(at) < discardRestoreWindow &&
            (discardedSnapshot?.uses(exerciseId) ?? false)) ||
        (endedEmpty?.uses(exerciseId) ?? false);
  }

  /// Whether a set of [exerciseId] was logged on its machine [machineId] in
  /// the running workout, or in one that can still come back.
  bool usesMachine(int exerciseId, int machineId) => [
    ...sets,
    ...?discardedSnapshot?.sets,
  ].any((set) => set.exerciseId == exerciseId && set.machineId == machineId);

  /// The gyms where sets of [exerciseId] that are in no saved workout yet
  /// were logged without a machine.
  Set<int?> unnamedAt(int exerciseId) => {
    for (final (sets, gymId) in [
      (sets, gymId),
      if (discardedSnapshot case final discarded?)
        (discarded.sets, discarded.gymId),
    ])
      if (sets.any((s) => s.exerciseId == exerciseId && s.machineId == null))
        gymId,
  };

  /// Whether [other] differs from this only in what is typed, not logged.
  bool sameButTyped(WorkoutState other) {
    WorkoutState bare(WorkoutState state) => state.copyWith(
      plan: [for (final row in state.plan) row.withTyped(const [])],
    );
    return bare(this) == bare(other);
  }

  static WorkoutState initial() => WorkoutState(isInProgress: false);

  Map<String, dynamic> toJson() => {
    'v': 12,
    'isInProgress': isInProgress,
    'startTime': startTime?.toUtc().toIso8601String(),
    'gymId': gymId,
    'gymName': gymName,
    'title': title,
    'planTitle': planTitle,
    'splitTitle': splitTitle,
    'splitId': splitId,
    'splitDayId': splitDayId,
    'nextGymId': nextGymId,
    'lastSetAt': lastSetAt?.toUtc().toIso8601String(),
    'restSeconds': restSeconds,
    'hold': hold?.toJson(),
    'sessionId': sessionId,
    'endTime': endTime?.toUtc().toIso8601String(),
    'restoredAt': restoredAt?.toUtc().toIso8601String(),
    'plan': plan.map((e) => e.toJson()).toList(),
    'sets': sets.map((s) => s.toJson()).toList(),
    // Restorable last-saved workout (v2). The discarded snapshot is
    // deliberately omitted: it is in-memory only, like web sessionStorage.
    'saved': savedSnapshot?.toJson(),
    'savedSessionId': savedSessionId,
    'savedAt': savedAt?.toUtc().toIso8601String(),
  };

  WorkoutState copyWith({
    bool? isInProgress,
    Object? startTime = _unset,
    Object? gymId = _unset,
    Object? gymName = _unset,
    Object? title = _unset,
    Object? planTitle = _unset,
    Object? splitTitle = _unset,
    Object? splitId = _unset,
    Object? splitDayId = _unset,
    Object? nextGymId = _unset,
    Object? lastSetAt = _unset,
    Object? restSeconds = _unset,
    Object? hold = _unset,
    Object? sessionId = _unset,
    Object? endTime = _unset,
    Object? restoredAt = _unset,
    Object? saveError = _unset,
    Object? savedSnapshot = _unset,
    Object? savedSessionId = _unset,
    Object? savedAt = _unset,
    Object? discardedSnapshot = _unset,
    Object? discardedAt = _unset,
    Object? endedEmpty = _unset,
    List<PlanExercise>? plan,
    List<ActiveSet>? sets,
  }) {
    return WorkoutState(
      isInProgress: isInProgress ?? this.isInProgress,
      startTime: identical(startTime, _unset)
          ? this.startTime
          : startTime as DateTime?,
      gymId: identical(gymId, _unset) ? this.gymId : gymId as int?,
      gymName: identical(gymName, _unset) ? this.gymName : gymName as String?,
      title: identical(title, _unset) ? this.title : title as String?,
      planTitle: identical(planTitle, _unset)
          ? this.planTitle
          : planTitle as String?,
      splitTitle: identical(splitTitle, _unset)
          ? this.splitTitle
          : splitTitle as String?,
      splitId: identical(splitId, _unset) ? this.splitId : splitId as int?,
      splitDayId: identical(splitDayId, _unset)
          ? this.splitDayId
          : splitDayId as int?,
      nextGymId: identical(nextGymId, _unset)
          ? this.nextGymId
          : nextGymId as int?,
      lastSetAt: identical(lastSetAt, _unset)
          ? this.lastSetAt
          : lastSetAt as DateTime?,
      restSeconds: identical(restSeconds, _unset)
          ? this.restSeconds
          : restSeconds as int?,
      hold: identical(hold, _unset) ? this.hold : hold as ActiveHold?,
      sessionId: identical(sessionId, _unset)
          ? this.sessionId
          : sessionId as int?,
      endTime: identical(endTime, _unset) ? this.endTime : endTime as DateTime?,
      restoredAt: identical(restoredAt, _unset)
          ? this.restoredAt
          : restoredAt as DateTime?,
      saveError: identical(saveError, _unset)
          ? this.saveError
          : saveError as String?,
      savedSnapshot: identical(savedSnapshot, _unset)
          ? this.savedSnapshot
          : savedSnapshot as WorkoutSnapshot?,
      savedSessionId: identical(savedSessionId, _unset)
          ? this.savedSessionId
          : savedSessionId as int?,
      savedAt: identical(savedAt, _unset) ? this.savedAt : savedAt as DateTime?,
      discardedSnapshot: identical(discardedSnapshot, _unset)
          ? this.discardedSnapshot
          : discardedSnapshot as WorkoutSnapshot?,
      discardedAt: identical(discardedAt, _unset)
          ? this.discardedAt
          : discardedAt as DateTime?,
      endedEmpty: identical(endedEmpty, _unset)
          ? this.endedEmpty
          : endedEmpty as EndedEmpty?,
      plan: plan ?? this.plan,
      sets: sets ?? this.sets,
    );
  }

  static const _unset = Object();
}

class WorkoutCubit extends HydratedCubit<WorkoutState> {
  WorkoutCubit({this.repository, DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(WorkoutState.initial());

  final TrackerRepository? repository;

  final DateTime Function() _now;

  /// [WorkoutState.saveError] while the running workout is only in memory.
  static const notKept = 'Your workout is not being saved';

  /// Whether a change could not be written: the saved state is behind.
  bool _behind = false;

  /// The saved state could not be written, as on a device that is full: the
  /// sets since are gone if the app is closed. A save that runs reports itself.
  @override
  void onError(Object error, StackTrace stackTrace) {
    super.onError(error, stackTrace);
    if (error is! IOException || isClosed) return;
    _behind = true;
    if (_save == null && state.isInProgress && state.saveError != notKept) {
      emit(state.copyWith(saveError: notKept));
    }
  }

  /// Writes the saved state again after a write that failed, also once the
  /// workout is finished: the one on disk would run again after a restart. A
  /// running workout that cannot be written says so again.
  void retryKeeping() {
    if (!_behind) return;
    _behind = false;
    if (state.saveError != null) {
      emit(state.copyWith(saveError: null));
    } else {
      // An equal state is not emitted: write it the way a change is.
      onChange(Change(currentState: state, nextState: state));
    }
  }

  /// The save or restore waiting on the database: asking again awaits it.
  Future<void>? _save;
  Future<RestoreResult>? _restore;

  /// Begin a free-form workout (no split plan) at [startTime] now.
  ///
  /// Restore slots (last saved / last discarded) are carried over: starting a
  /// new session must not lose the ability to restore the previous one.
  void startWorkout({Gym? gym}) {
    emit(
      state.copyWith(
        isInProgress: true,
        startTime: _now(),
        gymId: gym?.id,
        gymName: gym?.name,
        title: null,
        planTitle: null,
        splitTitle: null,
        splitId: null,
        splitDayId: null,
        nextGymId: null,
        lastSetAt: null,
        restSeconds: null,
        hold: null,
        sessionId: null,
        saveError: null,
        plan: const [],
        sets: const [],
      ),
    );
  }

  /// Begin a workout from a split day. [title] is the day's title and
  /// [splitTitle] its split's; [splitId] and [splitDayId] (the day's id)
  /// are written to the saved session for the Up next rotation.
  void startPlanWorkout({
    required String title,
    required List<PlanExercise> exercises,
    Gym? gym,
    String? splitTitle,
    int? splitId,
    int? splitDayId,
  }) {
    emit(
      state.copyWith(
        isInProgress: true,
        startTime: _now(),
        gymId: gym?.id,
        gymName: gym?.name,
        title: null,
        planTitle: title,
        splitTitle: splitTitle,
        splitId: splitId,
        splitDayId: splitDayId,
        nextGymId: null,
        lastSetAt: null,
        restSeconds: null,
        hold: null,
        sessionId: null,
        saveError: null,
        plan: exercises,
        sets: const [],
      ),
    );
  }

  /// Move the running workout to [gym]. The next workout still starts at
  /// the home gym.
  ///
  /// [moved] has the machines there of the sets logged so far, by their
  /// exercise and the one they named, for those that go along.
  void setGym(Gym gym, {Map<(int, int?), int> moved = const {}}) {
    emit(
      state.copyWith(
        gymId: gym.id,
        gymName: gym.name,
        sets: moved.isEmpty
            ? null
            : [
                for (final set in state.sets)
                  switch (moved[(set.exerciseId, set.machineId)]) {
                    final id? => set.onMachine(id),
                    null => set,
                  },
              ],
      ),
    );
  }

  /// Follows names changed since the workout started: [exercises] and
  /// [gyms] by id. What is in neither (a movement, a deleted gym) keeps the
  /// name it has.
  void rename({
    required Map<int, String> exercises,
    required Map<int, String> gyms,
  }) {
    if (!state.isInProgress) return;
    final renamed = state.copyWith(
      gymName: gyms[state.gymId] ?? state.gymName,
      plan: [for (final row in state.plan) row.renamed(exercises)],
    );
    if (renamed != state) emit(renamed);
  }

  /// Pick the gym the next workout starts at, without touching a running
  /// one. The pick lasts for that one workout.
  void pickNextGym(Gym gym) {
    if (gym.id == state.nextGymId) return;
    emit(state.copyWith(nextGymId: gym.id));
  }

  /// Move an exercise card, or a superset's, from [oldIndex] to [newIndex]:
  /// places among the plan's [SupersetRows.runs], the new one after removing
  /// it, as `ReorderList.onReorder` reports it.
  void reorderExercise(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.plan.runs.length) return;
    emit(
      state.copyWith(
        plan: _numbered(state.plan.withRunMoved(oldIndex, newIndex)),
      ),
    );
  }

  /// Does the superset [exerciseId] is in one exercise after the other, for
  /// this workout only.
  void doSeparately(int exerciseId) {
    final index = state.plan.indexWhere((e) => e.exerciseId == exerciseId);
    if (index < 0) return;
    emit(state.copyWith(plan: state.plan.withRunApart(index)));
  }

  static List<PlanExercise> _numbered(List<PlanExercise> plan) => [
    for (final (i, exercise) in plan.indexed) exercise.withOrder(i),
  ];

  /// Add an exercise card to the session. Free workouts build their plan
  /// this way, one picked exercise at a time, so the cards survive restarts
  /// and restores. Returns false (and changes nothing) when the exercise is
  /// already in the session.
  bool addExercise({required int exerciseId, required String name}) {
    final present =
        state.plan.any((e) => e.exerciseId == exerciseId) ||
        state.sets.any((s) => s.exerciseId == exerciseId);
    if (present) return false;
    emit(
      state.copyWith(
        plan: [
          ...state.plan,
          PlanExercise(
            exerciseId: exerciseId,
            name: name,
            order: state.plan.length,
          ),
        ],
      ),
    );
    return true;
  }

  /// Chooses the exercise for the movement at [slotId] (the row's current
  /// [PlanExercise.exerciseId]). Returns false (and changes nothing) when
  /// the exercise is already elsewhere in the workout, or the row is not a
  /// movement without logged sets.
  bool chooseExercise(
    int slotId, {
    required int exerciseId,
    required String name,
  }) {
    final slot = state.plan.where((e) => e.exerciseId == slotId).firstOrNull;
    return slot?.pattern != null &&
        swapExercise(slotId, exerciseId: exerciseId, name: name);
  }

  /// Does the exercise [fromId] with another one, for this workout only: the
  /// row keeps its place, its planned sets and its rest. A movement's row is
  /// chosen for again instead ([chooseExercise]). Returns false (and changes
  /// nothing) once a set of [fromId] is logged, or when [exerciseId] is
  /// elsewhere in the workout.
  bool swapExercise(
    int fromId, {
    required int exerciseId,
    required String name,
    SetTarget? target,
  }) {
    final row = state.plan.where((e) => e.exerciseId == fromId).firstOrNull;
    if (row == null || state.setsByExercise.containsKey(fromId)) return false;
    // Chosen again: nothing changes, so what was typed stays.
    if (exerciseId == fromId) return true;
    final taken =
        state.plan.any((e) => e.exerciseId == exerciseId) ||
        state.setsByExercise.containsKey(exerciseId);
    if (taken) return false;
    emit(
      state.copyWith(
        plan: [
          for (final e in state.plan)
            if (e.exerciseId != fromId)
              e
            else
              _asking(
                e,
                e.pattern != null
                    ? e.withExercise(exerciseId, name)
                    : e.swappedWith(exerciseId, name),
                target,
              ),
        ],
        hold: _holdWithout(fromId),
      ),
    );
    return true;
  }

  /// [after], the row [before] with another exercise, asking for [target]
  /// when its planned sets no longer fit (reps and seconds). The row keeps
  /// its sets of the other kind, which come back with that kind.
  static PlanExercise _asking(
    PlanExercise before,
    PlanExercise after,
    SetTarget? target,
  ) {
    final kept = before.swappedSets;
    if (target == null) return after.planning(before.sets, kept);
    return after.planning(
      kept != null && kept.length == before.sets.length
          ? kept
          : retargeted(before.sets, target),
      before.sets,
    );
  }

  /// Every plan's rows of [exerciseId] asking for [target] from now on: the
  /// running one and those of workouts that can still come back.
  void retarget(int exerciseId, SetTarget target) {
    PlanExercise row(PlanExercise e) {
      if (e.exerciseId != exerciseId) return e;
      final kept = e.swappedSets;
      return e
          .planning(
            kept != null && kept.length == e.sets.length
                ? kept
                : retargeted(e.sets, target),
            null,
          )
          .withTyped(const []);
    }

    List<PlanExercise> plan(List<PlanExercise> rows) => [
      for (final e in rows) row(e),
    ];
    WorkoutSnapshot? snapshot(WorkoutSnapshot? workout) => workout?.withPlan(
      plan(workout.plan),
      workout.hold?.exerciseId == exerciseId ? null : workout.hold,
    );
    emit(
      state.copyWith(
        plan: plan(state.plan),
        hold: _holdWithout(exerciseId),
        savedSnapshot: snapshot(state.savedSnapshot),
        discardedSnapshot: snapshot(state.discardedSnapshot),
        endedEmpty: snapshot(state.endedEmpty),
      ),
    );
  }

  /// Exercises whose removed set can still be put back ([restoreSet]), by the
  /// start of its workout.
  final Map<int, DateTime?> _removedFrom = {};

  /// [WorkoutState.hasLogged], counting a set that was removed and can still
  /// be put back.
  bool hasLogged(int exerciseId) {
    final now = _now();
    return state.hasLogged(exerciseId, now: now) ||
        (_removedFrom.containsKey(exerciseId) &&
            [
              if (state.isInProgress) state.startTime,
              if (state.canRestoreDiscarded(now: now))
                state.discardedSnapshot?.startTime,
              ?state.endedEmpty?.startTime,
            ].contains(_removedFrom[exerciseId]));
  }

  /// Remove an exercise card and every set logged for it.
  void removeExercise(int exerciseId) {
    final index = state.plan.indexWhere((e) => e.exerciseId == exerciseId);
    final plan = index < 0 ? state.plan : state.plan.withoutRow(index);
    final sets = [...state.sets];
    for (var i = sets.length - 1; i >= 0; i--) {
      if (sets[i].exerciseId == exerciseId) _dropSet(sets, i);
    }
    // The set being rested after goes with it.
    final endsRest = state.sets.lastOrNull?.exerciseId == exerciseId;
    emit(
      state.copyWith(
        plan: _numbered(plan),
        sets: _inOrder(sets),
        hold: _holdWithout(exerciseId),
        lastSetAt: endsRest ? null : state.lastSetAt,
        restSeconds: endsRest ? null : state.restSeconds,
      ),
    );
  }

  void logSet({
    required int exerciseId,
    required String exerciseName,
    required double weight,
    required double reps,
    SetType type = SetType.working,
    double? rpe,
    SetNote? note,
    int? machineId,
  }) {
    final now = _now();
    // From the last set still there, not the rest clock's start: a set
    // logged by mistake and removed is no rest's beginning.
    final previous = state.sets.lastOrNull?.loggedAt;
    final hold = state.hold;
    final restEnd = hold != null && hold.exerciseId == exerciseId
        ? hold.start
        : now;
    final sets = [
      ...state.sets,
      ActiveSet(
        exerciseId: exerciseId,
        exerciseName: exerciseName,
        weight: weight,
        reps: reps,
        type: type,
        order: state.sets.length,
        rpe: rpe,
        loggedAt: now,
        restBeforeSeconds: previous == null
            ? null
            : math.max(0, restEnd.difference(previous).inSeconds),
        note: note,
        machineId: machineId,
      ),
    ];
    final rest = _restAfter(exerciseId, sets, type);
    emit(
      state.copyWith(
        sets: sets,
        lastSetAt: rest.rests ? now : null,
        restSeconds: rest.seconds,
        hold: _holdWithout(exerciseId),
      ),
    );
  }

  /// Whether a set of [exerciseId], the last of [sets], is rested after, and
  /// for how long: a superset rests once its round is done, the warm-up round
  /// too, for as long as its first exercise plans.
  ({bool rests, int? seconds}) _restAfter(
    int exerciseId,
    List<ActiveSet> sets,
    SetType type, {
    List<PlanExercise>? rows,
  }) {
    final plan = rows ?? state.plan;
    final index = plan.indexWhere((e) => e.exerciseId == exerciseId);
    if (index < 0) return (rests: true, seconds: null);
    final run = plan.runOf(index);
    final seconds = plan[run.start].restSeconds;
    if (!run.isSuperset) return (rests: true, seconds: seconds);
    int logged(int id, {bool warmup = false}) =>
        sets.where((s) => s.exerciseId == id && s.isWarmup == warmup).length;
    // A warm-up counts for the furthest round any of them has started: one
    // turned warm-up mid-round leaves that round open.
    final round = type == SetType.warmup
        ? [for (var i = run.start; i < run.end; i++) logged(plan[i].exerciseId)]
              .reduce(math.max)
        : supersetRound(workingBefore: logged(exerciseId) - 1, isWarmup: false);
    return (
      rests: endsRound(
        round,
        exercises: [
          for (var i = run.start; i < run.end; i++)
            (
              logged: logged(plan[i].exerciseId),
              planned: plan[i].sets.where((s) => !s.isWarmup).length,
              // A skipped warm-up holds back no working round's rest.
              warmupsLeft:
                  type == SetType.warmup &&
                  logged(plan[i].exerciseId, warmup: true) <
                      warmupsBy(round, [
                        for (final s in plan[i].sets) s.isWarmup,
                      ]),
            ),
        ],
      ),
      seconds: seconds,
    );
  }

  /// Starts holding a set of [exerciseId], after a few seconds to get in
  /// position. There is one hold at a time: another one is dropped.
  void startHold(int exerciseId, {int? target, double weight = 0}) {
    if (!state.isInProgress) return;
    emit(
      state.copyWith(
        hold: ActiveHold(
          exerciseId: exerciseId,
          start: _now().add(ActiveHold.leadIn),
          target: target,
          weight: weight,
        ),
      ),
    );
  }

  /// Stops the running hold, whose time then waits to be logged. Stopped
  /// while still counting down, there was none.
  void stopHold() {
    final hold = state.hold;
    if (hold == null || !hold.isRunning) return;
    emit(state.copyWith(hold: _stopped(hold, _now())));
  }

  /// The time typed over a stopped hold's. The hold stays, so the rest
  /// before the set still ends where the hold began.
  void correctHold(int seconds) {
    final hold = state.hold;
    if (hold == null || hold.isRunning) return;
    emit(state.copyWith(hold: hold.stoppedAt(seconds)));
  }

  /// Drops the hold: its set went, or its time was blanked.
  void clearHold() {
    if (state.hold != null) emit(state.copyWith(hold: null));
  }

  /// The hold, unless it is one of [exerciseId]'s.
  ActiveHold? _holdWithout(int exerciseId) =>
      state.hold?.exerciseId == exerciseId ? null : state.hold;

  /// Deletes the set at [order]; the latest one takes the rest after it
  /// along. [planBefore] is its exercise's row as it was while the set was
  /// logged, when its planned set has already moved on to be done again.
  /// Returns what [restoreSet] brings it back with; null without such a set.
  RemovedSet? removeSet(int order, {PlanExercise? planBefore}) {
    final before = state;
    final at = before.sets.indexWhere((s) => s.order == order);
    if (at < 0) return null;
    final set = before.sets[at];
    final own = before.setsByExercise[set.exerciseId]!;
    final planned = before.plan
        .where((e) => e.exerciseId == set.exerciseId)
        .firstOrNull;
    final endsRest = at == before.sets.length - 1;
    _removedFrom[set.exerciseId] = before.startTime;
    final next = at + 1 < before.sets.length ? before.sets[at + 1] : null;
    final sets = [...before.sets];
    _dropSet(sets, at);
    emit(
      before.copyWith(
        sets: _inOrder(sets),
        lastSetAt: endsRest ? null : before.lastSetAt,
        restSeconds: endsRest ? null : before.restSeconds,
      ),
    );
    return RemovedSet._(
      set: set,
      workoutStart: before.startTime,
      earlier: {for (final earlier in before.sets.take(at)) earlier.loggedAt},
      latestAt: before.sets.last.loggedAt,
      wasLatest: endsRest,
      lastSetAt: before.lastSetAt,
      restSeconds: before.restSeconds,
      next: next,
      place: own.indexOf(set),
      openPlace: own.length - 1,
      planBefore: planBefore ?? planned,
      planAfter: planned,
    );
  }

  /// Removes the set at [at] of [sets]: the next one's rest is then measured
  /// from the set before both.
  static void _dropSet(List<ActiveSet> sets, int at) {
    final set = sets.removeAt(at);
    if (at >= sets.length) return;
    final next = sets[at];
    if (next.restBeforeSeconds case final rest?) {
      final from = at == 0 ? null : sets[at - 1].loggedAt;
      sets[at] = next.withRest(switch (set.loggedAt) {
        _ when at == 0 => null,
        final loggedAt? when from != null => math.max(
          0,
          rest + loggedAt.difference(from).inSeconds,
        ),
        _ => rest,
      });
    }
  }

  static List<ActiveSet> _inOrder(List<ActiveSet> sets) => [
    for (final (i, set) in sets.indexed) set.copyWith(order: i),
  ];

  /// Puts [removed] back where it was, whatever was logged, edited or deleted
  /// since. Returns its place among its exercise's sets, or null (and changes
  /// nothing) once its workout ended or its exercise left the workout.
  int? restoreSet(RemovedSet removed, {Set<int>? timed}) {
    final s = state;
    final set = removed.set;
    if (!s.isInProgress || s.startTime != removed.workoutStart) return null;
    final row = s.plan.where((e) => e.exerciseId == set.exerciseId).firstOrNull;
    if (removed.planBefore != null && row == null) return null;

    var at = math.min(set.order, s.sets.length);
    while (at > 0) {
      // Sets before it were deleted since: it still goes ahead of later ones.
      final loggedAt = s.sets[at - 1].loggedAt;
      if (loggedAt == null || removed.earlier.contains(loggedAt)) break;
      at--;
    }
    final sets = [...s.sets];
    if (at < sets.length) {
      final next = sets[at];
      final from = at == 0 ? null : sets[at - 1].loggedAt;
      if (next.loggedAt == removed.next?.loggedAt) {
        // What it was measured from is back: so is its own figure.
        sets[at] = next.withRest(removed.next?.restBeforeSeconds);
      } else if ((set.loggedAt, next.loggedAt) case (
        final loggedAt?,
        final nextAt?,
      )) {
        // Logged or moved up since. Its figure loses what the restored set
        // takes of it; a first set has none, so the time between the two.
        final rest = next.restBeforeSeconds;
        // A timed set's rest ended when its hold started, which the time
        // between the two does not tell.
        final held =
            (timed ??
                    repository?.exercises.getTimedSync([next.exerciseId]) ??
                    const <int>{})
                .contains(next.exerciseId);
        sets[at] = next.withRest(
          rest != null && from != null
              ? math.max(0, rest - loggedAt.difference(from).inSeconds)
              : held
              ? null
              : math.max(0, nextAt.difference(loggedAt).inSeconds),
        );
      }
    }
    // A workout's first set has no rest before it.
    final placed = at == 0 ? set.withRest(null) : set;
    var rest = (since: s.lastSetAt, seconds: s.restSeconds);
    if (at < sets.length) {
      // A set logged since may have waited for it to finish a round.
      final last = sets.last;
      final without = _restAfter(last.exerciseId, sets, last.type);
      sets.insert(at, placed);
      final withIt = _restAfter(last.exerciseId, sets, last.type);
      if (removed.latestAt case final latestAt?
          when without != withIt &&
              (last.loggedAt?.isAfter(latestAt) ?? false)) {
        rest = (
          since: withIt.rests ? last.loggedAt : null,
          seconds: withIt.seconds,
        );
      }
    } else {
      sets.add(placed);
      if (removed.wasLatest) {
        rest = (since: removed.lastSetAt, seconds: removed.restSeconds);
      }
    }
    emit(
      s.copyWith(
        plan: [
          for (final e in s.plan) identical(e, row) ? removed._planned(e) : e,
        ],
        sets: _inOrder(sets),
        lastSetAt: rest.since,
        restSeconds: rest.seconds,
      ),
    );
    return sets.take(at).where((e) => e.exerciseId == set.exerciseId).length;
  }

  /// Changes the sets [exerciseId] plans, for this workout only, so every
  /// count follows its rows: [sets] lists them all, beside last time's sets
  /// in [lastOrder].
  void setPlannedSets(
    int exerciseId,
    List<PlannedSet> sets,
    List<int> lastOrder,
  ) => emit(
    state.copyWith(
      plan: [
        for (final e in state.plan)
          if (e.exerciseId == exerciseId) e.withSets(sets, lastOrder) else e,
      ],
    ),
  );

  /// Keeps what is typed in [exerciseId]'s rows until it is logged.
  void setTyped(int exerciseId, List<TypedSet> typed) => emit(
    state.copyWith(
      plan: [
        for (final e in state.plan)
          if (e.exerciseId == exerciseId) e.withTyped(typed) else e,
      ],
    ),
  );

  /// Does [exerciseId]'s next sets on its machine [machineId], or for null
  /// on the one it would start on. The ones logged stay on theirs; with
  /// [claimsUnnamed] those logged without one were done on it too.
  void pickMachine(
    int exerciseId,
    int? machineId, {
    bool claimsUnnamed = false,
  }) => emit(
    state.copyWith(
      plan: [
        for (final e in state.plan)
          if (e.exerciseId == exerciseId) e.onMachine(machineId) else e,
      ],
      sets: claimsUnnamed && machineId != null
          ? [
              for (final set in state.sets)
                if (set.exerciseId == exerciseId && set.machineId == null)
                  set.onMachine(machineId)
                else
                  set,
            ]
          : null,
    ),
  );

  /// Follows two machines of [exerciseId] that became one: what was on
  /// [from] is on [to].
  void joinMachines(int exerciseId, {required int from, required int to}) {
    if (from == to) return;
    emit(
      state.copyWith(
        plan: [
          for (final e in state.plan)
            if (e.exerciseId == exerciseId && e.machineId == from)
              e.onMachine(to)
            else
              e,
        ],
        sets: [
          for (final set in state.sets)
            if (set.exerciseId == exerciseId && set.machineId == from)
              set.onMachine(to)
            else
              set,
        ],
      ),
    );
  }

  /// Changes the set at [order]. A new type can finish or reopen a superset's
  /// round, so the rest follows; [planBefore] is its exercise's row as it was
  /// under the old type, when its planned set has already changed with it.
  void updateSet(
    int order, {
    double? weight,
    double? reps,
    SetType? type,
    PlanExercise? planBefore,
  }) {
    final sets = [
      for (final set in state.sets)
        if (set.order == order)
          set.copyWith(weight: weight, reps: reps, type: type)
        else
          set,
    ];
    var rest = (since: state.lastSetAt, seconds: state.restSeconds);
    if (type != null && sets.isNotEmpty) {
      final old = state.sets.last;
      final last = sets.last;
      final before = _restAfter(
        old.exerciseId,
        state.sets,
        old.type,
        rows: [
          for (final e in state.plan)
            e.exerciseId == planBefore?.exerciseId ? planBefore! : e,
        ],
      );
      final after = _restAfter(last.exerciseId, sets, last.type);
      // A clock the rule would run but that is off stays off.
      if (before != after && (rest.since != null || !before.rests)) {
        rest = (
          since: after.rests ? last.loggedAt : null,
          seconds: after.seconds,
        );
      }
    }
    emit(
      state.copyWith(
        sets: sets,
        lastSetAt: rest.since,
        restSeconds: rest.seconds,
      ),
    );
  }

  /// Rates the set at [order] (RPE, 0 to 10), or clears its rating (null).
  void setRpe(int order, double? rpe) => emit(
    state.copyWith(
      sets: [
        for (final set in state.sets)
          if (set.order == order) set.copyWith(rpe: rpe) else set,
      ],
    ),
  );

  /// Writes [note] about the set at [order], or removes its note (null).
  void setNote(int order, SetNote? note) => emit(
    state.copyWith(
      sets: [
        for (final set in state.sets)
          if (set.order == order) set.copyWith(note: note) else set,
      ],
    ),
  );

  /// Ends the workout without saving it. With sets logged it can be restored
  /// from History; with none, [undoEmptyEnd] brings it back, and an earlier
  /// discarded workout stays restorable. False while it is being saved, which
  /// nothing discards.
  Future<bool> discardWorkout() async {
    if (!state.isInProgress) return true;
    if (_save != null) return false;
    _end();
    return true;
  }

  void _end() {
    final s = state;
    final empty = s.sets.isEmpty;
    final snapshot = WorkoutSnapshot.fromState(s);
    emit(
      _idle(s).copyWith(
        discardedSnapshot: empty
            ? s.discardedSnapshot
            : snapshot.leftAt(_now()),
        discardedAt: empty ? s.discardedAt : _now(),
        endedEmpty: empty ? snapshot : null,
      ),
    );
  }

  /// [s] with no workout running.
  static WorkoutState _idle(WorkoutState s) => s.copyWith(
    isInProgress: false,
    startTime: null,
    lastSetAt: null,
    restSeconds: null,
    hold: null,
    sessionId: null,
    endTime: null,
    restoredAt: null,
    gymId: null,
    gymName: null,
    title: null,
    planTitle: null,
    splitTitle: null,
    splitId: null,
    splitDayId: null,
    saveError: null,
    plan: const [],
    sets: const [],
  );

  /// Saves the workout and resets to idle. What is logged or
  /// corrected while the save runs is written too, before the workout goes.
  Future<void> endWorkout() {
    if (!state.isInProgress) return Future.value();
    return _save ??= _endWorkout().whenComplete(() => _save = null);
  }

  Future<void> _endWorkout() async {
    final savedNow = _now();
    var endTime = state.endTimeAt(savedNow);
    var s = state;
    int? sessionId;
    final repo = repository;
    if (repo != null) {
      // Clear any previous save failure up-front so a repeated failure still
      // reaches listeners as a fresh state change (and re-shows the toast).
      if (s.saveError != null) emit(s.copyWith(saveError: null));

      void fail(Object error, StackTrace stackTrace) {
        // The in-progress workout must NOT be discarded from HydratedStorage:
        // surface the failure and keep the session alive for a retry.
        AppLog.error('workout', error, stackTrace);
        emit(
          state.copyWith(
            saveError: 'Could not save the workout. It is still running.',
          ),
        );
      }

      var wroteSets = false;
      do {
        s = state;
        endTime = s.endTimeAt(savedNow);
        // Deleted to the last set during the save: the copy goes, and the
        // workout ends as an empty one.
        if (wroteSets && s.sets.isEmpty) {
          try {
            await repo.sessions.delete(sessionId!);
          } catch (error, stackTrace) {
            return fail(error, stackTrace);
          }
          await _refreshFactors(repo);
          if (state.sets.isEmpty) return _end();
          wroteSets = false;
          continue;
        }
        final completed = WorkoutSession(
          title: WorkoutSnapshot.fromState(s).sessionTitle,
          startTime: s.startTime ?? savedNow,
          endTime: endTime,
          gymId: s.gymId,
          splitId: s.splitId,
          splitDayId: s.splitDayId,
          sets: [for (final set in s.sets) set.toWorkoutSet()],
        );
        try {
          // Known before the write, so a save cut short and tried again writes
          // the same session: the one restored, else one numbered by its start.
          final id = sessionId ?? await _freeId(repo, s);
          if (id != null) completed.id = id;
          sessionId = await repo.sessions.put(completed);
        } catch (error, stackTrace) {
          return fail(error, stackTrace);
        }
        wroteSets = s.sets.isNotEmpty;
        await _refreshFactors(repo);
      } while (state.gymId != s.gymId ||
          !WorkoutState._listEquals(state.sets, s.sets));
    }

    s = state;
    emit(
      _idle(s).copyWith(
        savedSnapshot: WorkoutSnapshot.fromState(s.copyWith(endTime: endTime))
            .withoutTyped()
            .leftAt(_now()),
        savedSessionId: sessionId,
        savedAt: _now(),
        endedEmpty: null,
      ),
    );
  }

  /// The id of [s], the one it was restored from or else its start, or the next
  /// one when History has it with sets that [s] does not: finished on a full
  /// device, an older copy of the workout runs again after a restart, and must
  /// not write over the whole one.
  Future<int?> _freeId(TrackerRepository repo, WorkoutState s) async {
    var id = s.sessionId ?? s.startTime?.microsecondsSinceEpoch;
    if (id == null) return null;
    final own = {
      for (final set in s.sets) set.loggedAt?.microsecondsSinceEpoch,
    };
    while (true) {
      final kept = await repo.sessions.getById(id!);
      if (kept == null ||
          kept.sets.length <= s.sets.length &&
              kept.sets.every(
                (set) => own.contains(set.loggedAt?.microsecondsSinceEpoch),
              )) {
        return id;
      }
      id++;
    }
  }

  /// Machines and cables learn how each gym compares with home. Best-effort
  /// only: the history is already written, so an estimation failure must
  /// neither lose it nor block what follows.
  Future<void> _refreshFactors(TrackerRepository repo) async {
    try {
      await refreshGymFactors(repo);
    } catch (error, stackTrace) {
      AppLog.error('workout-multiplier', error, stackTrace);
    }
  }

  /// Restore the last saved workout as the in-progress session, as History
  /// last had it. It runs before its copy leaves History, so it is never in
  /// neither; saving writes over that copy, so it is never there twice.
  /// [defaultRest] is the rest of an exercise that plans none.
  Future<RestoreResult> restoreSavedWorkout({
    int defaultRest = initialDefaultRestSeconds,
  }) =>
      _restore ??= _restoreSaved(defaultRest)
          .whenComplete(() => _restore = null);

  Future<RestoreResult> _restoreSaved(int defaultRest) async {
    var snapshot = state.savedSnapshot;
    if (state.isInProgress) return RestoreResult.workoutRunning;
    if (snapshot == null) return RestoreResult.failed;

    final sessionId = state.savedSessionId;
    final repo = repository;
    if (sessionId != null && repo != null) {
      try {
        final session = await repo.sessions.getById(sessionId);
        if (session != null) {
          final gymId = session.gymId;
          snapshot = snapshot.editedAs(
            session,
            names: repo.exercises.getTitlesSync(
              session.sets.map((set) => set.exerciseId),
            ),
            gymName: gymId == null
                ? null
                : (await repo.gyms.getById(gymId))?.name ??
                      (gymId == snapshot.gymId ? snapshot.gymName : null),
          );
        }
      } catch (error, stackTrace) {
        AppLog.error('workout-restore', error, stackTrace);
        return RestoreResult.failed;
      }
      // Started, or started and saved, since Restore was tapped.
      if (state.isInProgress || state.savedSessionId != sessionId) {
        return RestoreResult.workoutRunning;
      }
    }

    emit(
      _resumed(snapshot, defaultRest).copyWith(
        restoredAt: _now(),
        sessionId: sessionId,
        savedSnapshot: null,
        savedSessionId: null,
        savedAt: null,
      ),
    );
    if (sessionId != null && repo != null) {
      try {
        // On disk before its copy goes: closed on a full device, the app would
        // have it in neither.
        await HydratedBloc.storage.write(storageToken, toJson(state));
        // Finished meanwhile: what History has is the workout, not its copy.
        if (_save == null && state.sessionId == sessionId) {
          await repo.sessions.delete(sessionId);
        }
      } catch (error, stackTrace) {
        // It stays listed until the save writes over it.
        AppLog.error('workout-restore', error, stackTrace);
      }
      // Not waited for: the workout is already running again.
      unawaited(_refreshFactors(repo));
    }
    return RestoreResult.restored;
  }

  /// The running workout as [snapshot] left it. A rest that ran out since is
  /// not brought back.
  WorkoutState _resumed(WorkoutSnapshot snapshot, int defaultRest) {
    final last = snapshot.lastSetAt;
    final rests =
        last != null &&
        _now().difference(last).inSeconds <
            (ownRest(snapshot.restSeconds) ?? defaultRest);
    return state.copyWith(
      isInProgress: true,
      startTime: snapshot.startTime,
      gymId: snapshot.gymId,
      gymName: snapshot.gymName,
      title: snapshot.title,
      planTitle: snapshot.planTitle,
      splitTitle: snapshot.splitTitle,
      splitId: snapshot.splitId,
      splitDayId: snapshot.splitDayId,
      lastSetAt: rests ? last : null,
      restSeconds: rests ? snapshot.restSeconds : null,
      hold: snapshot.hold,
      sessionId: snapshot.sessionId,
      endTime: snapshot.endTime,
      restoredAt: snapshot.restoredAt,
      saveError: null,
      plan: snapshot.plan,
      sets: snapshot.sets,
    );
  }

  /// Forgets every workout that could still be brought back, and the gym
  /// picked for the next one. For when the stored data they name was replaced:
  /// their ids are other records' now.
  void forgetRestorable() => emit(
    state.copyWith(
      nextGymId: null,
      savedSnapshot: null,
      savedSessionId: null,
      savedAt: null,
      discardedSnapshot: null,
      discardedAt: null,
      endedEmpty: null,
    ),
  );

  void restoreDiscardedWorkout({int defaultRest = initialDefaultRestSeconds}) {
    final s = state;
    final snapshot = s.discardedSnapshot;
    if (snapshot == null) return;

    if (!s.canRestoreDiscarded(now: _now())) {
      emit(s.copyWith(discardedSnapshot: null, discardedAt: null));
      return;
    }

    emit(
      _resumed(
        snapshot,
        defaultRest,
      ).copyWith(discardedSnapshot: null, discardedAt: null),
    );
  }

  /// The offer to undo an empty workout's end ran out or was swiped away.
  void forgetEmptyEnd() => emit(state.copyWith(endedEmpty: null));

  /// Brings back the workout that just ended with nothing logged, its clock,
  /// gym, plan and hold as they were.
  void undoEmptyEnd() {
    final s = state;
    final ended = s.endedEmpty;
    if (ended == null || s.isInProgress) return;
    emit(_resumed(ended, initialDefaultRestSeconds).copyWith(endedEmpty: null));
  }

  @override
  WorkoutState fromJson(Map<String, dynamic> json) {
    return WorkoutState.fromJson(json);
  }

  @override
  Map<String, dynamic> toJson(WorkoutState state) {
    return state.toJson();
  }
}
