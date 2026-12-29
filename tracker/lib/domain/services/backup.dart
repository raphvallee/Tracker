import 'dart:convert';
import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/settings_version.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/calendar_dates.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/domain/services/rest_timer.dart' show maxRestSeconds;
import 'package:tracker/domain/services/session_changes.dart'
    show workingNumbers;
import 'package:tracker/domain/services/session_merge.dart';
import 'package:tracker/domain/services/similar_names.dart';
import 'package:tracker/domain/services/split_merge.dart';
import 'package:tracker/domain/services/split_rotation.dart' show splitDayOf;
import 'package:tracker/domain/services/split_share.dart'
    show
        SplitBundle,
        exerciseEquipment,
        exerciseMuscles,
        freeName,
        matchExercise,
        nameAndKind,
        normalizedName;

/// A full copy of the app's data: every exercise, gym, split and workout,
/// plus the settings. Written as `backup.json` (described by
/// [backupJsonSchema]) next to `sets.csv` (see [backupSetsCsv]); restored
/// on any platform by replacing what is there or adding what is missing.
///
/// Weights are kilograms, times are ISO 8601 in UTC, ids are the app's own
/// and tie the records together.
const backupFormat = 'tracker.backup';
const backupFormatVersion = 2;

/// What reading a backup went wrong on, worded for the person.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => 'BackupException: $message';
}

class Backup {
  const Backup({
    required this.exportedAt,
    required this.exercises,
    required this.gyms,
    required this.splits,
    required this.sessions,
    this.settings,
    this.shared = false,
  });

  /// A shared split as a backup of nothing but plans, so that both come in
  /// the same way. Only the exercises a day plans: any other would fill the
  /// library with what no page of the import shows. The id of an exercise or
  /// split is its place in [bundle], from 1.
  factory Backup.ofShare(SplitBundle bundle) {
    final planned = {
      for (final split in bundle.splits)
        for (final day in split.days)
          for (final item in day.items) ?item.exercise,
    };
    return Backup(
      exportedAt: DateTime.now(),
      shared: true,
      exercises: [
        for (final (i, exercise) in bundle.exercises.indexed)
          if (planned.contains(i)) exercise.toExercise()..id = i + 1,
      ],
      gyms: const [],
      splits: [
        for (final (i, split) in bundle.splits.indexed)
          WorkoutSplit(
            title: split.title,
            description: split.description,
            order: i,
            splitDays: [
              for (final (j, day) in split.days.indexed)
                WorkoutSplitDay(
                  id: j + 1,
                  title: day.title,
                  description: day.description,
                  order: j,
                  exercises: day.rows(idOf: (exercise) => exercise + 1),
                ),
            ],
            lastDayId: split.days.length,
          )..id = i + 1,
      ],
      sessions: const [],
    );
  }

  final DateTime exportedAt;
  final List<Exercise> exercises;
  final List<Gym> gyms;
  final List<WorkoutSplit> splits;
  final List<WorkoutSession> sessions;

  /// The settings as their own saved JSON (`SettingsState.toJson`).
  final Map<String, dynamic>? settings;

  /// Whether these are plans someone shared ([Backup.ofShare]).
  final bool shared;

  Map<String, dynamic> toJson() => {
    'format': backupFormat,
    'version': backupFormatVersion,
    'exportedAt': _time(exportedAt),
    'exercises': [for (final e in exercises) _exerciseJson(e)],
    'gyms': [for (final g in gyms) _gymJson(g)],
    'splits': [for (final s in splits) _splitJson(s)],
    'workouts': [for (final s in sessions) _sessionJson(s)],
    if (settings != null) 'settings': settings,
  };

  String toJsonText() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Throws [BackupException] when [json] is not a backup this version can
  /// read. Everything is checked here, so a restore that gets a [Backup] has
  /// nothing left to refuse.
  ///
  /// A value no editor takes is brought to the nearest one that does, so no
  /// logged set is lost over it; a weight or a rating is left out instead, as
  /// it would be shown as lifted. Refused is what cannot be understood.
  static Backup fromJson(Object? json) {
    if (json is! Map || json['format'] != backupFormat) {
      throw const BackupException("This file isn't a Tracker backup.");
    }
    final version = json['version'];
    if (version is! int) {
      throw const BackupException("This file isn't a Tracker backup.");
    }
    if (version > backupFormatVersion) throw _newer;
    if (version < backupFormatVersion) {
      throw const BackupException(
        'This backup was made by an older version of Tracker and can no '
        'longer be restored.',
      );
    }
    try {
      final settings = json['settings'];
      if (settings is Map && settings.containsKey('v')) {
        final v = _int(settings['v']);
        // No app wrote one below 1: read, every setting would reset.
        if (v < 1) throw const FormatException('settings version');
        if (v > settingsVersion) throw _newer;
      }
      final exercises = [
        for (final e in _section(json['exercises'])) _exerciseFrom(e),
      ];
      final gyms = [for (final g in _section(json['gyms'])) _gymFrom(g)];
      // One home gym, the first, as the lookups by primary gym take it.
      for (final gym in gyms.where((g) => g.isPrimary).skip(1)) {
        gym.isPrimary = false;
      }
      final backup = Backup(
        exportedAt: _parseTime(json['exportedAt']),
        exercises: exercises,
        gyms: gyms,
        splits: [for (final s in _section(json['splits'])) _splitFrom(s)],
        sessions: [for (final s in _section(json['workouts'])) _sessionFrom(s)],
        settings: settings is Map ? _settingsFrom(settings) : null,
      );
      // Two records under one id would be written over each other.
      _checkIds(backup.exercises.map((e) => e.id));
      _checkIds(backup.gyms.map((g) => g.id));
      _checkIds(backup.splits.map((s) => s.id));
      _checkIds(backup.sessions.map((s) => s.id));
      return backup;
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException(
        'This backup cannot be read: part of it is damaged.',
      );
    }
  }

  /// Reads [text], a `backup.json`.
  static Backup parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      throw const BackupException("This file isn't a Tracker backup.");
    }
    return Backup.fromJson(json);
  }
}

// -- CSV ----------------------------------------------------------------------

/// Every logged set, one per row, for spreadsheets. Times are local, as
/// they were lived; weights are kilograms. `set` is the number the app
/// shows: working sets of an exercise count from 1, a warm-up is `W`.
String backupSetsCsv(Backup backup) {
  final exercises = {for (final e in backup.exercises) e.id: e.title};
  // A timed exercise's reps are seconds held: they go in their own column.
  final timed = {
    for (final e in backup.exercises)
      if (e.timed) e.id,
  };
  final byId = {for (final e in backup.exercises) e.id: e};
  // A machine without a name of its own only stands for its variant.
  (String? machine, String? variant) doneOn(WorkoutSet set, int? gymId) {
    final exercise = byId[set.exerciseId];
    if (exercise == null) return (null, null);
    final slot = machineSlotOf(
      exercise,
      machineId: set.machineId,
      gymId: gymId,
    );
    return (
      machineById(exercise, set.machineId)?.name,
      variantOf(exercise, slot)?.name,
    );
  }

  final gyms = {for (final g in backup.gyms) g.id: g.name};
  final splits = {for (final s in backup.splits) s.id: s};
  final rows = <List<Object?>>[
    [
      'workout_id',
      'started_at',
      'ended_at',
      'workout',
      'gym',
      'split',
      'split_day',
      'exercise',
      'set',
      'type',
      'weight_kg',
      'reps',
      'seconds',
      'rpe',
      'logged_at',
      'rest_before_seconds',
      'note',
      'note_next_time',
      'machine',
      'variant',
    ],
  ];
  final sessions = [...backup.sessions]
    ..sort((a, b) => a.startTime.compareTo(b.startTime));
  for (final session in sessions) {
    final split = splits[session.splitId];
    final day = splitDayOf(split, session.splitDayId)?.title;
    final sets = [...session.sets]..sort((a, b) => a.order.compareTo(b.order));
    final numbers = workingNumbers([
      for (final set in sets) (set.exerciseId, set.isWarmup),
    ]);
    for (final (i, set) in sets.indexed) {
      final (machine, variant) = doneOn(set, session.gymId);
      rows.add([
        session.id,
        _localTime(session.startTime),
        session.endTime == null ? null : _localTime(session.endTime!),
        _sheetName(session.title),
        gyms[session.gymId],
        _sheetName(split?.title),
        _sheetName(day),
        _sheetName(exercises[set.exerciseId] ?? 'Exercise ${set.exerciseId}'),
        numbers[i] ?? 'W',
        set.type.name,
        _number(set.weight),
        if (timed.contains(set.exerciseId)) ...[
          null,
          _number(set.reps),
        ] else ...[
          _number(set.reps),
          null,
        ],
        set.rpe == null ? null : _number(set.rpe!),
        set.loggedAt == null ? null : _localTime(set.loggedAt!),
        set.restBeforeSeconds,
        set.note,
        set.noteNextTime,
        machine,
        variant,
      ]);
    }
  }
  return '${rows.map((row) => row.map(_csvField).join(',')).join('\r\n')}'
      '\r\n';
}

/// [name] for a cell. A spreadsheet runs one that starts like a formula, and
/// these names can come from a stranger's shared split: a leading apostrophe
/// has it read as text. So does one after a semicolon, which starts a cell
/// where the comma is the decimal point. Quotes there count for nothing: a
/// spreadsheet takes them off before it looks at the cell.
String? _sheetName(String? name) => name?.replaceAllMapped(
  RegExp(r'(^|;[\s"]*)([=+@＝＋－＠-])'),
  (start) => "${start[1]}'${start[2]}",
);

String _csvField(Object? value) {
  if (value == null) return '';
  final text = '$value';
  if (!text.contains(RegExp('[",\r\n]'))) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _number(double value) =>
    value == value.roundToDouble() ? '${value.toInt()}' : '$value';

String _localTime(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

// -- Merge --------------------------------------------------------------------

/// What adding a backup to the data already here brings in: only what is
/// missing, every record with a fresh id, every reference remapped.
class BackupMerge {
  const BackupMerge({
    required this.exercises,
    this.changedExercises = const [],
    required this.gyms,
    required this.splits,
    required this.sessions,
    required this.skippedSessions,
    required this.skippedSplits,
    this.changedSplits = const [],
    this.changedSessions = const [],
    this.updatedGyms = const [],
    this.numberedGyms = const [],
    this.questions = const [],
    this.fresh = const [],
    this.alike = const {},
    this.needed = const {},
    this.already = const {},
    this.exerciseIds = const {},
    this.variantIds = const {},
    this.splitIds = const {},
  });

  final List<Exercise> exercises;

  /// Exercises already here that got machines of the backup, or a name.
  final List<Exercise> changedExercises;
  final List<Gym> gyms;
  final List<WorkoutSplit> splits;
  final List<WorkoutSession> sessions;

  /// Workouts already here (same start, to the minute) left as they are.
  final int skippedSessions;

  /// Splits already here (same whole plan) left as they are.
  final int skippedSplits;

  /// Splits here that were chosen to change, whole, under their own id.
  final List<WorkoutSplit> changedSplits;

  /// Workouts here with the sets that were chosen from the backup.
  final List<WorkoutSession> changedSessions;

  /// Gyms already here, with what only the backup knew about them added.
  final List<Gym> updatedGyms;

  /// The names new gyms got because theirs was taken by another gym here.
  final List<String> numberedGyms;

  /// What only the person can tell, answered or not, in [ImportKind] order.
  final List<ImportQuestion> questions;

  /// Everything of the backup that nothing here looks like, left out or not.
  final List<ImportItem> fresh;

  /// Everything of the backup that looks like something here, asked about or
  /// left out.
  final Set<ImportItem> alike;

  /// What something imported needs, so that it cannot be left out.
  final Set<ImportItem> needed;

  /// How many of each kind are here already, just the same.
  final Map<ImportKind, int> already;

  /// The backup's ids -> those here.
  final Map<int, int> exerciseIds;
  final Map<(int exercise, int variant), int> variantIds;
  final Map<int, int> splitIds;

  bool get isEmpty =>
      exercises.isEmpty &&
      changedExercises.isEmpty &&
      gyms.isEmpty &&
      updatedGyms.isEmpty &&
      splits.isEmpty &&
      changedSplits.isEmpty &&
      sessions.isEmpty &&
      changedSessions.isEmpty;
}

/// Plans adding [incoming] to [current]. Settings stay as they are. New
/// exercises, gyms and splits take their ids from [free], so the plan is
/// written as it is. No record has an identity across devices, so each is
/// recognized by what it says, and kept apart when that is not clear:
///
/// - Exercises by name and kind (timed or counted), or once renamed by the
///   workouts both have.
/// - Machines by name, at the same gym.
/// - Gyms see [_matchGyms].
/// - Splits by their whole plan, under this name or, once renamed, another.
/// - Workouts by start time, to the minute.
///
/// What looks like something here without being known to be it is a question
/// ([BackupMerge.questions]), which [choices] answers. A shared split always
/// is one, since a friend's plan is not a second copy of one's own.
BackupMerge planBackupMerge(
  Backup incoming,
  Backup current, {
  required FreeIds free,
  ImportChoices choices = const ImportChoices(),
}) {
  int nextId(Iterable<int> ids) => ids.fold(0, math.max) + 1;
  final shared = incoming.shared;
  final fresh = <ImportItem>[];
  final alike = <ImportItem>{};
  final needed = <ImportItem>{};

  // Workouts first: what they need comes along.
  final starts = {for (final s in current.sessions) _minute(s.startTime)};
  final hereAt = {
    for (final s in current.sessions.reversed) _minute(s.startTime): s,
  };
  final addedSessions = <WorkoutSession>[];
  final sharedSessions = <({WorkoutSession mine, WorkoutSession theirs})>[];
  var skippedSessions = 0;
  for (final session in incoming.sessions) {
    final minute = _minute(session.startTime);
    if (!starts.add(minute)) {
      skippedSessions++;
      // Of several in one minute, only the first ones are compared.
      if (hereAt.remove(minute) case final mine?) {
        sharedSessions.add((mine: mine, theirs: session));
      }
      continue;
    }
    final item = (kind: ImportKind.workout, id: session.id);
    fresh.add(item);
    if (!choices.leftOut.contains(item)) addedSessions.add(session);
  }

  // Exercises.
  var exerciseId = free.exercise;
  final exerciseByKind = <(String, bool), int>{};
  for (final e in current.exercises) {
    exerciseByKind.putIfAbsent(nameAndKind(e.title, e.timed), () => e.id);
  }
  final incomingNames = {
    for (final e in incoming.exercises) normalizedName(e.title),
  };
  final exerciseMap = <int, int>{};
  final newExercises = <Exercise>[];
  final numbers = <(String, int, bool), int>{};
  // Those here that one of the backup has by name are not asked about.
  final claimedExercises = {
    for (final e in incoming.exercises)
      ?matchExercise(
        e.title,
        e.timed,
        exerciseByKind,
        incomingNames,
        given: numbers,
      ).id,
  };
  final incomingById = {for (final e in incoming.exercises) e.id: e};
  late final similar = SimilarNames(current.exercises);
  late final bySets = _exercisesBySets(sharedSessions, incoming, current);
  final askedExercises = <int, ({Exercise mine, String name})>{};
  final renamed = <int, String>{};
  for (final exercise in incoming.exercises) {
    final match = matchExercise(
      exercise.title,
      exercise.timed,
      exerciseByKind,
      incomingNames,
      given: numbers,
    );
    if (match.id case final found?) {
      exerciseMap[exercise.id] = found;
      continue;
    }
    if (bySets[exercise.id] case final same? when claimedExercises.add(same)) {
      exerciseMap[exercise.id] = same;
      continue;
    }
    final item = (kind: ImportKind.exercise, id: exercise.id);
    final title = match.title;
    if (similar.of(exercise, taken: claimedExercises) case final mine?) {
      claimedExercises.add(mine.id);
      alike.add(item);
      if (choices.picks[item] == ImportPick.merge) {
        exerciseMap[exercise.id] = mine.id;
        askedExercises[exercise.id] = (mine: mine, name: mine.title);
        continue;
      }
      askedExercises[exercise.id] = (mine: mine, name: title);
    } else {
      fresh.add(item);
    }
    final copy = _copyExercise(exercise)
      ..id = exerciseId++
      ..title = title
      // Matched with the gyms below.
      ..machines = const []
      ..variants = const [];
    exerciseByKind[nameAndKind(title, copy.timed)] = copy.id;
    exerciseMap[exercise.id] = copy.id;
    newExercises.add(copy);
  }
  // Typed names last, when every other name is known.
  final typedNames = {
    for (final id in askedExercises.keys)
      id: ?choices.names[(kind: ImportKind.exercise, id: id)],
  };
  if (typedNames.isNotEmpty) {
    final copies = {for (final e in newExercises) e.id: e};
    final here = {for (final e in current.exercises) normalizedName(e.title)};
    final taken = {
      ...incomingNames,
      ...here,
      for (final e in newExercises) normalizedName(e.title),
    };
    for (final MapEntry(key: id, value: typed) in typedNames.entries) {
      final (:mine, :name) = askedExercises[id]!;
      if (typed == name) continue;
      taken.remove(normalizedName(name));
      // The one it has in the file is its own, when no other has it.
      final own = normalizedName(incomingById[id]!.title);
      if (!here.contains(own) &&
          incoming.exercises
                  .where((e) => normalizedName(e.title) == own)
                  .length ==
              1) {
        taken.remove(own);
      }
      final given = freeName(typed, taken);
      taken.add(normalizedName(given));
      askedExercises[id] = (mine: mine, name: given);
      if (copies[exerciseMap[id]] case final copy?) {
        copy.title = given;
      } else {
        renamed[mine.id] = given;
      }
    }
  }
  final matchedExercises =
      incoming.exercises.length -
      newExercises.length -
      askedExercises.keys
          .where((id) => exerciseMap[id] == askedExercises[id]!.mine.id)
          .length;

  // Gyms: which they are here. What they hold is added after the machines.
  final gymMatches = _matchGyms(incoming, current, exerciseMap);
  final matchedGyms = gymMatches.length;
  final askedGyms = <int, Gym>{};
  final leftOutGyms = <int>{};
  if (matchedGyms < incoming.gyms.length) {
    final claimed = {for (final gym in gymMatches.values) gym.id};
    final machineGyms = {
      for (final e in incoming.exercises)
        for (final machine in e.machines) (e.id, machine.id): machine.gymId,
    };
    final trainedAt = {
      for (final session in addedSessions) ...[
        session.gymId,
        for (final set in session.sets)
          machineGyms[(set.exerciseId, set.machineId)],
      ],
    };
    for (final gym in incoming.gyms) {
      if (gymMatches.containsKey(gym.id)) continue;
      final item = (kind: ImportKind.gym, id: gym.id);
      final name = _gymKey(gym);
      final mine = current.gyms
          .where((g) => !claimed.contains(g.id) && _gymKey(g) == name)
          .firstOrNull;
      if (mine == null) {
        fresh.add(item);
      } else {
        claimed.add(mine.id);
        alike.add(item);
      }
      if (trainedAt.contains(gym.id)) {
        needed.add(item);
      } else if (choices.leftOut.contains(item)) {
        leftOutGyms.add(gym.id);
        continue;
      }
      if (mine == null) continue;
      askedGyms[gym.id] = mine;
      if (choices.picks[item] == ImportPick.merge) gymMatches[gym.id] = mine;
    }
  }
  final gymMap = {for (final e in gymMatches.entries) e.key: e.value.id};
  var gymId = free.gym;
  for (final gym in incoming.gyms) {
    if (!leftOutGyms.contains(gym.id)) gymMap[gym.id] ??= gymId++;
  }

  // Machines: matched by name at the same gym, else added to the exercise
  // here with an id of its own.
  final merged = {
    for (final e in newExercises) e.id: e,
    for (final e in current.exercises) e.id: _copyExercise(e)..id = e.id,
  };
  final changed = {...renamed.keys};
  for (final MapEntry(key: id, value: name) in renamed.entries) {
    merged[id]!.title = name;
  }
  final machineMap = <(int, int), int>{};
  final variantMap = <(int, int), int>{};
  for (final exercise in incoming.exercises) {
    final target = merged[exerciseMap[exercise.id]]!;
    // A variant is the same one by its name. What is here without any is the
    // first one, as when one is added by hand.
    if (exercise.variants.isNotEmpty && target.variants.isEmpty) {
      final unnamedAt = {
        for (final session in current.sessions)
          if (session.sets.any(
            (set) => set.exerciseId == target.id && set.machineId == null,
          ))
            session.gymId,
      };
      if (target.machines.isNotEmpty || unnamedAt.isNotEmpty) {
        startVariants(
          target,
          unnamedAt: [
            for (final gymId in unnamedAt)
              if (gymId != null || current.gyms.isEmpty) gymId,
          ],
        );
      }
      changed.add(target.id);
    }
    for (final variant in exercise.variants) {
      final name = normalizedName(variant.name);
      final found = target.variants
          .where((other) => normalizedName(other.name) == name)
          .firstOrNull;
      if (found == null) changed.add(target.id);
      variantMap[(exercise.id, variant.id)] =
          found?.id ?? appendVariant(target, variant.name);
    }
    // The one that stands for sets without a machine comes first: here it
    // takes over the ones at the same gym.
    for (final machine in [
      ...exercise.machines.where((m) => m.earlier),
      ...exercise.machines.where((m) => !m.earlier),
    ]) {
      if (leftOutGyms.contains(machine.gymId)) continue;
      // One whose gym is gone stays at a gym that is not there.
      final gym = machine.gymId == null ? null : gymMap[machine.gymId] ?? -1;
      final variantId = variantMap[(exercise.id, machine.variantId)];
      final found = target.machines
          .where(
            (m) =>
                m.gymId == gym &&
                normalizedName(m.name) == normalizedName(machine.name) &&
                (m.name.isNotEmpty || m.variantId == variantId),
          )
          .firstOrNull;
      if (found != null) {
        machineMap[(exercise.id, machine.id)] = found.id;
        continue;
      }
      changed.add(target.id);
      if (machine.earlier &&
          !target.machines.any((m) => m.earlier && m.gymId == gym)) {
        final id = target.machines.fold(0, (id, m) => math.max(id, m.id)) + 1;
        target.machines = [
          ...target.machines,
          ExerciseMachine(
            id: id,
            name: machine.name,
            loading: machine.loading,
            gymId: gym,
            variantId: variantId,
            earlier: true,
          ),
        ];
        machineMap[(exercise.id, machine.id)] = id;
        continue;
      }
      final (:machines, :id) = withMachine(
        target.machines,
        name: machine.name,
        loading: machine.loading,
        gymId: gym,
        variantId: variantId,
        earlierSets:
            target.variants.isEmpty &&
            current.sessions.any(
              (session) =>
                  session.gymId == gym &&
                  session.sets.any(
                    (set) =>
                        set.exerciseId == target.id && set.machineId == null,
                  ),
            ),
      );
      target.machines = machines;
      machineMap[(exercise.id, machine.id)] = id;
    }
  }
  // A set from before its machines had names says which it was from now on:
  // here that may be another one.
  int? machineOf(int exerciseId, int? machineId, int? gymId) {
    final exercise = incomingById[exerciseId];
    if (exercise == null) return null;
    final slot = machineSlotOf(exercise, machineId: machineId, gymId: gymId);
    return machineMap[(exerciseId, slot.machineId)];
  }

  // Splits.
  PlannedExercise exerciseOf(int id) => switch (merged[id]) {
    final exercise? => (name: exercise.title, timed: exercise.timed),
    null => (name: unknownExerciseName, timed: false),
  };
  String? variantOf(int id, int variantId) => merged[id]?.variants
      .where((variant) => variant.id == variantId)
      .firstOrNull
      ?.name;
  var splitId = free.split;
  var splitOrder = nextId(current.splits.map((s) => s.order));
  final givenNumbers = <(String, int), int>{};
  final takenTitles = {for (final s in current.splits) normalizedName(s.title)};
  final splitMap = <int, int>{};
  // For a split already here: its day ids by the incoming ones.
  final dayMaps = <int, Map<int, int>>{};
  final newSplits = <WorkoutSplit>[];
  final changedSplits = <WorkoutSplit>[];
  final splitQuestions = <SplitQuestion>[];
  final leftOutSplits = <int>{};
  // The exercises of the file that what comes along names.
  final brought = {
    for (final session in addedSessions)
      for (final set in session.sets) set.exerciseId,
  };
  void bringRowsOf(WorkoutSplit split) => brought.addAll([
    for (final day in split.splitDays)
      for (final row in day.exercises) ?row.exerciseId,
  ]);
  var skippedSplits = 0;
  void useStored(WorkoutSplit split, WorkoutSplit stored) {
    splitMap[split.id] = stored.id;
    final days = _byOrder(stored.splitDays);
    dayMaps[split.id] = {
      for (final (i, day) in _byOrder(split.splitDays).indexed)
        day.id: days[i].id,
    };
    skippedSplits++;
  }

  final planned = <_PlannedSplit>[
    for (final split in incoming.splits)
      (
        split: split,
        days: _remapDays(split.splitDays, exerciseMap, variantMap),
      ),
  ];
  bool samePlan(WorkoutSplit here, _PlannedSplit other) =>
      here.description.trim() == other.split.description.trim() &&
      _sameDays(here.splitDays, other.days);
  // Those under their own name first, so a renamed one cannot take theirs.
  final claimed = <int>{};
  for (final entry in shared ? const <_PlannedSplit>[] : planned) {
    final name = normalizedName(entry.split.title);
    for (final s in current.splits) {
      if (normalizedName(s.title) == name && samePlan(s, entry)) {
        useStored(entry.split, s);
        claimed.add(s.id);
        break;
      }
    }
  }
  for (final entry in planned) {
    final split = entry.split;
    if (splitMap.containsKey(split.id)) continue;
    final name = normalizedName(split.title);
    final item = (kind: ImportKind.split, id: split.id);
    // Twice in this backup: it goes where the first one went.
    final twin = planned
        .where(
          (other) =>
              !shared &&
              (splitMap.containsKey(other.split.id) ||
                  leftOutSplits.contains(other.split.id)) &&
              normalizedName(other.split.title) == name &&
              other.split.description.trim() == split.description.trim() &&
              _sameDays(other.days, entry.days),
        )
        .firstOrNull;
    if (twin != null) {
      if (leftOutSplits.contains(twin.split.id)) continue;
      splitMap[split.id] = splitMap[twin.split.id]!;
      final days = _byOrder(twin.split.splitDays);
      final went = dayMaps[twin.split.id];
      dayMaps[split.id] = {
        for (final (i, day) in _byOrder(split.splitDays).indexed)
          day.id: ?(went == null ? days[i].id : went[days[i].id]),
      };
      skippedSplits++;
      continue;
    }
    // Renamed: numbered by an earlier add, or by hand. Blank plans are all
    // alike, so one of those says nothing.
    final samePlans = [
      for (final s in current.splits)
        if (!claimed.contains(s.id) && samePlan(s, entry)) s,
    ];
    final renamed =
        samePlans
            .where(
              (s) =>
                  normalizedName(s.title) == name ||
                  _isNumbered(s.title, split.title),
            )
            .firstOrNull ??
        (entry.days.any((d) => d.exercises.isNotEmpty)
            ? samePlans.firstOrNull
            : null);
    if (renamed != null && !shared) {
      useStored(split, renamed);
      claimed.add(renamed.id);
      continue;
    }
    final mine =
        renamed ??
        current.splits
            .where(
              (s) => !claimed.contains(s.id) && normalizedName(s.title) == name,
            )
            .firstOrNull;
    final leftOut = choices.leftOut.contains(item);
    if (mine == null) {
      fresh.add(item);
      if (leftOut) {
        leftOutSplits.add(split.id);
        continue;
      }
    } else {
      claimed.add(mine.id);
      final comparison = compareSplits(
        mine,
        WorkoutSplit(
          title: split.title,
          description: split.description,
          splitDays: entry.days,
        ),
        sides: choices.sides[item] ?? const {},
        exerciseOf: exerciseOf,
        variantOf: variantOf,
      );
      // Nothing to tell them apart by that a person could choose.
      if (comparison.isSame && !shared) {
        splitMap[split.id] = mine.id;
        dayMaps[split.id] = comparison.mine.dayIds;
        skippedSplits++;
        continue;
      }
      alike.add(item);
      if (leftOut) {
        leftOutSplits.add(split.id);
        continue;
      }
      final options = SplitQuestion.optionsOf(comparison);
      final picked = choices.picks[item];
      final pick = options.contains(picked)
          ? picked!
          // Merged where only the order differs, it stays as it is. And what
          // a backup has no more of than is here is not worth a second split.
          : picked != null ||
                comparison.isSame ||
                !shared && comparison.bringsNothing
          ? ImportPick.mine
          : ImportPick.keepBoth;
      final version = switch (pick) {
        ImportPick.mine => comparison.mine,
        ImportPick.merge => comparison.merged,
        ImportPick.theirs => comparison.replaced,
        ImportPick.keepBoth => null,
      };
      final typed = choices.names[item];
      final String title;
      if (version == null) {
        title = freeName(typed ?? split.title, takenTitles);
      } else if (pick == ImportPick.merge && typed != null) {
        takenTitles.remove(normalizedName(mine.title));
        title = version.split.title = freeName(typed, takenTitles);
        takenTitles.add(normalizedName(title));
      } else {
        title = mine.title;
      }
      splitQuestions.add(
        SplitQuestion(
          id: split.id,
          pick: pick,
          mine: mine,
          title: split.title,
          name: title,
          comparison: comparison,
        ),
      );
      if (version != null) {
        splitMap[split.id] = mine.id;
        dayMaps[split.id] = version.dayIds;
        if (pick != ImportPick.mine) {
          changedSplits.add(version.split);
          bringRowsOf(split);
        }
        continue;
      }
    }
    final title = freeName(
      mine == null ? split.title : splitQuestions.last.name,
      takenTitles,
      given: givenNumbers,
    );
    takenTitles.add(normalizedName(title));
    final copy = WorkoutSplit(
      title: title,
      description: split.description,
      splitDays: entry.days,
      order: splitOrder++,
      lastDayId: split.lastDayId,
    )..id = splitId++;
    splitMap[split.id] = copy.id;
    newSplits.add(copy);
    bringRowsOf(split);
  }

  // Workouts.
  var sessionId = nextId(current.sessions.map((s) => s.id));
  // An exercise the backup names but does not hold keeps its sets, under an
  // id of its own that no exercise here has: the one it got the last time,
  // when a workout tells.
  final unlisted = {
    for (final MapEntry(key: id, value: same) in bySets.entries)
      if (!exerciseMap.containsKey(id)) id: same,
  };
  WorkoutSet setOf(WorkoutSet set, int? gymId) => WorkoutSet(
    exerciseId:
        exerciseMap[set.exerciseId] ??
        (unlisted[set.exerciseId] ??= exerciseId++),
    weight: set.weight,
    reps: set.reps,
    type: set.type,
    order: set.order,
    rpe: set.rpe,
    loggedAt: set.loggedAt,
    restBeforeSeconds: set.restBeforeSeconds,
    note: set.note,
    noteNextTime: set.noteNextTime,
    machineId: machineOf(set.exerciseId, set.machineId, gymId),
  );
  final known = {...unlisted, ...exerciseMap};
  final newSessions = [
    for (final session in addedSessions)
      WorkoutSession(
        title: session.title,
        startTime: session.startTime,
        endTime: session.endTime,
        gymId: gymMap[session.gymId],
        splitId: splitMap[session.splitId],
        splitDayId: switch (dayMaps[session.splitId]) {
          // A day deleted before the backup was made names none here.
          final days? => days[session.splitDayId],
          null =>
            splitMap.containsKey(session.splitId) ? session.splitDayId : null,
        },
        sets: [for (final set in session.sets) setOf(set, session.gymId)],
      )..id = sessionId++,
  ];
  final changedSessions = <WorkoutSession>[];
  final workoutQuestions = <WorkoutQuestion>[];
  for (final (:mine, :theirs) in sharedSessions) {
    final item = (kind: ImportKind.workout, id: theirs.id);
    final loggedHere = {for (final set in mine.sets) set.exerciseId};
    late final loggedThere = {
      for (final set in theirs.sets) known[set.exerciseId],
    };
    // Whether its sets may be the ones logged here under an exercise the file
    // does not know: kept apart, renamed or gone since. One set that is the
    // same is enough to say so: taken as missing, they would be here twice.
    bool mayBeHere(int id) =>
        !loggedHere.contains(known[id]) &&
        mine.sets.any(
          (here) =>
              !loggedThere.contains(here.exerciseId) &&
              theirs.sets.any(
                (set) => set.exerciseId == id && sameNumbers(here, set),
              ),
        );
    final apart = <int, bool>{};
    final comparison = compareSets(
      mine.sets,
      theirs.sets,
      idOf: (id) => (apart[id] ??= mayBeHere(id)) ? null : known[id],
      exerciseOf: exerciseOf,
      theirsUnlessChosen: choices.picks[item] == ImportPick.theirs,
      sides: choices.sides[item] ?? const {},
    );
    if (comparison.lines.isEmpty) continue;
    alike.add(item);
    if (choices.leftOut.contains(item)) continue;
    workoutQuestions.add(
      WorkoutQuestion(
        id: theirs.id,
        // Chosen line by line, all of one side is that side.
        pick: comparison.lines.every((line) => line.takesTheirs)
            ? ImportPick.theirs
            : ImportPick.mine,
        mine: mine,
        lines: comparison.lines,
        same: comparison.same,
      ),
    );
    if (comparison.lines.any((line) => line.takesTheirs)) {
      brought.addAll([
        for (final line in comparison.lines)
          if (line.takesTheirs) line.theirs.exerciseId,
      ]);
      changedSessions.add(
        withSetsOf(
          mine,
          comparison.lines,
          setOf: (set) => setOf(set, theirs.gymId),
        ),
      );
    }
  }
  workoutQuestions.sort((a, b) => b.mine.startTime.compareTo(a.mine.startTime));

  // An exercise that was left out comes only when something of the file needs
  // it, and so does any exercise of a shared split.
  final used = {
    for (final split in [...newSplits, ...changedSplits])
      for (final day in split.splitDays)
        for (final row in day.exercises) ?row.exerciseId,
    for (final session in [...newSessions, ...changedSessions])
      for (final set in session.sets) set.exerciseId,
  };
  final unused = {
    for (final e in newExercises)
      if (!used.contains(e.id)) e.id,
  };
  final dropped = <int>{};
  for (final exercise in incoming.exercises) {
    final item = (kind: ImportKind.exercise, id: exercise.id);
    final id = exerciseMap[exercise.id]!;
    if (used.contains(id) && brought.contains(exercise.id)) {
      needed.add(item);
      continue;
    }
    if (!shared && !choices.leftOut.contains(item)) continue;
    final asked = askedExercises.remove(exercise.id);
    if (asked != null && asked.mine.id == id) {
      // Merged with one that does not come: the one here stays as it is, and
      // no line of a split may show the name that was typed for it.
      if (renamed.containsKey(id)) {
        return planBackupMerge(
          incoming,
          current,
          free: free,
          choices: choices.withName(item, ''),
        );
      }
      merged[id] = _copyExercise(asked.mine)..id = id;
      changed.remove(id);
      exerciseMap.remove(exercise.id);
    } else if (unused.contains(id)) {
      dropped.add(id);
      exerciseMap.remove(exercise.id);
    }
  }
  newExercises.removeWhere((e) => dropped.contains(e.id));
  final gyms = _mergeGyms(
    incoming,
    current,
    exerciseMap,
    matches: gymMatches,
    ids: gymMap,
    names: {
      for (final id in askedGyms.keys)
        id: ?choices.names[(kind: ImportKind.gym, id: id)],
    },
    setupMachineOf: (setup, gymId) => setupIdOf(
      machineById(
        merged[exerciseMap[setup.exerciseId]]!,
        machineOf(setup.exerciseId, setup.machineId, gymId),
      ),
    ),
  );

  final gymNames = {
    for (final gym in [...current.gyms, ...gyms.updated, ...gyms.added])
      gym.id: gym.name,
  };
  final gymsThere = {for (final g in incoming.gyms) g.id: g};
  ({int workouts, DateTime? last}) useOf(Backup backup, int gymId) {
    final times = [
      for (final s in backup.sessions)
        if (s.gymId == gymId) s.startTime,
    ];
    return (workouts: times.length, last: _latest(times));
  }

  final asked = askedExercises.entries;
  final myUses = _exerciseUses(current, {for (final e in asked) e.value.mine});
  final theirUses = _exerciseUses(incoming, {
    for (final e in asked) incomingById[e.key]!,
  });
  final questions = <ImportQuestion>[
    for (final MapEntry(key: id, value: mine) in askedGyms.entries)
      GymQuestion(
        id: id,
        pick: gymMatches.containsKey(id)
            ? ImportPick.merge
            : ImportPick.keepBoth,
        mine: mine,
        theirs: gymsThere[id]!,
        name: gymNames[gymMap[id]]!,
        myUse: useOf(current, mine.id),
        theirUse: useOf(incoming, id),
      ),
    for (final MapEntry(key: id, value: (:mine, :name)) in asked)
      ExerciseQuestion(
        id: id,
        pick: exerciseMap[id] == mine.id
            ? ImportPick.merge
            : ImportPick.keepBoth,
        mine: mine,
        theirs: incomingById[id]!,
        name: name,
        myUse: myUses[mine.id]!,
        theirUse: theirUses[id]!,
      ),
    ...splitQuestions,
    ...workoutQuestions,
  ];

  return BackupMerge(
    exercises: newExercises,
    changedExercises: [
      for (final e in current.exercises)
        if (changed.contains(e.id)) merged[e.id]!,
    ],
    gyms: gyms.added,
    updatedGyms: gyms.updated,
    numberedGyms: gyms.numbered,
    splits: newSplits,
    sessions: newSessions,
    changedSplits: changedSplits,
    changedSessions: changedSessions,
    skippedSessions: skippedSessions,
    skippedSplits: skippedSplits,
    questions: questions,
    fresh: fresh,
    alike: alike,
    needed: needed,
    already: {
      ImportKind.gym: matchedGyms,
      ImportKind.exercise: matchedExercises,
      ImportKind.split: skippedSplits,
      ImportKind.workout:
          skippedSessions -
          alike.where((item) => item.kind == ImportKind.workout).length,
    },
    exerciseIds: exerciseMap,
    variantIds: variantMap,
    splitIds: splitMap,
  );
}

DateTime? _latest(Iterable<DateTime> times) =>
    times.isEmpty ? null : times.reduce((a, b) => a.isAfter(b) ? a : b);

/// What each of [exercises] was logged with in [backup], by its id.
Map<int, ExerciseUse> _exerciseUses(Backup backup, Set<Exercise> exercises) {
  final uses = <int, ExerciseUse>{
    for (final e in exercises) e.id: (sets: 0, best: null, last: null),
  };
  if (uses.isEmpty) return uses;
  final timed = {for (final e in exercises) e.id: e.timed};
  for (final session in backup.sessions) {
    for (final set in session.sets) {
      final use = uses[set.exerciseId];
      if (use == null || set.isWarmup) continue;
      final best = use.best;
      final held = timed[set.exerciseId]!;
      final better =
          best == null ||
          (held
              ? set.reps > best.reps
              : set.weight > best.weight ||
                    set.weight == best.weight && set.reps > best.reps);
      uses[set.exerciseId] = (
        sets: use.sets + 1,
        best: better ? set : best,
        last: _latest([?use.last, session.startTime]),
      );
    }
  }
  return uses;
}

/// The exercises of [incoming] that were renamed here, or merged into another
/// one: [current] has their sets, just the same, under one other exercise.
/// One that neither holds is told by its sets too.
Map<int, int> _exercisesBySets(
  List<({WorkoutSession mine, WorkoutSession theirs})> sessions,
  Backup incoming,
  Backup current,
) {
  final found = <int, Set<int>>{};
  for (final (:mine, :theirs) in sessions) {
    if (mine.sets.length != theirs.sets.length) continue;
    final same = [
      for (final (i, set) in theirs.sets.indexed)
        sameNumbers(set, mine.sets[i]),
    ];
    if (same.contains(false)) continue;
    for (final (i, set) in theirs.sets.indexed) {
      (found[set.exerciseId] ??= {}).add(mine.sets[i].exerciseId);
    }
  }
  final here = {for (final e in current.exercises) e.id: e.timed};
  final there = {for (final e in incoming.exercises) e.id: e.timed};
  return {
    for (final MapEntry(key: id, value: ids) in found.entries)
      if (ids.length == 1 && here[ids.single] == there[id]) id: ids.single,
  };
}

/// Clipped as a stored name is, so a longer one in a file still matches.
String _gymKey(Gym gym) =>
    normalizedName(clipText(gym.name, maxNameLength).trim());

typedef _PlannedSplit = ({WorkoutSplit split, List<WorkoutSplitDay> days});

/// Which gym here each of [incoming]'s is, by its id there. One left out is
/// new. Two never share one.
///
/// A gym is one here when the workouts already here say so, under any name.
/// Without that, one of its name and description is it. Then the only gym of
/// a name on each side is the same one, unless both are described and
/// differently. Of several with a name, the descriptions must agree, and no
/// workouts be at either, or one of the two hold nothing, or both the same
/// setups and marks.
Map<int, Gym> _matchGyms(
  Backup incoming,
  Backup current,
  Map<int, int> exerciseMap,
) {
  final gymAt = {
    for (final s in current.sessions) _minute(s.startTime): ?s.gymId,
  };
  final here = {for (final g in current.gyms) g.id: g};
  final matches = <int, Gym>{};
  final claimed = <int>{};

  // How many of each incoming gym's workouts are at which gym here.
  final shared = <int, Map<int, int>>{};
  final workouts = <int, int>{};
  for (final session in incoming.sessions) {
    final from = session.gymId;
    if (from == null) continue;
    workouts[from] = (workouts[from] ?? 0) + 1;
    final to = gymAt[_minute(session.startTime)];
    if (!here.containsKey(to)) continue;
    (shared[from] ??= {}).update(to!, (n) => n + 1, ifAbsent: () => 1);
  }
  int most(Gym gym) => shared[gym.id]?.values.fold<int>(0, math.max) ?? 0;
  bool named(Gym other, Gym gym) =>
      _gymKey(other) == _gymKey(gym) || _isNumbered(other.name, gym.name);
  for (final gym in [...incoming.gyms]..sort((a, b) => most(b) - most(a))) {
    final counts = shared[gym.id];
    if (counts == null) continue;
    // Most shared first. The name counts among all of them: most may have
    // been moved to another gym since.
    final sharing = [
      for (final entry in counts.entries)
        if (!claimed.contains(entry.key)) entry,
    ]..sort((a, b) => b.value - a.value);
    var match = sharing
        .map((e) => here[e.key]!)
        .where((g) => named(g, gym))
        .firstOrNull;
    // Renamed here: only when its shared workouts all agree and are no
    // minority, so one moved to another gym does not take the rest along.
    if (match == null &&
        counts.length == 1 &&
        most(gym) * 2 >= workouts[gym.id]!) {
      match = sharing.map((e) => here[e.key]!).firstOrNull;
    }
    if (match == null) continue;
    matches[gym.id] = match;
    claimed.add(match.id);
  }

  final trained = {for (final s in current.sessions) ?s.gymId};
  Set<Object> marks(Gym gym, int? Function(int id) idHere) => {
    for (final s in gym.machineSetups) ('setup', idHere(s.exerciseId), s.note),
    for (final id in gym.unavailableExercises) ('missing', idHere(id)),
  };
  String about(Gym gym) => (gym.description ?? '').trim();
  List<Gym> called(List<Gym> gyms, String name) => [
    for (final g in gyms)
      if (_gymKey(g) == name) g,
  ];
  // The gyms here [gym] can be by its name.
  List<Gym> namesakes(Gym gym) {
    final plain = called(current.gyms, _gymKey(gym));
    return [
      ...plain,
      // "Fitness 24" is a numbered "Fitness" only beside a "Fitness".
      if (plain.isNotEmpty)
        ...current.gyms.where((g) => _isNumbered(g.name, gym.name)),
    ];
  }

  // The same description says which one, whatever each holds by now.
  for (final gym in incoming.gyms) {
    if (matches.containsKey(gym.id) || about(gym).isEmpty) continue;
    for (final other in namesakes(gym)) {
      if (claimed.contains(other.id) || about(other) != about(gym)) continue;
      matches[gym.id] = other;
      claimed.add(other.id);
      break;
    }
  }
  for (final gym in incoming.gyms) {
    if (matches.containsKey(gym.id)) continue;
    final name = _gymKey(gym);
    final ours = called(current.gyms, name);
    if (ours.length != 1 || called(incoming.gyms, name).length != 1) continue;
    final other = ours.single;
    if (claimed.contains(other.id) ||
        (about(gym).isNotEmpty &&
            about(other).isNotEmpty &&
            about(gym) != about(other))) {
      continue;
    }
    matches[gym.id] = other;
    claimed.add(other.id);
  }

  bool same(Gym gym, Gym other) {
    if (about(gym) != about(other)) return false;
    final theirs = marks(gym, (id) => exerciseMap[id]);
    final ours = marks(other, (id) => id);
    return (!workouts.containsKey(gym.id) && !trained.contains(other.id)) ||
        (theirs.isEmpty && !workouts.containsKey(gym.id)) ||
        (ours.isEmpty && !trained.contains(other.id)) ||
        (theirs.isNotEmpty &&
            theirs.length == ours.length &&
            theirs.containsAll(ours));
  }

  for (final gym in incoming.gyms) {
    if (matches.containsKey(gym.id)) continue;
    for (final other in namesakes(gym)) {
      if (claimed.contains(other.id) || !same(gym, other)) continue;
      matches[gym.id] = other;
      claimed.add(other.id);
      break;
    }
  }
  return matches;
}

/// [incoming]'s gyms added to [current]'s: new ones, and what a gym already
/// here lacks. What it has stays.
///
/// No ratio is copied: the refresh that follows an add works every one out
/// from the workouts, against the home gym here.
({List<Gym> added, List<Gym> updated, List<String> numbered}) _mergeGyms(
  Backup incoming,
  Backup current,
  Map<int, int> exerciseMap, {
  required Map<int, Gym> matches,
  required Map<int, int> ids,
  required Map<int, String> names,
  required int? Function(GymMachineSetup setup, int gymId) setupMachineOf,
}) {
  final added = <Gym>[];
  final updated = <Gym>[];
  final numbered = <String>[];
  final taken = {for (final g in current.gyms) normalizedName(g.name)};
  var order = current.gyms.fold(0, (last, g) => math.max(last, g.order)) + 1;
  for (final gym in incoming.gyms) {
    // Left out.
    if (!ids.containsKey(gym.id)) continue;
    final match = matches[gym.id];
    final setups = [...?match?.machineSetups];
    final unavailable = [...?match?.unavailableExercises];
    final typed = names[gym.id];
    var changed = match != null && typed != null && typed != match.name;
    for (final setup in gym.machineSetups) {
      final exercise = exerciseMap[setup.exerciseId];
      if (exercise == null) continue;
      final machine = setupMachineOf(setup, gym.id);
      if (setups.any(
        (s) => s.exerciseId == exercise && s.machineId == machine,
      )) {
        continue;
      }
      setups.add(
        GymMachineSetup(
          exerciseId: exercise,
          note: setup.note,
          machineId: machine,
        ),
      );
      changed = true;
    }
    for (final missing in gym.unavailableExercises) {
      final exercise = exerciseMap[missing];
      if (exercise == null || unavailable.contains(exercise)) continue;
      unavailable.add(exercise);
      changed = true;
    }
    if (match != null &&
        (match.description ?? '').trim().isEmpty &&
        (gym.description ?? '').trim().isNotEmpty) {
      changed = true;
    }
    if (match != null && !changed) continue;
    if (match != null && typed != null) {
      taken.remove(normalizedName(match.name));
    }
    final name = typed == null && match != null
        ? match.name
        : freeName(typed ?? gym.name, taken);
    if (match == null && name != clipText(gym.name, maxNameLength).trim()) {
      numbered.add(name);
    }
    taken.add(normalizedName(name));
    final merged = Gym(
      name: name,
      description: match == null || (match.description ?? '').trim().isEmpty
          ? gym.description
          : match.description,
      // A new one never takes over as the primary gym.
      isPrimary: match?.isPrimary ?? (current.gyms.isEmpty && gym.isPrimary),
      order: match?.order ?? order++,
      perExerciseMultipliers: [...?match?.perExerciseMultipliers],
      machineSetups: setups,
      unavailableExercises: unavailable,
    )..id = ids[gym.id]!;
    (match == null ? added : updated).add(merged);
  }
  return (added: added, updated: updated, numbered: numbered);
}

/// Whether [title] is [name] numbered by [freeName], which clips a long name
/// to make room for the number.
bool _isNumbered(String title, String name) {
  final other = normalizedName(title);
  final space = other.lastIndexOf(' ');
  if (space < 0 || int.tryParse(other.substring(space + 1)) == null) {
    return false;
  }
  final base = clipText(
    clipText(name, maxNameLength).trim(),
    maxNameLength - (other.length - space),
  );
  return other.substring(0, space) == normalizedName(base);
}

int _minute(DateTime time) =>
    time.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;

List<WorkoutSplitDay> _remapDays(
  List<WorkoutSplitDay> days,
  Map<int, int> exerciseMap,
  Map<(int, int), int> variantMap,
) => [
  for (final day in days)
    WorkoutSplitDay(
      id: day.id,
      title: day.title,
      description: day.description,
      order: day.order,
      exercises: keptExerciseRows([
        for (final item in day.exercises)
          ExerciseItem(
            // Null for an exercise that is in no library: dropped below.
            exerciseId: exerciseMap[item.exerciseId],
            variantId: variantMap[(item.exerciseId, item.variantId)],
            pattern: item.pattern,
            restSeconds: item.restSeconds,
            supersetWithNext: item.supersetWithNext,
            sets: [
              for (final set in item.sets)
                PlannedSet(
                  order: set.order,
                  minReps: set.minReps,
                  maxReps: set.maxReps,
                  isWarmup: set.isWarmup,
                  instructions: set.instructions,
                ),
            ],
          ),
      ], keeps: (row) => row.pattern != null || row.exerciseId != null),
    ),
];

bool _sameDays(List<WorkoutSplitDay> a, List<WorkoutSplitDay> b) {
  if (a.length != b.length) return false;
  final left = _byOrder(a);
  final right = _byOrder(b);
  for (var i = 0; i < left.length; i++) {
    if (!splitDayPlanEquals(left[i], right[i])) return false;
  }
  return true;
}

List<WorkoutSplitDay> _byOrder(List<WorkoutSplitDay> days) =>
    [...days]..sort((x, y) => x.order.compareTo(y.order));

Exercise _copyExercise(Exercise e) => Exercise(
  title: e.title,
  description: e.description,
  primaryMuscle: [...e.primaryMuscle],
  secondaryMuscle: e.secondaryMuscle == null ? null : [...e.secondaryMuscle!],
  equipment: [...e.equipment],
  movementPatterns: [...e.movementPatterns],
  timed: e.timed,
  machines: [
    for (final machine in e.machines)
      ExerciseMachine(
        id: machine.id,
        name: machine.name,
        loading: machine.loading,
        gymId: machine.gymId,
        variantId: machine.variantId,
        earlier: machine.earlier,
        isBaseline: machine.isBaseline,
        factor: machine.factor,
        samples: machine.samples,
        spread: machine.spread,
      ),
  ],
  variants: [
    for (final variant in e.variants)
      ExerciseVariant(id: variant.id, name: variant.name),
  ],
);

// -- JSON ---------------------------------------------------------------------

String _time(DateTime time) => time.toUtc().toIso8601String();

/// A time, brought to the nearest one a phone's clock can show.
DateTime _parseTime(Object? json) {
  if (json is! String) throw const FormatException('time');
  final time = DateTime.parse(json);
  if (isPhoneTime(time)) return time.toLocal();
  return (time.isBefore(firstPhoneTime) ? firstPhoneTime : lastPhoneTime)
      .toLocal();
}

const _newer = BackupException(
  'This backup was made by a newer version of Tracker. Update the app to '
  'restore it.',
);

/// One of the backup's collections, which every backup has.
List<Object?> _section(Object? json) =>
    json is List ? json : throw const FormatException('section');

void _checkIds(Iterable<int> ids) {
  final seen = <int>{};
  if (!ids.every(seen.add)) throw const FormatException('duplicate id');
}

List<Object?> _list(Object? json) {
  if (json == null) return const [];
  if (json is! List) throw const FormatException('list');
  return json;
}

Map<dynamic, dynamic> _map(Object? json) =>
    json is Map ? json : throw const FormatException('object');

/// Ids from here on leave no room: the next one is the highest plus one. They
/// are read as others and not refused, or the app's own next backup could be.
const _highIds = 1 << 62;

int _int(Object? json) => switch (json) {
  final int number when number < _highIds => number,
  final int number => _freeId(number),
  _ => throw const FormatException('int'),
};

/// The id of an exercise. In a running workout one below 1 stands for a
/// movement.
int _exerciseId(Object? json) {
  final id = _int(json);
  return id < 1 ? _freeId(id) : id;
}

/// What an [id] the app cannot use is read as, the same wherever the file
/// names it: far past every real one, with room for those to come.
int _freeId(int id) => (1 << 52) + id % (1 << 40);

int? _intOrNull(Object? json) => json == null ? null : _int(json);

/// A row's own rest, no longer than one can be set to: a timer cannot count
/// the seconds a file can spell.
int? _restOrNull(Object? json) {
  final rest = _intOrNull(json);
  return rest == null ? null : math.min(rest, maxRestSeconds);
}

/// The settings as the file has them, naming records by the ids those are read
/// under. What is malformed is left to the settings, which skip it.
Map<String, dynamic> _settingsFrom(Map<dynamic, dynamic> json) {
  int? idOr(Object? id, int Function(Object?) read) =>
      id is int ? read(id) : null;
  return {
    ...json.cast<String, dynamic>(),
    'currentSplitId': ?idOr(json['currentSplitId'], _int),
    if (json['splitsUsedAt'] case final Map<dynamic, dynamic> used)
      'splitsUsedAt': {
        for (final MapEntry(:key, :value) in used.entries)
          '${idOr(int.tryParse('$key'), _int) ?? key}': value,
      },
    if (json['graphs'] case final List<dynamic> graphs)
      'graphs': [
        for (final graph in graphs)
          if (graph is Map)
            {
              ...graph,
              'exerciseId': ?idOr(graph['exerciseId'], _exerciseId),
              'variantId': ?idOr(graph['variantId'], _int),
            }
          else
            graph,
      ],
  };
}

double _double(Object? json) =>
    json is num ? json.toDouble() : throw const FormatException('number');

double? _doubleOrNull(Object? json) => json == null ? null : _double(json);

String _string(Object? json) =>
    json is String ? wellFormed(json) : throw const FormatException('string');

bool _bool(Object? json) => json == true;

/// Each once: a file can name one a hundred thousand times.
List<T> _enums<T extends Enum>(Object? json, List<T> values) => {
  for (final name in _list(json))
    ?values.where((v) => v.name == name).firstOrNull,
}.toList();

Map<String, dynamic> _exerciseJson(Exercise e) => {
  'id': e.id,
  'title': e.title,
  'description': e.description,
  'primaryMuscles': [for (final m in e.primaryMuscle) m.name],
  'secondaryMuscles': [for (final m in e.secondaryMuscle ?? <Muscle>[]) m.name],
  'equipment': [for (final q in e.equipment) q.name],
  'movements': [for (final m in e.movementPatterns) m.name],
  'timed': e.timed,
  // How they compare is worked out again from the workouts.
  'machines': [
    for (final m in e.machines)
      {
        'id': m.id,
        'name': m.name,
        'loading': m.loading?.name,
        'gymId': m.gymId,
        'variantId': m.variantId,
        'earlier': m.earlier,
      },
  ],
  'variants': [
    for (final v in e.variants) {'id': v.id, 'name': v.name},
  ],
};

Exercise _exerciseFrom(Object? json) {
  final map = _map(json);
  final movements = _enums(map['movements'], MovementPattern.values);
  // Repaired, never refused: logged sets point at it.
  final muscles = exerciseMuscles(
    _enums(map['primaryMuscles'], Muscle.values),
    _enums(map['secondaryMuscles'], Muscle.values),
    movements,
  );
  return Exercise(
    title: _clipped(map['title'], maxNameLength),
    description: map['description'] == null
        ? null
        : _clipped(map['description'], maxDescriptionLength),
    primaryMuscle: muscles.primary,
    secondaryMuscle: muscles.secondary.isEmpty ? null : muscles.secondary,
    equipment: exerciseEquipment(_enums(map['equipment'], Equipment.values)),
    movementPatterns: movements,
    timed: _bool(map['timed']),
    machines: [
      for (final m in _list(map['machines']).map(_map))
        ExerciseMachine(
          id: _int(m['id']),
          name: _clipped(m['name'], maxNameLength),
          loading: _enums([m['loading']], MachineLoading.values).firstOrNull,
          gymId: _intOrNull(m['gymId']),
          variantId: _intOrNull(m['variantId']),
          earlier: _bool(m['earlier']),
        ),
    ],
    variants: [
      for (final v in _list(map['variants']).map(_map))
        ExerciseVariant(
          id: _int(v['id']),
          name: _clipped(v['name'], maxNameLength),
        ),
    ],
  )..id = _exerciseId(map['id']);
}

Map<String, dynamic> _gymJson(Gym g) => {
  'id': g.id,
  'name': g.name,
  'description': g.description,
  'isPrimary': g.isPrimary,
  'order': g.order,
  'machineFactors': [
    for (final m in g.perExerciseMultipliers)
      {
        'exerciseId': m.exerciseId,
        'multiplier': m.multiplier,
        'samples': m.samples,
        'spread': m.spread,
      },
  ],
  'machineSetups': [
    for (final s in g.machineSetups)
      {'exerciseId': s.exerciseId, 'note': s.note, 'machineId': s.machineId},
  ],
  'unavailableExercises': [...g.unavailableExercises],
};

Gym _gymFrom(Object? json) {
  final map = _map(json);
  return Gym(
    name: _clipped(map['name'], maxNameLength),
    description: _clippedOrNull(map['description'], maxDescriptionLength),
    isPrimary: _bool(map['isPrimary']),
    order: _intOrNull(map['order']) ?? -1,
    perExerciseMultipliers: [
      for (final m in _list(map['machineFactors']).map(_map))
        // A factor outside the limit is left out, so nothing converts by it.
        if (isPlausibleFactor(_doubleOrNull(m['multiplier']) ?? 1))
          GymExerciseMultiplier(
            exerciseId: _exerciseId(m['exerciseId']),
            multiplier: _doubleOrNull(m['multiplier']) ?? 1,
            samples: _intOrNull(m['samples']) ?? 0,
            // 1e999 reads as infinity, which no export could write again.
            spread: switch (_doubleOrNull(m['spread'])) {
              final spread? when spread.isFinite => spread,
              _ => 0,
            },
          ),
    ],
    machineSetups: [
      for (final s in _list(map['machineSetups']).map(_map))
        GymMachineSetup(
          exerciseId: _exerciseId(s['exerciseId']),
          note: _clippedOrNull(s['note'], maxDescriptionLength) ?? '',
          machineId: _intOrNull(s['machineId']),
        ),
    ],
    unavailableExercises: [
      for (final id in _list(map['unavailableExercises'])) _exerciseId(id),
    ],
  )..id = _int(map['id']);
}

Map<String, dynamic> _splitJson(WorkoutSplit s) => {
  'id': s.id,
  'title': s.title,
  'description': s.description,
  'order': s.order,
  'lastDayId': s.lastDayId,
  'days': [
    for (final day in s.splitDays)
      {
        'id': day.id,
        'title': day.title,
        'description': day.description,
        'order': day.order,
        'exercises': [
          for (final item in day.exercises)
            {
              'exerciseId': item.exerciseId,
              'variantId': item.variantId,
              'movement': item.pattern?.name,
              'order': item.order,
              'restSeconds': item.restSeconds,
              'supersetWithNext': item.supersetWithNext,
              'sets': [
                for (final set in item.sets)
                  {
                    'order': set.order,
                    'minReps': set.minReps,
                    'maxReps': set.maxReps,
                    'warmup': set.isWarmup,
                    'instructions': set.instructions,
                  },
              ],
            },
        ],
      },
  ],
};

/// A name or text of a plan, cut to the [max] the editor takes.
String _clipped(Object? json, int max) =>
    clipText(_string(json), max).trimRight();

String? _clippedOrNull(Object? json, int max) =>
    json == null ? null : _clipped(json, max);

/// A split, with what is past the plan limits cut or brought back to them:
/// a backup is never refused for the size of its plan.
WorkoutSplit _splitFrom(Object? json) {
  final map = _map(json);
  return WorkoutSplit(
    title: _clipped(map['title'], maxNameLength),
    description: _clipped(map['description'] ?? '', maxDescriptionLength),
    order: _intOrNull(map['order']) ?? -1,
    lastDayId: _intOrNull(map['lastDayId']) ?? 0,
    splitDays: [
      for (final day in _list(map['days']).take(maxPlanDays).map(_map))
        WorkoutSplitDay(
          id: _intOrNull(day['id']) ?? 0,
          title: _clipped(day['title'], maxNameLength),
          description: _clipped(day['description'] ?? '', maxDescriptionLength),
          order: _intOrNull(day['order']) ?? -1,
          // A movement this app does not know is left out, as in an
          // exercise's own movements.
          exercises: keptExerciseRows([
            for (final item in _list(
              day['exercises'],
            ).take(maxDayRows).map(_map))
              ExerciseItem(
                exerciseId: item['movement'] == null
                    ? _exerciseId(item['exerciseId'])
                    : null,
                variantId: item['movement'] == null
                    ? _intOrNull(item['variantId'])
                    : null,
                pattern: item['movement'] == null
                    ? null
                    : MovementPattern.values.asNameMap()[_string(
                        item['movement'],
                      )],
                order: _intOrNull(item['order']) ?? 0,
                restSeconds: _restOrNull(item['restSeconds']),
                supersetWithNext: item['supersetWithNext'] == true,
                sets: [
                  for (final set in _list(
                    item['sets'],
                  ).take(maxRowSets).map(_map))
                    _plannedSetFrom(set),
                ],
              ),
          ], keeps: (row) => row.pattern != null || row.exerciseId != null),
        ),
    ],
  )..id = _int(map['id']);
}

PlannedSet _plannedSetFrom(Map<dynamic, dynamic> set) {
  final min = _int(set['minReps']).clamp(1, maxHoldTarget);
  final instructions = set['instructions'];
  // A fixed target is stored with no range, as the editor writes it.
  final max = _intOrNull(set['maxReps'])?.clamp(min, maxHoldTarget);
  return PlannedSet(
    order: _intOrNull(set['order']) ?? 0,
    minReps: min,
    maxReps: max == min ? null : max,
    isWarmup: _bool(set['warmup']),
    instructions: instructions == null
        ? null
        : _clipped(instructions, maxInstructionsLength),
  );
}

Map<String, dynamic> _sessionJson(WorkoutSession s) => {
  'id': s.id,
  'title': s.title,
  'startTime': _time(s.startTime),
  'endTime': s.endTime == null ? null : _time(s.endTime!),
  'gymId': s.gymId,
  'splitId': s.splitId,
  'splitDayId': s.splitDayId,
  'sets': [
    for (final set in s.sets)
      {
        'exerciseId': set.exerciseId,
        'order': set.order,
        'type': set.type.name,
        'weightKg': set.weight,
        'reps': set.reps,
        'rpe': set.rpe,
        'loggedAt': set.loggedAt == null ? null : _time(set.loggedAt!),
        'restBeforeSeconds': set.restBeforeSeconds,
        'note': set.note,
        'noteNextTime': set.noteNextTime,
        'machineId': set.machineId,
      },
  ],
};

WorkoutSession _sessionFrom(Object? json) {
  final map = _map(json);
  final end = map['endTime'];
  final start = _parseTime(map['startTime']);
  final session = WorkoutSession(
    title: _clipped(map['title'], maxNameLength),
    startTime: start,
    endTime: end == null ? null : _parseTime(end),
    gymId: _intOrNull(map['gymId']),
    splitId: _intOrNull(map['splitId']),
    splitDayId: _intOrNull(map['splitDayId']),
    sets: [for (final set in _list(map['sets']).map(_map)) _setFrom(set)],
  )..id = _int(map['id']);
  // A stored workout is finished. A file without an end gets the last moment
  // it shows, so that no screen leaves the workout out.
  session.endTime ??= session.sets
      .map((set) => set.loggedAt)
      .whereType<DateTime>()
      .fold<DateTime>(start, (last, at) => at.isAfter(last) ? at : last);
  return session;
}

/// A weight nobody can log stands for none: at the limit it would show as the
/// heaviest set there is. 1e999 reads as infinity.
double _weightFrom(Object? json) {
  final weight = _double(json);
  return weight >= minimumWeight && weight <= maximumWeight ? weight : 0;
}

WorkoutSet _setFrom(Map<dynamic, dynamic> set) {
  final exerciseId = _exerciseId(set['exerciseId']);
  final rpe = _doubleOrNull(set['rpe']);
  final rest = _intOrNull(set['restBeforeSeconds']);
  return WorkoutSet(
    exerciseId: exerciseId,
    order: _intOrNull(set['order']) ?? 0,
    // Guessed, it would change what counts in volume and records. One this
    // app does not know is most likely a later app's.
    type: SetType.values.asNameMap()[_string(set['type'])] ?? (throw _newer),
    weight: _weightFrom(set['weightKg']),
    // The longer of the two limits: an exercise that was timed before keeps
    // its holds, in seconds, whatever it counts now.
    reps: _double(set['reps']).clamp(minimumReps, maximumHoldSeconds),
    // A rating off the scale says nothing: not rated.
    rpe: rpe != null && rpe >= 0 && rpe <= 10 ? rpe : null,
    loggedAt: set['loggedAt'] == null ? null : _parseTime(set['loggedAt']),
    restBeforeSeconds: rest != null && rest >= 0 ? rest : null,
    note: _clippedOrNull(set['note'], maxDescriptionLength),
    noteNextTime: set['noteNextTime'] == true,
    machineId: _intOrNull(set['machineId']),
  );
}

// -- Schema -------------------------------------------------------------------

/// `backup.schema.json`: the JSON Schema of `backup.json`, so its types can
/// be generated for any language (quicktype, datamodel-code-generator,
/// json-schema-to-typescript...).
final String backupJsonSchema = const JsonEncoder.withIndent('  ').convert({
  r'$schema': 'https://json-schema.org/draft/2020-12/schema',
  'title': 'TrackerBackup',
  'description':
      'A full Tracker backup. Weights are kilograms, times ISO 8601 in UTC. '
      'Ids are local to the backup and tie records together.',
  'type': 'object',
  'required': [
    'format',
    'version',
    'exportedAt',
    'exercises',
    'gyms',
    'splits',
    'workouts',
  ],
  'properties': {
    'format': {'const': backupFormat},
    'version': {'const': backupFormatVersion},
    'exportedAt': {'type': 'string', 'format': 'date-time'},
    'exercises': {
      'type': 'array',
      'items': {r'$ref': r'#/$defs/Exercise'},
    },
    'gyms': {
      'type': 'array',
      'items': {r'$ref': r'#/$defs/Gym'},
    },
    'splits': {
      'type': 'array',
      'items': {r'$ref': r'#/$defs/Split'},
    },
    'workouts': {
      'type': 'array',
      'items': {r'$ref': r'#/$defs/Workout'},
    },
    'settings': {
      'type': 'object',
      'description': "The app's settings as it saves them; versioned by 'v'.",
      'additionalProperties': true,
    },
  },
  r'$defs': {
    'Muscle': {
      'type': 'string',
      'enum': [for (final m in Muscle.values) m.name],
    },
    'Equipment': {
      'type': 'string',
      'enum': [for (final e in Equipment.values) e.name],
    },
    'Movement': {
      'type': 'string',
      'enum': [for (final m in MovementPattern.values) m.name],
    },
    'Exercise': {
      'type': 'object',
      'required': [
        'id',
        'title',
        'primaryMuscles',
        'secondaryMuscles',
        'equipment',
        'movements',
      ],
      'properties': {
        'id': {'type': 'integer'},
        'title': {'type': 'string'},
        'description': {
          'type': ['string', 'null'],
        },
        'primaryMuscles': {
          'type': 'array',
          'items': {r'$ref': r'#/$defs/Muscle'},
        },
        'secondaryMuscles': {
          'type': 'array',
          'items': {r'$ref': r'#/$defs/Muscle'},
        },
        'equipment': {
          'type': 'array',
          'items': {r'$ref': r'#/$defs/Equipment'},
        },
        'movements': {
          'type': 'array',
          'items': {r'$ref': r'#/$defs/Movement'},
        },
        'timed': {
          'type': 'boolean',
          'description':
              'Its sets are held for a time: each set\'s reps are the '
              'seconds held. Absent means false.',
        },
        'machines': {
          'type': 'array',
          'description':
              'The machines it is done on, when they are told apart. Absent '
              'means none.',
          'items': {
            'type': 'object',
            'required': ['id', 'name'],
            'properties': {
              'id': {
                'type': 'integer',
                'description': 'Unique within the exercise.',
              },
              'name': {'type': 'string'},
              'loading': {
                'enum': [
                  for (final loading in MachineLoading.values) loading.name,
                  null,
                ],
              },
              'gymId': {
                'type': ['integer', 'null'],
              },
              'variantId': {
                'type': ['integer', 'null'],
                'description': 'The id of the variant it is.',
              },
              'earlier': {
                'type': 'boolean',
                'description':
                    'Whether it also stands for the sets logged at its gym '
                    'without a machine.',
              },
            },
          },
        },
        'variants': {
          'type': 'array',
          'description':
              'The ways it moves that are told apart by feel: weights never '
              'compare between two of them. Absent means none.',
          'items': {
            'type': 'object',
            'required': ['id', 'name'],
            'properties': {
              'id': {
                'type': 'integer',
                'description': 'Unique within the exercise.',
              },
              'name': {'type': 'string'},
            },
          },
        },
      },
    },
    'Gym': {
      'type': 'object',
      'required': [
        'id',
        'name',
        'isPrimary',
        'order',
        'machineFactors',
        'machineSetups',
      ],
      'properties': {
        'id': {'type': 'integer'},
        'name': {'type': 'string'},
        'description': {
          'type': ['string', 'null'],
        },
        'isPrimary': {'type': 'boolean'},
        'order': {'type': 'integer'},
        'machineFactors': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['exerciseId', 'multiplier'],
            'properties': {
              'exerciseId': {'type': 'integer'},
              'multiplier': {'type': 'number'},
              'samples': {'type': 'integer'},
              'spread': {'type': 'number'},
            },
          },
        },
        'machineSetups': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['exerciseId', 'note'],
            'properties': {
              'exerciseId': {'type': 'integer'},
              'note': {'type': 'string'},
              'machineId': {
                'type': ['integer', 'null'],
              },
            },
          },
        },
        'unavailableExercises': {
          'type': 'array',
          'description':
              'Ids of the exercises this gym has no equipment for. Absent in '
              'older backups.',
          'items': {'type': 'integer'},
        },
      },
    },
    'PlannedSet': {
      'type': 'object',
      'required': ['order', 'minReps', 'warmup'],
      'properties': {
        'order': {'type': 'integer'},
        'minReps': {'type': 'integer', 'minimum': 1, 'maximum': maxHoldTarget},
        'maxReps': {
          'type': ['integer', 'null'],
          'minimum': 1,
          'maximum': maxHoldTarget,
          'description': 'Set for a rep range: minReps to maxReps.',
        },
        'warmup': {'type': 'boolean'},
        'instructions': {
          'type': ['string', 'null'],
          'maxLength': maxInstructionsLength,
          'description': 'How to do the set.',
        },
      },
    },
    'Split': {
      'type': 'object',
      'required': ['id', 'title', 'description', 'order', 'days'],
      'properties': {
        'id': {'type': 'integer'},
        'title': {'type': 'string'},
        'description': {'type': 'string'},
        'order': {'type': 'integer'},
        'lastDayId': {
          'type': 'integer',
          'description': 'The highest day id ever given in this split.',
        },
        'days': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['title', 'description', 'order', 'exercises'],
            'properties': {
              'id': {
                'type': 'integer',
                'description':
                    'Unique in its split and kept through renames and '
                    'reordering.',
              },
              'title': {'type': 'string'},
              'description': {'type': 'string'},
              'order': {'type': 'integer'},
              'exercises': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'description':
                      'A fixed exercise (exerciseId), or a movement whose '
                      'exercise is chosen at each workout.',
                  'required': ['exerciseId', 'movement', 'order', 'sets'],
                  'properties': {
                    'exerciseId': {
                      'type': ['integer', 'null'],
                    },
                    'variantId': {
                      'description':
                          'The variant of the exercise to do it on. Null or '
                          'absent for any.',
                      'type': ['integer', 'null'],
                    },
                    'movement': {
                      'anyOf': [
                        {r'$ref': r'#/$defs/Movement'},
                        {'type': 'null'},
                      ],
                    },
                    'order': {'type': 'integer'},
                    'restSeconds': {
                      'type': ['integer', 'null'],
                    },
                    'supersetWithNext': {
                      'description':
                          'Done as a superset with the next row, without '
                          'rest in between.',
                      'type': 'boolean',
                    },
                    'sets': {
                      'type': 'array',
                      'items': {r'$ref': r'#/$defs/PlannedSet'},
                    },
                  },
                },
              },
            },
          },
        },
      },
    },
    'Workout': {
      'type': 'object',
      'required': ['id', 'title', 'startTime', 'sets'],
      'properties': {
        'id': {'type': 'integer'},
        'title': {'type': 'string'},
        'startTime': {'type': 'string', 'format': 'date-time'},
        'endTime': {
          'type': ['string', 'null'],
          'format': 'date-time',
        },
        'gymId': {
          'type': ['integer', 'null'],
        },
        'splitId': {
          'type': ['integer', 'null'],
        },
        'splitDayId': {
          'type': ['integer', 'null'],
          'description':
              'The id of the split day it logged. The split may no longer '
              'have that day.',
        },
        'sets': {
          'type': 'array',
          'items': {
            'type': 'object',
            'required': ['exerciseId', 'order', 'type', 'weightKg', 'reps'],
            'properties': {
              'exerciseId': {'type': 'integer'},
              'order': {'type': 'integer'},
              'type': {
                'type': 'string',
                'enum': [for (final t in SetType.values) t.name],
              },
              'weightKg': {
                'type': 'number',
                'minimum': minimumWeight,
                'maximum': maximumWeight,
              },
              'reps': {
                'type': 'number',
                'minimum': minimumReps,
                'maximum': maximumHoldSeconds,
              },
              'rpe': {
                'type': ['number', 'null'],
                'minimum': 0,
                'maximum': 10,
                'description': 'Effort, 0 to 10. Reps in reserve = 10 - rpe.',
              },
              'loggedAt': {
                'type': ['string', 'null'],
                'format': 'date-time',
                'description': 'When the set was logged.',
              },
              'restBeforeSeconds': {
                'type': ['integer', 'null'],
                'description':
                    'Seconds from logging the set before it, of any '
                    'exercise, to logging this one, doing it included; for a '
                    'timed exercise, to the start of its hold. Null for the '
                    'first set.',
              },
              'note': {
                'type': ['string', 'null'],
                'description': 'What was written about the set.',
              },
              'noteNextTime': {
                'type': 'boolean',
                'description':
                    'Whether the note shows on this set the next time the '
                    'exercise is done.',
              },
              'machineId': {
                'type': ['integer', 'null'],
                'description': "Which of the exercise's machines it was.",
              },
            },
          },
        },
      },
    },
  },
});
