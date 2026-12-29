import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rep_mode.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/superset_layout.dart';
import 'package:tracker/domain/models/settings_version.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/backup.dart' show BackupMerge;
import 'package:tracker/domain/services/rest_timer.dart';

class SettingsState {
  factory SettingsState.fromJson(Map<String, dynamic> json) {
    // Hydrated-state schema versioning.
    // v1 = the original shape; v2 adds set prefill, number entry, the
    // effort scale, the current split and when splits were last picked. Payloads written before versioning have no 'v' key and
    // read as v1. v3 adds the range every graph shows; its graphs each name
    // an exercise (older ones without one are dropped). v4 added how the
    // Exercises tab is laid out, a setting since removed: its key is
    // ignored. v5 adds effective reps. v6 adds the rest
    // clock (stopwatch or timer) and the default rest. v7 adds training
    // blocks and when the new-block prompt was dismissed. v8 adds choosing
    // a movement's exercise in one tap. v9 adds whether the graphs lead
    // with the training block or with every workout. v10 added how an
    // exercise is swapped, a setting since removed: its key is ignored.
    // v11 adds the theme (system, light or dark). v12 adds whether a hold
    // fills the screen. v13 adds how a superset is laid out in a workout,
    // and how times and dates are written.
    // Unknown future
    // versions fall back to defaults instead of crashing.
    final v = json['v'];
    switch (v is int ? v : 1) {
      case 1:
        return _fromV1(json);
      case 2:
        return _fromV2(json);
      case 3:
        return _fromV3(json);
      case 4:
        return _fromV3(json);
      case 5:
        return _fromV5(json);
      case 6:
        return _fromV6(json);
      case 7:
        return _fromV7(json);
      case 8:
        return _fromV8(json);
      case 9:
        return _fromV9(json);
      case 10:
        return _fromV9(json);
      case 11:
        return _fromV11(json);
      case 12:
        return _fromV12(json);
      case 13:
        return _fromV13(json);
      default:
        return SettingsState();
    }
  }

  SettingsState({
    this.unit = WeightUnit.kilograms,
    this.prefillSets = true,
    this.numberEntry = NumberEntry.keypadSteppers,
    this.effortScale = EffortScale.rpe,
    this.currentSplitId,
    Map<int, DateTime> splitsUsedAt = const {},
    this.defaultRepMode = initialDefaultRepMode,
    this.defaultReps = initialDefaultReps,
    this.defaultRepRangeMin = initialDefaultRepRangeMin,
    this.defaultRepRangeMax = initialDefaultRepRangeMax,
    this.showHeavyWeightWarning = true,
    this.heavyWeightConfirmed = false,
    List<GraphConfig> graphs = const [],
    this.graphRange = GraphTimeframe.last3Months,
    this.graphScope = GraphScope.block,
    this.effectiveReps = false,
    this.restClock = RestClock.stopwatch,
    this.defaultRestSeconds = initialDefaultRestSeconds,
    List<TrainingBlock> trainingBlocks = const [],
    this.blockPromptDismissedAt,
    this.oneTapExercise = false,
    this.theme = AppTheme.system,
    this.timeFormat = TimeFormat.system,
    this.dateOrder = DateOrder.system,
    this.holdFullScreen = false,
    this.supersetLayout = SupersetLayout.list,
  }) : splitsUsedAt = Map.unmodifiable(splitsUsedAt),
       graphs = List.unmodifiable(graphs),
       trainingBlocks = List.unmodifiable(_sortedBlocks(trainingBlocks));

  static const RepMode initialDefaultRepMode = RepMode.range;

  static const int initialDefaultReps = 10;

  static const int initialDefaultRepRangeMin = 8;
  static const int initialDefaultRepRangeMax = 12;

  static int? _positiveInt(Object? value) =>
      value is int && value > 0 && value <= maxRepTarget ? value : null;

  static (int, int) _repRange(Map<String, dynamic> json) {
    final min = _positiveInt(json['defaultRepRangeMin']);
    final max = _positiveInt(json['defaultRepRangeMax']);
    if (min == null || max == null || min >= max || max > maxRepTarget) {
      return (initialDefaultRepRangeMin, initialDefaultRepRangeMax);
    }
    return (min, max);
  }

  /// The Feed builds every graph of the list: far more than anyone adds.
  static const _maxGraphs = 200;

  static SettingsState _fromV1(Map<String, dynamic> json) {
    final rawGraphs = json['graphs'];
    final (rangeMin, rangeMax) = _repRange(json);
    return SettingsState(
      unit: WeightUnit.values.asNameMap()[json['unit']] ?? WeightUnit.kilograms,
      defaultRepMode:
          RepMode.values.asNameMap()[json['defaultRepMode']] ?? RepMode.range,
      defaultReps: _positiveInt(json['defaultReps']) ?? initialDefaultReps,
      defaultRepRangeMin: rangeMin,
      defaultRepRangeMax: rangeMax,
      showHeavyWeightWarning: json['showHeavyWeightWarning'] is bool
          ? json['showHeavyWeightWarning'] as bool
          : true,
      heavyWeightConfirmed: json['heavyWeightConfirmed'] is bool
          ? json['heavyWeightConfirmed'] as bool
          : false,
      graphs: rawGraphs is List
          ? rawGraphs
                .take(_maxGraphs)
                .whereType<Map>()
                .map((entry) {
                  try {
                    return GraphConfig.fromJson(
                      Map<String, dynamic>.from(entry),
                    );
                  } catch (_) {
                    return null;
                  }
                })
                .whereType<GraphConfig>()
                .toList()
          : const [],
    );
  }

  static SettingsState _fromV2(Map<String, dynamic> json) => _fromV1(json)
      .copyWith(
        prefillSets: json['prefillSets'] is bool
            ? json['prefillSets'] as bool
            : true,
        // The old plain keypad and steppers entries read as this default.
        numberEntry:
            NumberEntry.values.asNameMap()[json['numberEntry']] ??
            NumberEntry.keypadSteppers,
        effortScale:
            EffortScale.values.asNameMap()[json['effortScale']] ??
            EffortScale.rpe,
        currentSplitId: json['currentSplitId'] is int
            ? json['currentSplitId'] as int
            : null,
        splitsUsedAt: _splitsUsedAt(json['splitsUsedAt']),
      );

  static SettingsState _fromV3(Map<String, dynamic> json) =>
      _fromV2(json).copyWith(
        graphRange:
            GraphTimeframe.values.asNameMap()[json['graphRange']] ??
            GraphTimeframe.last3Months,
      );

  static SettingsState _fromV5(Map<String, dynamic> json) => _fromV3(json)
      .copyWith(
        effectiveReps: json['effectiveReps'] is bool
            ? json['effectiveReps'] as bool
            : false,
      );

  static SettingsState _fromV6(Map<String, dynamic> json) {
    final rest = json['defaultRestSeconds'];
    return _fromV5(json).copyWith(
      restClock:
          RestClock.values.asNameMap()[json['restClock']] ??
          RestClock.stopwatch,
      defaultRestSeconds:
          rest is int && rest >= minRestSeconds && rest <= maxRestSeconds
          ? clampRest(rest)
          : initialDefaultRestSeconds,
    );
  }

  static SettingsState _fromV7(Map<String, dynamic> json) =>
      _fromV6(json).copyWith(
        trainingBlocks: _trainingBlocks(json['trainingBlocks']),
        blockPromptDismissedAt: json['blockPromptDismissedAt'] is String
            ? DateTime.tryParse(json['blockPromptDismissedAt'] as String)
                  ?.toLocal()
            : null,
      );

  static SettingsState _fromV8(Map<String, dynamic> json) =>
      _fromV7(json).copyWith(oneTapExercise: json['oneTapExercise'] == true);

  static SettingsState _fromV9(Map<String, dynamic> json) => _fromV8(json)
      .copyWith(
        graphScope:
            GraphScope.values.asNameMap()[json['graphScope']] ??
            GraphScope.block,
      );

  static SettingsState _fromV11(Map<String, dynamic> json) => _fromV9(json)
      .copyWith(
        theme: AppTheme.values.asNameMap()[json['theme']] ?? AppTheme.system,
      );

  static SettingsState _fromV12(Map<String, dynamic> json) =>
      _fromV11(json).copyWith(holdFullScreen: json['holdFullScreen'] == true);

  static SettingsState _fromV13(Map<String, dynamic> json) => _fromV12(json)
      .copyWith(
        supersetLayout:
            SupersetLayout.values.asNameMap()[json['supersetLayout']] ??
            SupersetLayout.list,
        timeFormat:
            TimeFormat.values.asNameMap()[json['timeFormat']] ??
            TimeFormat.system,
        dateOrder:
            DateOrder.values.asNameMap()[json['dateOrder']] ?? DateOrder.system,
      );

  static List<TrainingBlock> _trainingBlocks(Object? json) {
    if (json is! List) return const [];
    // One block per start, the later entry, as [currentBlockOf] takes it.
    final blocks = [
      for (final entry in json) ?TrainingBlock.tryFromJson(entry),
    ];
    final byStart = {for (final block in blocks) block.start: block};
    return [...byStart.values];
  }

  /// [blocks] by start, the order they are kept in.
  static List<TrainingBlock> _sortedBlocks(List<TrainingBlock> blocks) =>
      [...blocks]..sort((a, b) => a.start.compareTo(b.start));

  static Map<int, DateTime> _splitsUsedAt(Object? json) {
    if (json is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (int.tryParse('$key') case final id?)
          if (value is String) id: ?DateTime.tryParse(value)?.toLocal(),
    };
  }

  final WeightUnit unit;

  /// Pending set rows show last session's values (or the plan's target reps)
  /// as grey placeholders that one tap logs.
  final bool prefillSets;
  final NumberEntry numberEntry;

  /// How sets' effort is entered and shown: RPE, or reps in reserve.
  final EffortScale effortScale;

  /// The split whose next day the Workout tab offers; null follows the most
  /// recently trained split.
  final int? currentSplitId;

  /// When splits (by id) stopped being current. With the sessions' training
  /// times this orders the Splits tab by last use (see `splitsByLastUsed`).
  final Map<int, DateTime> splitsUsedAt;

  final RepMode defaultRepMode;
  final int defaultReps;
  final int defaultRepRangeMin;
  final int defaultRepRangeMax;

  final bool showHeavyWeightWarning;

  final bool heavyWeightConfirmed;

  final List<GraphConfig> graphs;

  /// How far back every graph looks.
  final GraphTimeframe graphRange;

  /// Whether the graphs lead with the current training block or with every
  /// workout. Kept while there is no block, for the next one.
  final GraphScope graphScope;

  /// On a converted machine, the sets after one rated very easy or taken to
  /// failure follow the reps it had left.
  final bool effectiveReps;

  /// What runs after a set is logged: a stopwatch, or a timer counting the
  /// exercise's rest down.
  final RestClock restClock;

  /// The rest the timer counts down for exercises without one of their own.
  final int defaultRestSeconds;

  /// Every training block ever started, by start. Empty means everything
  /// is in view (no block). A block is only a filter: sessions before the
  /// current block's start are hidden by screens, never deleted.
  final List<TrainingBlock> trainingBlocks;

  /// When the "start a new block" prompt was last dismissed; null when it
  /// never was. It stays dismissed for the gap it was dismissed in.
  final DateTime? blockPromptDismissedAt;

  /// During a workout, a tap on an exercise for a movement starts it right
  /// away instead of selecting it for a button to confirm.
  final bool oneTapExercise;

  /// Whether the app is drawn light, dark, or as the device is set.
  final AppTheme theme;

  /// The clock times are written on.
  final TimeFormat timeFormat;

  /// Whether dates start with the day or the month.
  final DateOrder dateOrder;

  /// Whether the clock of a timed set fills the screen while it is held: as
  /// it was left by the last one, with no setting of its own.
  final bool holdFullScreen;

  /// How a superset is laid out while it is done.
  final SupersetLayout supersetLayout;

  /// The block in force at [now]: the latest whose start is not after it.
  TrainingBlock? currentBlockAt(DateTime now) =>
      currentBlockOf(trainingBlocks, now);

  /// The block in force now.
  TrainingBlock? get currentBlock => currentBlockAt(DateTime.now());

  /// When the current block started; null without one (everything counts).
  DateTime? get blockStart => currentBlock?.start;

  SettingsState copyWith({
    WeightUnit? unit,
    bool? prefillSets,
    NumberEntry? numberEntry,
    EffortScale? effortScale,
    Object? currentSplitId = _unset,
    Map<int, DateTime>? splitsUsedAt,
    RepMode? defaultRepMode,
    int? defaultReps,
    int? defaultRepRangeMin,
    int? defaultRepRangeMax,
    bool? showHeavyWeightWarning,
    bool? heavyWeightConfirmed,
    List<GraphConfig>? graphs,
    GraphTimeframe? graphRange,
    GraphScope? graphScope,
    bool? effectiveReps,
    RestClock? restClock,
    int? defaultRestSeconds,
    List<TrainingBlock>? trainingBlocks,
    Object? blockPromptDismissedAt = _unset,
    bool? oneTapExercise,
    AppTheme? theme,
    TimeFormat? timeFormat,
    DateOrder? dateOrder,
    bool? holdFullScreen,
    SupersetLayout? supersetLayout,
  }) {
    return SettingsState(
      unit: unit ?? this.unit,
      prefillSets: prefillSets ?? this.prefillSets,
      numberEntry: numberEntry ?? this.numberEntry,
      effortScale: effortScale ?? this.effortScale,
      currentSplitId: identical(currentSplitId, _unset)
          ? this.currentSplitId
          : currentSplitId as int?,
      splitsUsedAt: splitsUsedAt ?? this.splitsUsedAt,
      defaultRepMode: defaultRepMode ?? this.defaultRepMode,
      defaultReps: defaultReps ?? this.defaultReps,
      defaultRepRangeMin: defaultRepRangeMin ?? this.defaultRepRangeMin,
      defaultRepRangeMax: defaultRepRangeMax ?? this.defaultRepRangeMax,
      showHeavyWeightWarning:
          showHeavyWeightWarning ?? this.showHeavyWeightWarning,
      heavyWeightConfirmed: heavyWeightConfirmed ?? this.heavyWeightConfirmed,
      graphs: graphs ?? this.graphs,
      graphRange: graphRange ?? this.graphRange,
      graphScope: graphScope ?? this.graphScope,
      effectiveReps: effectiveReps ?? this.effectiveReps,
      restClock: restClock ?? this.restClock,
      defaultRestSeconds: defaultRestSeconds ?? this.defaultRestSeconds,
      trainingBlocks: trainingBlocks ?? this.trainingBlocks,
      blockPromptDismissedAt: identical(blockPromptDismissedAt, _unset)
          ? this.blockPromptDismissedAt
          : blockPromptDismissedAt as DateTime?,
      oneTapExercise: oneTapExercise ?? this.oneTapExercise,
      theme: theme ?? this.theme,
      timeFormat: timeFormat ?? this.timeFormat,
      dateOrder: dateOrder ?? this.dateOrder,
      holdFullScreen: holdFullScreen ?? this.holdFullScreen,
      supersetLayout: supersetLayout ?? this.supersetLayout,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SettingsState &&
      unit == other.unit &&
      prefillSets == other.prefillSets &&
      numberEntry == other.numberEntry &&
      effortScale == other.effortScale &&
      currentSplitId == other.currentSplitId &&
      _mapEquals(splitsUsedAt, other.splitsUsedAt) &&
      defaultRepMode == other.defaultRepMode &&
      defaultReps == other.defaultReps &&
      defaultRepRangeMin == other.defaultRepRangeMin &&
      defaultRepRangeMax == other.defaultRepRangeMax &&
      showHeavyWeightWarning == other.showHeavyWeightWarning &&
      heavyWeightConfirmed == other.heavyWeightConfirmed &&
      _listEquals(graphs, other.graphs) &&
      graphRange == other.graphRange &&
      graphScope == other.graphScope &&
      effectiveReps == other.effectiveReps &&
      restClock == other.restClock &&
      defaultRestSeconds == other.defaultRestSeconds &&
      _listEquals(trainingBlocks, other.trainingBlocks) &&
      blockPromptDismissedAt == other.blockPromptDismissedAt &&
      oneTapExercise == other.oneTapExercise &&
      theme == other.theme &&
      timeFormat == other.timeFormat &&
      dateOrder == other.dateOrder &&
      holdFullScreen == other.holdFullScreen &&
      supersetLayout == other.supersetLayout;

  @override
  int get hashCode => Object.hash(
    unit,
    prefillSets,
    numberEntry,
    effortScale,
    currentSplitId,
    Object.hashAllUnordered(
      splitsUsedAt.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    defaultRepMode,
    defaultReps,
    defaultRepRangeMin,
    defaultRepRangeMax,
    showHeavyWeightWarning,
    heavyWeightConfirmed,
    Object.hashAll(graphs),
    graphRange,
    effectiveReps,
    restClock,
    // Object.hash takes at most 20 arguments, so the last fields nest.
    Object.hash(
      defaultRestSeconds,
      Object.hashAll(trainingBlocks),
      blockPromptDismissedAt,
      oneTapExercise,
      graphScope,
      theme,
      timeFormat,
      dateOrder,
      holdFullScreen,
      supersetLayout,
    ),
  );

  static const _unset = Object();

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (!b.containsKey(key) || b[key] != value) return false;
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
    'v': settingsVersion,
    'unit': unit.name,
    'prefillSets': prefillSets,
    'numberEntry': numberEntry.name,
    'effortScale': effortScale.name,
    'currentSplitId': currentSplitId,
    'splitsUsedAt': {
      for (final MapEntry(:key, :value) in splitsUsedAt.entries)
        '$key': value.toUtc().toIso8601String(),
    },
    'defaultRepMode': defaultRepMode.name,
    'defaultReps': defaultReps,
    'defaultRepRangeMin': defaultRepRangeMin,
    'defaultRepRangeMax': defaultRepRangeMax,
    'showHeavyWeightWarning': showHeavyWeightWarning,
    'heavyWeightConfirmed': heavyWeightConfirmed,
    'graphs': graphs.map((graph) => graph.toJson()).toList(),
    'graphRange': graphRange.name,
    'graphScope': graphScope.name,
    'effectiveReps': effectiveReps,
    'restClock': restClock.name,
    'defaultRestSeconds': defaultRestSeconds,
    'trainingBlocks': [for (final block in trainingBlocks) block.toJson()],
    'blockPromptDismissedAt': blockPromptDismissedAt?.toUtc().toIso8601String(),
    'oneTapExercise': oneTapExercise,
    'theme': theme.name,
    'timeFormat': timeFormat.name,
    'dateOrder': dateOrder.name,
    'holdFullScreen': holdFullScreen,
    'supersetLayout': supersetLayout.name,
  };
}

class SettingsCubit extends HydratedCubit<SettingsState> {
  SettingsCubit({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(SettingsState());

  final DateTime Function() _now;

  /// What [read] gives, each time it is something else than before; what it
  /// gives now is not sent.
  Stream<T> changesOf<T>(T Function(SettingsState state) read) {
    var last = read(state);
    return stream.map(read).where((value) {
      if (value == last) return false;
      last = value;
      return true;
    });
  }

  void setUnit(WeightUnit unit) => emit(state.copyWith(unit: unit));

  void setPrefillSets(bool value) => emit(state.copyWith(prefillSets: value));

  void setNumberEntry(NumberEntry entry) =>
      emit(state.copyWith(numberEntry: entry));

  void setEffortScale(EffortScale scale) =>
      emit(state.copyWith(effortScale: scale));

  /// Makes [splitId] the current split. [previous], the split that was
  /// current until now, counts as just used, so it lists right below it.
  void setCurrentSplit(int? splitId, {int? previous}) => emit(
    state.copyWith(
      currentSplitId: splitId,
      splitsUsedAt: previous == null || previous == splitId
          ? null
          : {...state.splitsUsedAt, previous: _now()},
    ),
  );

  /// Drops a deleted split, and makes the current split follow the most
  /// recently trained one again when it was the deleted one.
  void forgetSplit(int splitId) => emit(
    state.copyWith(
      currentSplitId: state.currentSplitId == splitId
          ? null
          : state.currentSplitId,
      splitsUsedAt: {...state.splitsUsedAt}..remove(splitId),
    ),
  );

  void setDefaultRepMode(RepMode mode) =>
      emit(state.copyWith(defaultRepMode: mode));

  void setDefaultReps(int reps) {
    if (reps < 1) return;
    emit(state.copyWith(defaultReps: reps));
  }

  void setDefaultRepRange({required int min, required int max}) {
    if (min < 1 || max <= min) return;
    emit(state.copyWith(defaultRepRangeMin: min, defaultRepRangeMax: max));
  }

  /// Makes [target] what new planned sets start with: fixed reps or a
  /// range. The other kind keeps its numbers for when it is picked again.
  void setDefaultSetTarget(SetTarget target) {
    final max = target.maxReps;
    if (target.minReps < 1 || (max != null && max <= target.minReps)) return;
    emit(
      max == null
          ? state.copyWith(
              defaultRepMode: RepMode.fixed,
              defaultReps: target.minReps,
            )
          : state.copyWith(
              defaultRepMode: RepMode.range,
              defaultRepRangeMin: target.minReps,
              defaultRepRangeMax: max,
            ),
    );
  }

  void setShowHeavyWeightWarning(bool value) =>
      emit(state.copyWith(showHeavyWeightWarning: value));

  void confirmHeavyWeight() => emit(state.copyWith(heavyWeightConfirmed: true));

  void addGraph(GraphConfig graph) =>
      emit(state.copyWith(graphs: [...state.graphs, graph]));

  void updateGraph(int index, GraphConfig graph) {
    if (index < 0 || index >= state.graphs.length) return;
    final graphs = [...state.graphs]..[index] = graph;
    emit(state.copyWith(graphs: graphs));
  }

  /// Drops the graphs of a deleted exercise.
  void forgetExercise(int exerciseId) => emit(
    state.copyWith(
      graphs: [
        for (final graph in state.graphs)
          if (graph.exerciseId != exerciseId) graph,
      ],
    ),
  );

  void setGraphRange(GraphTimeframe range) =>
      emit(state.copyWith(graphRange: range));

  void setGraphScope(GraphScope scope) =>
      emit(state.copyWith(graphScope: scope));

  void setHoldFullScreen(bool value) =>
      emit(state.copyWith(holdFullScreen: value));

  void setSupersetLayout(SupersetLayout layout) =>
      emit(state.copyWith(supersetLayout: layout));

  void setTheme(AppTheme theme) => emit(state.copyWith(theme: theme));

  void setTimeFormat(TimeFormat format) =>
      emit(state.copyWith(timeFormat: format));

  void setDateOrder(DateOrder order) => emit(state.copyWith(dateOrder: order));

  void setEffectiveReps(bool value) =>
      emit(state.copyWith(effectiveReps: value));

  void setOneTapExercise(bool value) =>
      emit(state.copyWith(oneTapExercise: value));

  void setRestClock(RestClock clock) => emit(state.copyWith(restClock: clock));

  /// Makes [seconds] (within 0:15 to 10:00, on a 15 second step) the rest of
  /// exercises without one of their own.
  void setDefaultRest(int seconds) =>
      emit(state.copyWith(defaultRestSeconds: clampRest(seconds)));

  /// Starts a block at [start] (today, or backdated when the user came
  /// back a while ago). Ignored when [start] is in the future or before
  /// the current block's start; a block already starting at [start] is
  /// replaced. [name] blank reads as no name, [carryOverPercent] null
  /// starts weights blank.
  void startTrainingBlock({
    required DateTime start,
    String? name,
    int? carryOverPercent,
  }) {
    final now = _now();
    if (start.isAfter(now)) return;
    final current = state.currentBlockAt(now);
    if (current != null && start.isBefore(current.start)) return;
    final block = TrainingBlock(
      start: start,
      carryOverPercent: carryOverPercent,
    ).withName(name);
    emit(
      state.copyWith(
        trainingBlocks: [
          for (final existing in state.trainingBlocks)
            if (!existing.start.isAtSameMomentAs(start)) existing,
          block,
        ],
      ),
    );
  }

  /// Renames the current block; a blank [name] clears it. Without a
  /// current block there is nothing to rename.
  void renameTrainingBlock(String? name) {
    final current = state.currentBlockAt(_now());
    if (current == null) return;
    emit(
      state.copyWith(
        trainingBlocks: [
          for (final block in state.trainingBlocks)
            if (block == current) block.withName(name) else block,
        ],
      ),
    );
  }

  /// Undo recording a new block: drops the current one, so the previous
  /// block, or everything, is back in view. One that starts later (restored,
  /// or the clock moved) stays.
  void undoTrainingBlock() {
    final current = state.currentBlockAt(_now());
    if (current == null) return;
    emit(
      state.copyWith(
        trainingBlocks: [
          for (final block in state.trainingBlocks)
            if (block != current) block,
        ],
      ),
    );
  }

  /// Remembers when the new-block prompt was dismissed, so it does not
  /// come back for the same gap.
  void dismissBlockPrompt() =>
      emit(state.copyWith(blockPromptDismissedAt: _now()));

  void removeGraph(int index) {
    if (index < 0 || index >= state.graphs.length) return;
    final graphs = [...state.graphs]..removeAt(index);
    emit(state.copyWith(graphs: graphs));
  }

  /// Takes on settings saved elsewhere (a restored backup's), read like
  /// the app's own saved settings, so an older or damaged copy falls back
  /// to defaults field by field.
  void restore(Map<String, dynamic> json) => emit(SettingsState.fromJson(json));

  /// [restore] for a backup that was added ([merge]): what the settings name
  /// goes by another id here, and what did not come along is left out.
  void restoreAdded(Map<String, dynamic> json, BackupMerge merge) {
    final saved = SettingsState.fromJson(json);
    final BackupMerge(:splitIds, :exerciseIds, :variantIds) = merge;
    emit(
      saved.copyWith(
        currentSplitId: splitIds[saved.currentSplitId] ?? state.currentSplitId,
        splitsUsedAt: {
          ...state.splitsUsedAt,
          for (final MapEntry(key: id, value: at) in saved.splitsUsedAt.entries)
            ?splitIds[id]: at,
        },
        graphs: [
          for (final graph in saved.graphs)
            if (exerciseIds[graph.exerciseId] case final id?)
              GraphConfig(
                exerciseId: id,
                metric: graph.metric,
                variantId: switch (graph.variantId) {
                  final variant? => variantIds[(graph.exerciseId, variant)],
                  null => null,
                },
              ),
        ],
      ),
    );
  }

  @override
  SettingsState? fromJson(Map<String, dynamic> json) =>
      SettingsState.fromJson(json);

  @override
  Map<String, dynamic>? toJson(SettingsState state) => state.toJson();

  static SettingsCubit? maybeOf(BuildContext context) {
    try {
      return context.read<SettingsCubit>();
    } on ProviderNotFoundException {
      return null;
    }
  }
}
