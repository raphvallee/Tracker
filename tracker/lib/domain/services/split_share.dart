import 'dart:convert';
import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/rest_timer.dart';

/// Splits travel between phones with no server: as a `.tracksplit` file
/// (AirDrop, Quick Share, any chat), as a QR code, or as text pasted in a
/// chat. All three carry the same JSON; the QR code and the text compress
/// it into a code that starts with [splitCodePrefix].
///
/// Only the plan travels: names, days, exercises, set targets, rest times
/// and instructions. Weights,
/// workouts and gyms never leave the phone this way.
const splitFormat = 'tracker.splits';
const splitFormatVersion = 2;

/// Starts every compressed code, so the code can be found inside a longer
/// chat message. The digit is the format version.
const splitCodePrefix = 'TRK$splitFormatVersion.';

/// The extension of a shared split file.
const splitFileExtension = 'tracksplit';

/// The scheme a QR code's link uses, so a phone's camera opens the app.
const splitLinkScheme = 'trackersplit';

/// The most bytes a QR code holds: version 40, the largest, at error
/// correction L, which the QR page draws with. A link is ASCII, so this is
/// also its most characters.
const maxQrLinkLength = 2953;

/// Limits that keep a malformed or hostile payload from flooding the app.
/// [_maxPlanBytes] is the JSON without layout, the same whichever way it
/// travels. With the counts of [SplitBundle._fitsCounts] it decides which plans
/// can be shared.
const _maxPlanBytes = 2 * 1024 * 1024;

/// The most bytes of a file or message that is read at all: room for the
/// largest plan written out with its indentation. The platform sides
/// (`AppDelegate.swift`, `MainActivity.kt`) stop one byte past it.
const maxSharedFileBytes = 6 * _maxPlanBytes;

/// Longer than the code of any plan within [_maxPlanBytes], even one that
/// does not compress.
const _maxCodeLength = 2 * _maxPlanBytes;
const _maxExercises = 1000;

/// How deep a share nests, and how many names one of its objects has: far past
/// what the format uses, and a newer one could. Names made to share one hash
/// take time that grows with their square: a code of 1 MB with 145,000 of them
/// took half a minute to read.
const _maxNesting = 32;
const _maxNames = 100;

/// More lists and objects than a share has. The largest plan has 67,803: one
/// for each set, two for each row, day and split, five for each exercise. A
/// million empty ones fit in [_maxPlanBytes] and took a second to read.
const _maxContainers = 100000;

/// What reading a shared split went wrong on, worded for the person.
class SplitShareException implements Exception {
  const SplitShareException(this.message);

  final String message;

  @override
  String toString() => 'SplitShareException: $message';
}

/// An exercise as shared: enough to find it in the other library by name,
/// or to create it there when it is missing.
class SharedExercise {
  const SharedExercise({
    required this.title,
    this.description,
    this.primaryMuscles = const [],
    this.secondaryMuscles = const [],
    this.equipment = const [],
    this.movements = const [],
    this.timed = false,
  });

  factory SharedExercise.of(Exercise exercise) => SharedExercise(
    title: exercise.title,
    description: exercise.description,
    primaryMuscles: exercise.primaryMuscle,
    secondaryMuscles: exercise.secondaryMuscle ?? const [],
    equipment: exercise.equipment,
    movements: exercise.movementPatterns,
    timed: exercise.timed,
  );

  final String title;
  final String? description;
  final List<Muscle> primaryMuscles;
  final List<Muscle> secondaryMuscles;
  final List<Equipment> equipment;
  final List<MovementPattern> movements;

  /// Held for a time ([Exercise.timed]): its planned sets are seconds.
  final bool timed;

  /// A new library entry for it.
  Exercise toExercise() => Exercise(
    title: title,
    description: description,
    primaryMuscle: [...primaryMuscles],
    secondaryMuscle: secondaryMuscles.isEmpty ? null : [...secondaryMuscles],
    equipment: [...equipment],
    movementPatterns: [...movements],
    timed: timed,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    if (description != null && description!.isNotEmpty)
      'description': description,
    'primaryMuscles': [for (final m in primaryMuscles) m.name],
    if (secondaryMuscles.isNotEmpty)
      'secondaryMuscles': [for (final m in secondaryMuscles) m.name],
    'equipment': [for (final e in equipment) e.name],
    if (movements.isNotEmpty) 'movements': [for (final m in movements) m.name],
    if (timed) 'timed': true,
  };

  static SharedExercise fromJson(Object? json) {
    final map = _map(json);
    final movements = _enums(map['movements'], MovementPattern.values);
    final secondary = _enums(map['secondaryMuscles'], Muscle.values);
    final muscles = exerciseMuscles(
      _enums(map['primaryMuscles'], Muscle.values),
      secondary,
      movements,
    );
    final equipment = _enums(map['equipment'], Equipment.values);
    return SharedExercise(
      title: _text(map['title'], required: true),
      description: map['description'] == null
          ? null
          : _text(map['description'], lines: true, max: maxDescriptionLength),
      primaryMuscles: muscles.primary,
      secondaryMuscles: muscles.secondary,
      equipment: exerciseEquipment(equipment),
      movements: movements,
      timed: map['timed'] == true,
    );
  }
}

/// One planned set: a rep target (or range), whether it is a warm-up and
/// how to do it.
class SharedSet {
  const SharedSet({
    required this.reps,
    this.maxReps,
    this.warmup = false,
    this.instructions = '',
  });

  final int reps;
  final int? maxReps;
  final bool warmup;
  final String instructions;

  Map<String, dynamic> toJson() => {
    'reps': reps,
    if (maxReps != null) 'maxReps': maxReps,
    if (warmup) 'warmup': true,
    if (instructions.isNotEmpty) 'instructions': instructions,
  };

  static SharedSet fromJson(Object? json) {
    final map = _map(json);
    // Reps or seconds held: the longer limit covers both, since an exercise
    // can change between the two after its split was planned.
    final reps = _int(map['reps'], min: 1, max: maxHoldTarget);
    final maxReps = map['maxReps'] == null
        ? null
        : _int(map['maxReps'], min: reps, max: maxHoldTarget);
    final warmup = map['warmup'];
    if (warmup != null && warmup is! bool) throw _malformed;
    return SharedSet(
      reps: reps,
      maxReps: maxReps == reps ? null : maxReps,
      warmup: warmup == true,
      instructions: _text(
        map['instructions'],
        lines: true,
        max: maxInstructionsLength,
      ),
    );
  }
}

/// A row of a day: which exercise (by its place in
/// [SplitBundle.exercises]), or the [movement] whose exercise is chosen at
/// each workout, and its planned sets.
class SharedItem {
  const SharedItem({
    required int this.exercise,
    required this.sets,
    this.supersetWithNext = false,
    this.restSeconds,
  }) : movement = null;

  const SharedItem.movement(
    MovementPattern this.movement, {
    required this.sets,
    this.supersetWithNext = false,
    this.restSeconds,
  }) : exercise = null;

  final int? exercise;
  final MovementPattern? movement;
  final List<SharedSet> sets;

  /// Done as a superset with the next row.
  final bool supersetWithNext;

  /// The row's own rest, or null for the default.
  final int? restSeconds;

  Map<String, dynamic> toJson() => {
    'exercise': ?exercise,
    'movement': ?movement?.name,
    if (supersetWithNext) 'supersetWithNext': true,
    'restSeconds': ?restSeconds,
    'sets': [for (final set in sets) set.toJson()],
  };

  static SharedItem fromJson(Object? json, int exerciseCount) {
    final map = _map(json);
    // A row without sets stays so: the editor and the workout give it the
    // default target, as they do for one restored from a backup.
    final planned = _list(
      map['sets'],
      maxRowSets,
    ).map(SharedSet.fromJson).toList();
    final supersetWithNext = map['supersetWithNext'] == true;
    final rest = map['restSeconds'];
    final restSeconds = ownRest(
      rest is int ? math.min(rest, maxRestSeconds) : null,
    );
    if (map['movement'] case final name?) {
      final movement = _enum(name, MovementPattern.values);
      // A row's movement cannot be skipped as a name in a list is (see
      // [_enums]): one this version does not know is a newer app's.
      if (movement == null) throw name is String ? _newer : _malformed;
      return SharedItem.movement(
        movement,
        sets: planned,
        supersetWithNext: supersetWithNext,
        restSeconds: restSeconds,
      );
    }
    return SharedItem(
      exercise: _int(map['exercise'], min: 0, max: exerciseCount - 1),
      sets: planned,
      supersetWithNext: supersetWithNext,
      restSeconds: restSeconds,
    );
  }
}

class SharedDay {
  const SharedDay({
    required this.title,
    this.description = '',
    this.items = const [],
  });

  final String title;
  final String description;
  final List<SharedItem> items;

  Map<String, dynamic> toJson() => {
    'title': title,
    if (description.isNotEmpty) 'description': description,
    'exercises': [for (final item in items) item.toJson()],
  };

  static SharedDay fromJson(Object? json, int exerciseCount) {
    final map = _map(json);
    return SharedDay(
      title: _text(map['title'], required: true),
      description: _text(
        map['description'],
        lines: true,
        max: maxDescriptionLength,
      ),
      items: [
        for (final item in _list(map['exercises'], maxDayRows))
          SharedItem.fromJson(item, exerciseCount),
      ],
    );
  }
}

class SharedSplit {
  const SharedSplit({
    required this.title,
    this.description = '',
    this.days = const [],
  });

  final String title;
  final String description;
  final List<SharedDay> days;

  int get exerciseCount => days.fold(0, (sum, day) => sum + day.items.length);

  int get workingSetCount => _count(warmup: false);

  int get warmupCount => _count(warmup: true);

  int _count({required bool warmup}) => [
    for (final day in days)
      for (final item in day.items)
        for (final set in item.sets)
          if (set.warmup == warmup) set,
  ].length;

  Map<String, dynamic> toJson() => {
    'title': title,
    if (description.isNotEmpty) 'description': description,
    'days': [for (final day in days) day.toJson()],
  };

  static SharedSplit fromJson(Object? json, int exerciseCount) {
    final map = _map(json);
    return SharedSplit(
      title: _text(map['title'], required: true),
      description: _text(
        map['description'],
        lines: true,
        max: maxDescriptionLength,
      ),
      days: [
        for (final day in _list(map['days'], maxPlanDays))
          SharedDay.fromJson(day, exerciseCount),
      ],
    );
  }
}

/// One or more splits with the exercises they plan.
class SplitBundle {
  const SplitBundle({required this.splits, required this.exercises});

  /// The bundle for [splits], naming their exercises from [library]. An
  /// exercise missing from it (deleted since) is left out of its day.
  factory SplitBundle.of(
    List<WorkoutSplit> splits,
    Map<int, Exercise> library,
  ) {
    final exercises = <SharedExercise>[];
    final indexOf = <int, int>{};
    int? place(int? id) {
      final exercise = library[id];
      if (id == null || exercise == null) return null;
      return indexOf.putIfAbsent(id, () {
        exercises.add(SharedExercise.of(exercise));
        return exercises.length - 1;
      });
    }

    return SplitBundle(
      splits: [
        for (final split in splits)
          SharedSplit(
            title: split.title,
            description: split.description,
            days: [
              for (final day in [
                ...split.splitDays,
              ]..sort((a, b) => a.order.compareTo(b.order)))
                SharedDay(
                  title: day.title,
                  description: day.description,
                  items: [
                    for (final item in [
                      ...day.exercises,
                    ]..sort((a, b) => a.order.compareTo(b.order)))
                      if (item.pattern case final pattern?)
                        SharedItem.movement(
                          pattern,
                          sets: _sharedSets(item),
                          supersetWithNext: item.supersetWithNext,
                          restSeconds: ownRest(item.restSeconds),
                        )
                      else if (place(item.exerciseId) case final index?)
                        SharedItem(
                          exercise: index,
                          sets: _sharedSets(item),
                          supersetWithNext: item.supersetWithNext,
                          restSeconds: ownRest(item.restSeconds),
                        ),
                  ],
                ),
            ],
          ),
      ],
      exercises: exercises,
    );
  }

  final List<SharedSplit> splits;
  final List<SharedExercise> exercises;

  /// What it is called: the split's name, or how many splits.
  String get label =>
      splits.length == 1 ? splits.single.title : '${splits.length} splits';

  Map<String, dynamic> toJson() => {
    'format': splitFormat,
    'version': splitFormatVersion,
    'splits': [for (final split in splits) split.toJson()],
    'exercises': [for (final exercise in exercises) exercise.toJson()],
  };

  /// Throws [SplitShareException] when [json] is not a split this version
  /// can read.
  static SplitBundle fromJson(Object? json) {
    if (json is! Map) throw _notASplit;
    if (json['format'] != splitFormat) throw _notASplit;
    final version = json['version'];
    if (version is! int) throw _notASplit;
    if (version > splitFormatVersion) throw _newer;
    try {
      final exercises = [
        for (final e in _list(json['exercises'], _maxExercises))
          SharedExercise.fromJson(e),
      ];
      final splits = [
        for (final s in _list(json['splits'], maxSharedSplits))
          SharedSplit.fromJson(s, exercises.length),
      ];
      if (splits.isEmpty) throw _malformed;
      final bundle = SplitBundle(splits: splits, exercises: exercises);
      if (!bundle._fitsCounts) throw _tooBig;
      return bundle;
    } on SplitShareException {
      rethrow;
    } catch (_) {
      throw _malformed;
    }
  }

  /// The file's content: readable JSON.
  String toFileText() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// The compressed code: [splitCodePrefix] then the JSON, deflated and
  /// base64url encoded without padding.
  String toCode() {
    final bytes = ZLibEncoder(
      raw: true,
      level: 9,
    ).convert(utf8.encode(jsonEncode(toJson())));
    return '$splitCodePrefix${base64Url.encode(bytes).replaceAll('=', '')}';
  }

  /// What a QR code holds: a link a phone's camera opens the app with. [code]
  /// is [toCode] when it is already made: making it compresses everything.
  String toLink([String? code]) => '$splitLinkScheme:${code ?? toCode()}';

  /// Whether making the code takes longer than a frame has, at about 64 KB of
  /// JSON. Counted: finding out by making it is what takes long.
  bool get isLarge {
    var size = 0;
    for (final exercise in exercises) {
      size += 100 + exercise.title.length + (exercise.description ?? '').length;
    }
    for (final split in splits) {
      size += 50 + split.title.length + split.description.length;
      for (final day in split.days) {
        size += 50 + day.title.length + day.description.length;
        for (final item in day.items) {
          size += 50;
          for (final set in item.sets) {
            size += 30 + set.instructions.length;
          }
        }
      }
    }
    return size > 64000;
  }

  /// Whether [toLink] fits in one QR code. Compresses the whole bundle, so
  /// ask once rather than on every build.
  bool get fitsQrCode => toLink().length <= maxQrLinkLength;

  /// Whether this is small enough to be read back, as a file or as a code.
  bool get fitsShare =>
      _fitsCounts && _sizeProblem(jsonEncode(toJson())) == null;

  bool get _fitsCounts {
    // The sets of each day.
    final days = [
      for (final split in splits)
        for (final day in split.days)
          day.items.fold(0, (sum, item) => sum + item.sets.length),
    ];
    return splits.length <= maxSharedSplits &&
        exercises.length <= _maxExercises &&
        days.length <= maxSharedDays &&
        days.every((sets) => sets <= maxSharedDaySets) &&
        days.fold(0, (sum, sets) => sum + sets) <= maxSharedSets;
  }

  /// A chat message carrying the code, with how to open it. [code] is
  /// [toCode] when it is already made.
  String toMessage([String? code]) {
    final what = splits.length == 1
        ? '${splits.single.title}, a ${_days(splits.single.days.length)} '
              'split'
        : '${splits.length} splits';
    return '$what from Tracker. To add it: copy this whole message, then in '
        'Tracker go to Splits, +, Paste shared text.\n\n${code ?? toCode()}';
  }
}

List<SharedSet> _sharedSets(ExerciseItem item) => [
  for (final set in [...item.sets]..sort((a, b) => a.order.compareTo(b.order)))
    SharedSet(
      reps: set.minReps,
      maxReps: set.maxReps,
      warmup: set.isWarmup,
      instructions: set.instructions ?? '',
    ),
];

String _days(int count) => count == 1 ? '1-day' : '$count-day';

/// The first code at or after [from] in [text]: the version it names and
/// where its letters start, after `TRK`, a version of one to nine digits and
/// a dot. Null without one.
///
/// Read by hand: a [RegExp] makes an object of every start, and a file of
/// 12 MB of them took three seconds to be refused.
({int version, int start})? _nextCode(String text, int from) {
  for (
    var at = text.indexOf('TRK', from);
    at >= 0;
    at = text.indexOf('TRK', at + 1)
  ) {
    var end = at + 3;
    var version = 0;
    // One digit more than a version has, to see that it ends.
    while (end < text.length && end < at + 13) {
      final digit = text.codeUnitAt(end) - 0x30;
      if (digit < 0 || digit > 9) break;
      version = version * 10 + digit;
      end++;
    }
    final digits = end - at - 3;
    if (digits < 1 || digits > 9 || end + 1 >= text.length) continue;
    if (text.codeUnitAt(end) != 0x2E || !_isCode(text.codeUnitAt(end + 1))) {
      continue;
    }
    return (version: version, start: end + 1);
  }
  return null;
}

/// The last code in [text] and the version it names, or null without one: a
/// message names its split first, in the person's words.
({int version, String code})? _lastCode(String text) {
  var version = 0;
  var start = -1;
  var end = 0;
  // From the end of each code: the letters of one can read like a start.
  for (
    var next = _nextCode(text, 0);
    next != null;
    next = _nextCode(text, end)
  ) {
    version = next.version;
    start = end = next.start;
    while (end < text.length && _isCode(text.codeUnitAt(end))) {
      end++;
    }
  }
  if (start < 0) return null;
  return (version: version, code: text.substring(start, end));
}

/// What base64url is written with.
bool _isCode(int unit) => switch (unit) {
  >= 0x30 && <= 0x39 || >= 0x41 && <= 0x5A || >= 0x61 && <= 0x7A => true,
  0x2D || 0x5F => true,
  _ => false,
};

/// Why [json] is no plan by its size alone: past [_maxPlanBytes] without its
/// layout, or past [_maxNesting], [_maxNames] or [_maxContainers]. Null for
/// one that may be one.
/// Counted on the text, before it is read: 12 MB of brackets reads into half a
/// gigabyte.
SplitShareException? _sizeProblem(String json) {
  var bytes = 0;
  var containers = 0;
  var quoted = false;
  // The names read so far of each object around this place, the innermost last.
  final names = [0];
  for (var i = 0; i < json.length; i++) {
    final unit = json.codeUnitAt(i);
    if (unit == 0x22) {
      quoted = !quoted;
    } else if (quoted) {
      if (unit == 0x5C) {
        // The character it escapes may be a quote.
        i++;
        bytes++;
      }
    } else {
      switch (unit) {
        // Layout.
        case 0x20 || 0x0A || 0x0D || 0x09:
          continue;
        // An object or a list opens.
        case 0x7B || 0x5B:
          names.add(0);
          if (names.length > _maxNesting) return _notASplit;
          if (++containers > _maxContainers) return _tooBig;
        // One closes.
        case 0x7D || 0x5D when names.length > 1:
          names.removeLast();
        // The colon after a name.
        case 0x3A:
          if (++names.last > _maxNames) return _notASplit;
      }
    }
    // Half of a surrogate pair is half of its four bytes.
    bytes += unit < 0x80
        ? 1
        : unit < 0x800 || unit & 0xF800 == 0xD800
        ? 2
        : 3;
    if (bytes > _maxPlanBytes) return _tooBig;
  }
  return null;
}

/// Reads a shared split file, or what the system handed over, from [bytes].
///
/// Throws [SplitShareException] when there is no split in it.
SplitBundle parseSharedSplitFile(List<int> bytes) {
  if (bytes.length > maxSharedFileBytes) throw _tooBig;
  return parseSharedSplits(utf8.decode(bytes, allowMalformed: true));
}

/// Reads a shared split from [text]: a file's JSON, a bare code, a link
/// from a QR code, or a whole chat message with the code somewhere in it.
///
/// Throws [SplitShareException] when there is no split in it.
SplitBundle parseSharedSplits(String text) {
  final trimmed = text.trim();
  if (trimmed.length > maxSharedFileBytes) throw _tooBig;
  final found = _lastCode(trimmed);
  if (trimmed.startsWith('{')) {
    // With a code in it, this may be a message about a split named "{...".
    final problem = _sizeProblem(trimmed);
    if (problem == null) {
      Object? json;
      try {
        json = jsonDecode(trimmed);
      } catch (_) {
        if (found == null) throw _notASplit;
      }
      if (json != null) return SplitBundle.fromJson(json);
    } else if (found == null) {
      throw problem;
    }
  }
  if (found == null) throw _notASplit;
  final (:version, :code) = found;
  if (version > splitFormatVersion) throw _newer;
  if (code.length > _maxCodeLength) throw _tooBig;
  final Uint8List deflated;
  try {
    deflated = base64Url.decode(base64Url.normalize(code));
  } catch (_) {
    throw _cutShort;
  }
  final String json;
  try {
    json = utf8.decode(_inflate(deflated));
  } on SplitShareException {
    rethrow;
  } catch (_) {
    throw _cutShort;
  }
  if (_sizeProblem(json) case final problem?) throw problem;
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } catch (_) {
    throw _cutShort;
  }
  return SplitBundle.fromJson(decoded);
}

/// Whether [text] seems to hold a shared split, without reading it.
bool looksLikeSharedSplit(String text) =>
    _nextCode(text, 0) != null ||
    (text.trimLeft().startsWith('{') && text.contains(splitFormat));

/// Inflates raw deflate data, giving up past [_maxPlanBytes] so a tiny
/// code cannot expand into a huge one.
List<int> _inflate(List<int> deflated) {
  final out = _CappedSink(_maxPlanBytes);
  final input = ZLibDecoder(raw: true).startChunkedConversion(out);
  input
    ..add(deflated)
    ..close();
  return out.bytes;
}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.cap);

  final int cap;
  final BytesBuilder _builder = BytesBuilder(copy: false);

  List<int> get bytes => _builder.takeBytes();

  @override
  void add(List<int> data) {
    if (_builder.length + data.length > cap) throw _tooBig;
    _builder.add(data);
  }

  @override
  void close() {}
}

// -- Import ------------------------------------------------------------------

/// How a shared split lands in this library: the name it is saved under,
/// which exercises already exist (matched by name) and which are new.
class SplitImportPlan {
  const SplitImportPlan({
    required this.bundle,
    required this.titles,
    required this.existing,
    required this.newExercises,
    this.newTitles = const {},
    this.repeats = const {},
  });

  final SplitBundle bundle;

  /// The name each split is saved under: its own, or numbered when this
  /// library already has a split by that name.
  final List<String> titles;

  /// Shared exercise (by place) -> the id of the same exercise here.
  final Map<int, int> existing;

  /// The places of the planned exercises this library does not have yet.
  final List<int> newExercises;

  /// The name each new exercise is added under, by place: its own, or
  /// numbered when this library has one of that name of the other kind.
  final Map<int, String> newTitles;

  /// A new shared exercise (by place) that is an earlier one again -> the
  /// place of that one, which is the only one added.
  final Map<int, int> repeats;

  String titleOf(int exercise) =>
      newTitles[exercise] ?? bundle.exercises[exercise].title;

  bool isNew(int exercise) => !existing.containsKey(exercise);

  /// [split]'s days for saving, with ids from [existing] and, for the new
  /// exercises, [created] (shared place -> new id).
  List<WorkoutSplitDay> daysOf(SharedSplit split, Map<int, int> created) => [
    for (final (i, day) in split.days.indexed)
      WorkoutSplitDay(
        title: day.title,
        description: day.description,
        order: i,
        exercises: keptExerciseRows([
          for (final (j, item) in day.items.indexed)
            ExerciseItem(
              // Both null for an exercise this library cannot place: the
              // row is dropped by keptExerciseRows below.
              exerciseId:
                  existing[item.exercise] ??
                  created[repeats[item.exercise] ?? item.exercise],
              pattern: item.movement,
              order: j,
              supersetWithNext:
                  item.supersetWithNext && j < day.items.length - 1,
              restSeconds: item.restSeconds,
              sets: [
                for (final (k, set) in item.sets.indexed)
                  PlannedSet(
                    order: k,
                    minReps: set.reps,
                    maxReps: set.maxReps,
                    isWarmup: set.warmup,
                    instructions: set.instructions.isEmpty
                        ? null
                        : set.instructions,
                  ),
              ],
            ),
        ], keeps: (row) => row.exerciseId != null || row.pattern != null),
      ),
  ];
}

/// Plans importing [bundle] into a library holding [library] and splits
/// named [splitTitles].
SplitImportPlan planSplitImport(
  SplitBundle bundle, {
  required List<Exercise> library,
  required Iterable<String> splitTitles,
}) {
  final byKind = <(String, bool), int>{};
  for (final e in library) {
    byKind.putIfAbsent(nameAndKind(e.title, e.timed), () => e.id);
  }
  final incoming = {for (final e in bundle.exercises) normalizedName(e.title)};
  // A share only lists the exercises it plans. Any other would fill the
  // library with what no page of the import shows.
  final planned = {
    for (final split in bundle.splits)
      for (final day in split.days)
        for (final item in day.items) ?item.exercise,
  };
  final numbers = <(String, int, bool), int>{};
  final existing = <int, int>{};
  final newExercises = <int>[];
  final newTitles = <int, String>{};
  final repeats = <int, int>{};
  for (final (i, exercise) in bundle.exercises.indexed) {
    if (!planned.contains(i)) continue;
    final match = matchExercise(
      exercise.title,
      exercise.timed,
      byKind,
      incoming,
      given: numbers,
    );
    // An id below zero stands for one this import adds, by its place.
    if (match.id case final id? when id >= 0) {
      existing[i] = id;
    } else if (match.id case final added?) {
      repeats[i] = -1 - added;
      newTitles[i] = match.title;
    } else {
      newExercises.add(i);
      newTitles[i] = match.title;
      byKind[nameAndKind(match.title, exercise.timed)] = -1 - i;
    }
  }
  final taken = {for (final title in splitTitles) normalizedName(title)};
  final given = <(String, int), int>{};
  final titles = <String>[];
  for (final split in bundle.splits) {
    final title = freeName(split.title, taken, given: given);
    taken.add(normalizedName(title));
    titles.add(title);
  }
  return SplitImportPlan(
    bundle: bundle,
    titles: titles,
    existing: existing,
    newExercises: newExercises,
    newTitles: newTitles,
    repeats: repeats,
  );
}

/// A name and whether it is held or counted: what makes two exercises of
/// two libraries the same one.
(String, bool) nameAndKind(String name, bool timed) =>
    (normalizedName(name), timed);

/// The exercise of [byKind] called [title] and held or counted as [timed]
/// says, trying [title] numbered from 2 too. Without one, a null id and the
/// first of those names that is free: a set's number means seconds or reps by
/// its exercise, so the other kind never stands in. A numbered name the file
/// gives one of its own exercises ([incoming], normalized) is left to it.
///
/// Matching many, pass the same [given] each time with a [byKind] that only
/// grows by the names returned: a number passed over stays so, and 500
/// exercises of one name would each count up from 2, for seconds on a phone.
({int? id, String title}) matchExercise(
  String title,
  bool timed,
  Map<(String, bool), int> byKind,
  Set<String> incoming, {
  Map<(String, int, bool), int>? given,
}) {
  ({int? id, String title})? take(String name, String candidate) {
    final id = byKind[(name, timed)];
    if (id == null && byKind.containsKey((name, !timed))) return null;
    return (id: id, title: candidate);
  }

  if (take(normalizedName(title), title) case final match?) return match;
  // The same for every number with as many digits.
  var length = 0;
  var base = '';
  var key = ('', 0, timed);
  for (var n = 2; ; n++) {
    if (' $n'.length != length) {
      length = ' $n'.length;
      base = clipText(title, maxNameLength - length).trim();
      key = (normalizedName(base), length, timed);
      n = math.max(n, given?[key] ?? n);
    }
    final name = '${key.$1} $n'.trimLeft();
    if (incoming.contains(name)) continue;
    if (take(name, '$base $n') case final match?) {
      given?[key] = n;
      return match;
    }
  }
}

/// The muscles an exercise from a file works: its own, or without a primary
/// one those of its [movements], or else its secondary ones. With none of
/// those it has none, and is never refused for it: the library lists it as
/// such, and its editor asks for one.
({List<Muscle> primary, List<Muscle> secondary}) exerciseMuscles(
  List<Muscle> primary,
  List<Muscle> secondary,
  List<MovementPattern> movements,
) {
  if (primary.isNotEmpty) return (primary: primary, secondary: secondary);
  final worked = musclesWorkedBy(movements);
  if (worked.primary.isEmpty) return (primary: secondary, secondary: const []);
  return (
    primary: [...worked.primary],
    secondary: [
      for (final muscle in secondary)
        if (!worked.primary.contains(muscle)) muscle,
    ],
  );
}

/// An exercise without equipment is a bodyweight one, as in the editor.
List<Equipment> exerciseEquipment(List<Equipment> equipment) =>
    equipment.isEmpty ? [Equipment.bodyweight] : equipment;

/// A name compared without case, extra spaces or what does not show, and with
/// a Greek or Cyrillic letter that is drawn like a Latin one taken for it: a
/// stranger's "Bench Press" with a joiner or a Cyrillic "В" in it is the
/// one in the library, not a second exercise that reads the same.
///
/// Read by hand: a phone interprets a [RegExp], which on 500 long names took
/// most of the time an import is planned in.
String normalizedName(String name) {
  final text = name.trim().toLowerCase();
  final out = StringBuffer();
  var start = 0;
  // A space is owed before the next word.
  var space = false;
  var whole = true;
  void put(String part) {
    if (part.isEmpty) return;
    if (space && out.isNotEmpty) out.write(' ');
    space = false;
    out.write(part);
  }

  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    // Asked first: U+FEFF is a space to some, and it has no width.
    final ignored = _ignoredAt(text, i);
    final gap = ignored == 0 && _isSpace(unit);
    final twin = ignored == 0 && !gap ? _latinTwin(unit) : 0;
    if (ignored == 0 && !gap && twin == 0) continue;
    put(text.substring(start, i));
    space = space || gap;
    whole = false;
    if (twin != 0) put(String.fromCharCode(twin));
    if (ignored == 2) i++;
    start = i + 1;
  }
  if (whole) return text;
  put(text.substring(start));
  return out.toString();
}

/// The small Greek and Cyrillic letters that are drawn like a Latin one,
/// themselves or as capitals, and in [_twinLatin] the Latin one of each. One
/// letter stands for both cases, so that names still compare without case:
/// the Cyrillic capital "В" is a "B", so "в" is a "b".
///
/// Letters that are only close, and those of other alphabets, still make a
/// name of their own: no list has them all.
final _twinLetters =
    // Greek: alpha beta epsilon zeta eta iota kappa mu nu omicron rho tau
    // upsilon chi, and the lunate sigma and yot.
    ('\u03B1\u03B2\u03B5\u03B6\u03B7\u03B9\u03BA\u03BC\u03BD\u03BF\u03C1\u03C4'
            '\u03C5\u03C7\u03F2\u03F3'
            // Cyrillic: a ve ie ka em en o er es te u ha, dze, i, je, straight
            // u, shha, palochka, komi de, qa and we.
            '\u0430\u0432\u0435\u043A\u043C\u043D\u043E\u0440\u0441\u0442\u0443\u0445'
            '\u0455\u0456\u0458\u04AF\u04BB\u04CF\u0501\u051B\u051D')
        .codeUnits;
const _twinLatin = 'abezhikmnoptyxcjabekmhopctyxsijyhldqw';

/// The Latin letter [unit] is taken for, or 0: see [_twinLetters].
int _latinTwin(int unit) {
  if (unit < 0x3B1 || unit > 0x51D) return 0;
  final at = _twinLetters.indexOf(unit);
  return at < 0 ? 0 : _twinLatin.codeUnitAt(at);
}

/// What `\s` matches in a [RegExp].
bool _isSpace(int unit) => switch (unit) {
  0x20 || >= 0x09 && <= 0x0D => true,
  < 0xA0 => false,
  0xA0 || 0x1680 || >= 0x2000 && <= 0x200A => true,
  0x2028 || 0x2029 || 0x202F || 0x205F || 0x3000 || 0xFEFF => true,
  _ => false,
};

/// How many units the character at [i] of [text] has when it shows nothing, or
/// 0: what Unicode says to ignore where it cannot be drawn
/// (`Default_Ignorable_Code_Point`). Joiners, direction marks, variation
/// selectors and tags are all of them.
int _ignoredAt(String text, int i) {
  final unit = text.codeUnitAt(i);
  if (unit < 0xAD) return 0;
  final ignored = switch (unit) {
    0xAD || 0x34F || 0x61C || 0x115F || 0x1160 || 0x17B4 || 0x17B5 => true,
    >= 0x180B && <= 0x180F || >= 0x200B && <= 0x200F => true,
    >= 0x202A && <= 0x202E || >= 0x2060 && <= 0x206F => true,
    0x3164 || 0xFEFF || 0xFFA0 => true,
    >= 0xFE00 && <= 0xFE0F || >= 0xFFF0 && <= 0xFFF8 => true,
    _ => false,
  };
  if (ignored) return 1;
  // The ones past U+FFFF, as their two halves.
  if (unit < 0xD82F || unit > 0xDB43 || i + 1 == text.length) return 0;
  final low = text.codeUnitAt(i + 1);
  final pair = switch (unit) {
    0xD82F => low >= 0xDCA0 && low <= 0xDCA3,
    0xD834 => low >= 0xDD73 && low <= 0xDD7A,
    >= 0xDB40 => low >= 0xDC00 && low <= 0xDFFF,
    _ => false,
  };
  return pair ? 2 : 0;
}

/// [name], or [name] numbered from 2 when [taken] (normalized) has it. Never
/// longer than [maxNameLength].
///
/// Naming many at once, pass the same [given] each time with a [taken] that
/// only grows: it remembers the last number of each name, or 500 splits with
/// one name would each count up from 2.
String freeName(
  String name,
  Set<String> taken, {
  Map<(String, int), int>? given,
}) {
  final short = clipText(name, maxNameLength).trim();
  if (!taken.contains(normalizedName(short))) return short;
  // The same for every number with as many digits.
  var length = 0;
  var base = '';
  var key = ('', 0);
  for (var n = 2; ; n++) {
    if (' $n'.length != length) {
      length = ' $n'.length;
      base = clipText(short, maxNameLength - length).trim();
      key = (normalizedName(base), length);
      final last = given?[key];
      if (last != null && last >= n) {
        n = last;
        continue;
      }
    }
    if (taken.contains('${key.$1} $n'.trimLeft())) continue;
    given?[key] = n;
    return '$base $n'.trimLeft();
  }
}

// -- Reading helpers ---------------------------------------------------------

const _notASplit = SplitShareException(
  "This isn't a shared split. Ask your friend to share it again from "
  'Tracker.',
);

const _malformed = SplitShareException(
  'This split cannot be read. Ask your friend to share it again.',
);

const _newer = SplitShareException(
  'This split was made by a newer version of Tracker. Update the app to open '
  'it.',
);

const _tooBig = SplitShareException(
  'This split is too big to open. Ask your friend to share a smaller one.',
);

const _cutShort = SplitShareException(
  'This split looks cut short. Copy the whole message and try again.',
);

Map<dynamic, dynamic> _map(Object? json) =>
    json is Map ? json : throw _malformed;

List<Object?> _list(Object? json, int max) {
  if (json == null) return const [];
  if (json is! List) throw _malformed;
  if (json.length > max) throw _tooBig;
  return json;
}

/// Line breaks of any kind, and the other control characters.
final _controls = RegExp(r'[\x00-\x1F\x7F-\x9F\u2028\u2029]');

/// [_controls] but the line break and the tab, which a longer text may have.
final _controlsInLines = RegExp(r'[\x00-\x08\x0B-\x1F\x7F-\x9F\u2028\u2029]');

/// Characters that show nothing or turn the text after them around, so that a
/// name could pass for another or be one nobody sees. The joiners and direction
/// marks stay: emoji and scripts need them.
final _unseen = RegExp(
  r'[\u00AD\u034F\u115F\u1160\u17B4\u17B5\u200B\u202A-\u202E\u2060-\u206F'
  r'\u2800\u3164\uFEFF\uFFA0]',
);

/// What shows something: not a space, an accent without its letter or one of
/// the joiners and marks [_unseen] leaves in. A character this version does
/// not know counts: a newer phone may draw it.
final _shown = RegExp(
  r'[^\p{M}\p{Z}\p{Cc}\p{Cf}\p{Default_Ignorable_Code_Point}]',
  unicode: true,
);

/// A name, on one line as its field in the editor keeps it: 200 line breaks
/// would make it taller than the screen on every page. With [lines], a longer
/// text that may have several. One that shows nothing is no text.
String _text(
  Object? json, {
  bool required = false,
  bool lines = false,
  int max = maxNameLength,
}) {
  if (json == null && !required) return '';
  if (json is! String) throw _malformed;
  final seen = wellFormed(json)
      .replaceAll('\r\n', '\n')
      .replaceAll(lines ? _controlsInLines : _controls, ' ')
      .replaceAll(_unseen, '');
  final clipped = clipText(seen.trim(), max).trim();
  final text = _shown.hasMatch(clipped) ? clipped : '';
  if (required && text.isEmpty) throw _malformed;
  return text;
}

int _int(Object? json, {required int min, required int max}) {
  if (json is! int || json < min || json > max) throw _malformed;
  return json;
}

T? _enum<T extends Enum>(Object? json, List<T> values) {
  if (json is! String) return null;
  for (final value in values) {
    if (value.name == json) return value;
  }
  return null;
}

/// Known names only, each once: a muscle a newer app added is skipped, not an
/// error.
List<T> _enums<T extends Enum>(Object? json, List<T> values) {
  if (json == null) return const [];
  if (json is! List || json.length > 50) throw _malformed;
  return {for (final name in json) ?_enum(name, values)}.toList();
}
