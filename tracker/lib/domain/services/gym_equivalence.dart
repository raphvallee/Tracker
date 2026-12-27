import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/analytics.dart';

// The same weight can feel lighter or heavier from gym to gym on machines
// and cables (pulleys, cams, stacks), never on plates or dumbbells. Each gym
// keeps a factor per machine: home kilograms per kilogram there, so 0.9
// means 100 kg there is 90 kg at home. The primary gym is home, at 1. The
// ratio belongs to one pair of machines: a gym has no overall factor, and a
// machine not measured there yet has none ([FactorSource.unknown]), so its
// weights are never converted.

/// Whether [exercise]'s weights differ from gym to gym: machines and
/// cables do, unless it is held for a time.
bool convertsAcrossGyms(Exercise exercise) =>
    !exercise.timed &&
    (exercise.equipment.contains(Equipment.machine) ||
        exercise.equipment.contains(Equipment.cable));

/// Factors outside this range are taken for a mistake, not a gym. A 2:1
/// pulley against a 1:1 one is exactly 2, and some cable stacks run 4:1, so
/// the range takes those with room for a noisy workout. The limit is the same
/// both ways round: neither machine reads more than five times the other.
const double maxGymFactor = 5.0;
const double minGymFactor = 1 / maxGymFactor;

/// Whether [factor] is within [minGymFactor] and [maxGymFactor], with room
/// for what a change of unit rounds off.
bool isPlausibleFactor(double factor) =>
    factor >= minGymFactor - 1e-9 && factor <= maxGymFactor + 1e-9;

/// A factor worked out from workouts at two gyms.
class FactorEstimate {
  const FactorEstimate({
    required this.factor,
    required this.samples,
    required this.spread,
  });

  final double factor;

  /// The workouts at the other gym it came from.
  final int samples;

  /// How far those workouts typically sit from [factor].
  final double spread;
}

const double _bandwidthDays = 45;
const double _windowDays = 180;
const double _minTrendSpanDays = 7;

/// How far past the home workouts the Across gyms chart draws their trend.
/// Factors never read it there ([_isBetween]).
const double _extrapolationDays = 30;

/// How far a home workout may be from a workout elsewhere, on either side,
/// for a factor to be read from the two.
const double _maxGapDays = 60;

/// The most a trend may climb or fall per day, as a share of its level:
/// 12% a month. Two close noisy workouts must not make a steep line.
const double _maxDailyChange = 0.004;

/// [exerciseId]'s factor at [gymId] against [homeGymId], from past workouts
/// only: each workout at [gymId] is set against the home estimated 1RM on
/// its day, read from the home workouts around it, so getting stronger
/// between two visits never reads as a lighter gym. A workout with no home
/// workout after it yet waits for one: the home trend is never carried past
/// the last home workout, so nothing assumes progress. The factor is the
/// recency-weighted median of those ratios. Null without a workout at
/// [gymId] between home workouts. Sets read as for every 1RM ([oneRmOf]).
FactorEstimate? estimateExerciseFactor(
  List<WorkoutSession> sessions, {
  required int exerciseId,
  required int homeGymId,
  required int gymId,
  DateTime? now,
  Duration halfLife = const Duration(days: 180),
}) {
  final home = <_Point>[];
  final away = <_Point>[];
  DateTime? latest;
  for (final session in sessions) {
    final bucket = session.gymId == homeGymId
        ? home
        : session.gymId == gymId
        ? away
        : null;
    if (bucket == null) continue;
    final best = _bestOneRm(session, exerciseId);
    if (best == null) continue;
    bucket.add(_Point(_dayOf(session.startTime), best));
    if (latest == null || session.startTime.isAfter(latest)) {
      latest = session.startTime;
    }
  }
  if (home.isEmpty || away.isEmpty) return null;
  final today = _dayOf(now ?? latest!);
  final halfLifeDays = halfLife.inHours / 24;
  final ratios = <_Weighted>[];
  for (final point in away) {
    if (!_isBetween(home, point.day)) continue;
    final predicted = _trendAt(home, point.day);
    if (predicted == null || predicted <= 0) continue;
    final ratio = predicted / point.value;
    if (!isPlausibleFactor(ratio)) continue;
    final age = math.max(0.0, today - point.day);
    final weight = halfLifeDays <= 0
        ? 1.0
        : math.pow(0.5, age / halfLifeDays).toDouble();
    ratios.add(_Weighted(ratio, weight));
  }
  if (ratios.isEmpty) return null;
  final factor = _weightedMedian(ratios);
  final spread = _weightedMedian([
    for (final ratio in ratios)
      _Weighted((ratio.value - factor).abs(), ratio.weight),
  ]);
  return FactorEstimate(factor: factor, samples: ratios.length, spread: spread);
}

/// The best working set of [exerciseId] in [session] as an estimated 1RM
/// ([oneRmOf]); null when it has none with a weight that gives one.
double? _bestOneRm(WorkoutSession session, int exerciseId) {
  double? best;
  for (final set in session.sets) {
    if (set.exerciseId != exerciseId || set.isWarmup || set.weight <= 0) {
      continue;
    }
    final oneRm = oneRmOf(weight: set.weight, reps: set.reps, rpe: set.rpe);
    if (oneRm == null) continue;
    if (best == null || oneRm > best) best = oneRm;
  }
  return best;
}

/// Whether [day] has a home workout within [_maxGapDays] before it and
/// another within as many after it (one on the day itself is both).
bool _isBetween(List<_Point> home, double day) {
  var before = false;
  var after = false;
  for (final point in home) {
    final gap = point.day - day;
    if (gap <= 0 && gap >= -_maxGapDays) before = true;
    if (gap >= 0 && gap <= _maxGapDays) after = true;
  }
  return before && after;
}

/// The home estimated 1RM the trend gives for [day]: a line weighted to the
/// home workouts nearest it, within half a year. Null when there are none.
double? _trendAt(List<_Point> home, double day) {
  final near = [
    for (final point in home)
      if ((point.day - day).abs() <= _windowDays) point,
  ];
  if (near.isEmpty) return null;
  var first = near.first.day;
  var last = near.first.day;
  for (final point in near) {
    first = math.min(first, point.day);
    last = math.max(last, point.day);
  }
  final at = day.clamp(first - _extrapolationDays, last + _extrapolationDays);
  double weightOf(_Point point) {
    final distance = (point.day - at) / _bandwidthDays;
    return math.exp(-0.5 * distance * distance);
  }

  var total = 0.0;
  var sumDay = 0.0;
  var sumValue = 0.0;
  for (final point in near) {
    final weight = weightOf(point);
    total += weight;
    sumDay += weight * point.day;
    sumValue += weight * point.value;
  }
  final meanDay = sumDay / total;
  final meanValue = sumValue / total;
  var spreadDays = 0.0;
  var covariance = 0.0;
  for (final point in near) {
    final weight = weightOf(point);
    spreadDays += weight * (point.day - meanDay) * (point.day - meanDay);
    covariance += weight * (point.day - meanDay) * (point.value - meanValue);
  }
  final variance = spreadDays / total;
  if (variance < _minTrendSpanDays * _minTrendSpanDays) return meanValue;
  final limit = meanValue * _maxDailyChange;
  final slope = (covariance / spreadDays).clamp(-limit, limit);
  return meanValue + slope * (at - meanDay);
}

/// One session of an exercise on its trend across gyms: its best working
/// set as an estimated 1RM, as logged and as at the primary gym.
class GymTrendPoint {
  const GymTrendPoint({
    required this.date,
    required this.gymId,
    required this.logged,
    required this.atHome,
  });

  final DateTime date;
  final int? gymId;
  final double logged;
  final double atHome;
}

/// [exerciseId]'s sessions as [GymTrendPoint]s, oldest first, each brought
/// home by its gym's factor. A session [machineWeight] cannot bring home has
/// no point.
List<GymTrendPoint> gymTrendOf(
  List<WorkoutSession> sessions,
  int exerciseId,
  List<Gym> gyms,
) {
  final home = homeGymOf(gyms)?.id;
  final points = <GymTrendPoint>[];
  for (final session in sessions) {
    final best = _bestOneRm(session, exerciseId);
    if (best == null) continue;
    final atHome = machineWeight(
      gyms,
      exerciseId,
      best,
      fromGymId: session.gymId,
      toGymId: home,
    );
    if (atHome == null) continue;
    points.add(
      GymTrendPoint(
        date: session.startTime,
        gymId: session.gymId,
        logged: best,
        atHome: atHome,
      ),
    );
  }
  return points..sort((a, b) => a.date.compareTo(b.date));
}

/// The home trend through [points] at [date]: the line
/// [estimateExerciseFactor] measures other gyms against, drawn up to a month
/// past the home workouts. Null far from any workout at [homeGymId].
double? homeTrendAt(List<GymTrendPoint> points, int homeGymId, DateTime date) {
  final home = [
    for (final point in points)
      if (point.gymId == homeGymId) _Point(_dayOf(point.date), point.logged),
  ];
  return home.isEmpty ? null : _trendAt(home, _dayOf(date));
}

double _dayOf(DateTime time) =>
    time.millisecondsSinceEpoch / Duration.millisecondsPerDay;

class _Point {
  const _Point(this.day, this.value);

  final double day;
  final double value;
}

class _Weighted {
  const _Weighted(this.value, this.weight);

  final double value;
  final double weight;
}

double _weightedMedian(List<_Weighted> values) {
  final sorted = [...values]..sort((a, b) => a.value.compareTo(b.value));
  final total = sorted.fold(0.0, (sum, value) => sum + value.weight);
  var running = 0.0;
  for (final value in sorted) {
    running += value.weight;
    if (running >= total / 2) return value.value;
  }
  return sorted.last.value;
}

/// Where a factor comes from.
enum FactorSource {
  /// The primary gym: the baseline, always 1.
  home,

  /// Set by hand.
  manual,

  /// Estimated from workouts at both gyms.
  estimated,

  /// Not measured here yet: nothing to convert with. The value is a
  /// placeholder 1 that is never used to convert.
  unknown,
}

/// One machine's factor at one gym, and where it comes from.
class GymFactor {
  const GymFactor(
    this.value,
    this.source, {
    this.samples = 0,
    this.spread = 0,
    this.estimate,
  });

  static const home = GymFactor(1, FactorSource.home);

  final double value;
  final FactorSource source;

  /// The workouts the estimate came from.
  final int samples;
  final double spread;

  /// The estimate, also kept while a factor set by hand is in use.
  final double? estimate;

  static const unknown = GymFactor(1, FactorSource.unknown);

  /// Whether there is a factor to convert with.
  bool get isKnown => source != FactorSource.unknown;

  /// How far [value] may be off: nothing at home or for a factor set by
  /// hand, the workouts' spread for an estimate (at least 5% for one
  /// workout, narrowing with more). Nothing for an unknown factor, which
  /// never converts.
  double get band => switch (source) {
    FactorSource.home || FactorSource.manual || FactorSource.unknown => 0,
    FactorSource.estimated => math.max(
      spread,
      0.05 / math.sqrt(math.max(samples, 1)),
    ),
  };
}

/// [exerciseId]'s factor at [gym]: 1 at the primary gym, else the one set
/// by hand or the estimate; [GymFactor.unknown] before the machine is
/// measured there.
GymFactor gymFactorOf(Gym gym, int exerciseId) {
  if (gym.isPrimary) return GymFactor.home;
  final row = _rowOf(gym.perExerciseMultipliers, exerciseId);
  if (row == null) return GymFactor.unknown;
  return GymFactor(
    row.multiplier,
    row.manual ? FactorSource.manual : FactorSource.estimated,
    samples: row.samples,
    spread: row.spread,
    estimate: _estimateOf(row),
  );
}

/// [row]'s estimate. Rows from before estimates were kept apart from the
/// factor in use were all estimates.
double? _estimateOf(GymExerciseMultiplier row) =>
    row.estimate ?? (row.manual ? null : row.multiplier);

GymExerciseMultiplier? _rowOf(
  List<GymExerciseMultiplier> rows,
  int exerciseId,
) {
  for (final row in rows) {
    if (row.exerciseId == exerciseId) return row;
  }
  return null;
}

// The one rule for whether a machine set may be compared with another: graphs,
// stats, PRs and suggestions all ask it, and leave out what it refuses rather
// than count it as logged (`docs/internals/06_gym-factors.md`).

/// The gym weights are brought home to: the primary one, else the first, as
/// a workout starts at; null when none is saved.
Gym? homeGymOf(List<Gym> gyms) {
  for (final gym in gyms) {
    if (gym.isPrimary) return gym;
  }
  return gyms.firstOrNull;
}

/// How kilograms carry between two gyms: times one factor, over the other.
/// Kept apart so that no caller rounds them into one ratio first.
typedef _Rate = ({double times, double over});

const _Rate _asIs = (times: 1, over: 1);

_Rate? _rateOf(List<Gym> gyms, int exerciseId, int? fromGymId, int? toGymId) {
  if (fromGymId == null) return gyms.isEmpty ? _asIs : null;
  if (fromGymId == toGymId) return _asIs;
  final conversion = gymConversionOf(
    converts: true,
    gyms: gyms,
    exerciseId: exerciseId,
    fromGymId: fromGymId,
    toGymId: toGymId,
  );
  return conversion != null && conversion.isKnown
      ? (times: conversion.fromFactor.value, over: conversion.toFactor.value)
      : null;
}

/// [kilograms] of [exerciseId]'s machine or cable at [fromGymId] as
/// kilograms at [toGymId]; null when the two cannot be compared, so the set
/// is left out. A machine compares with itself at the same gym, else only
/// when both gyms exist and it is measured at both. A set without a gym
/// compares only while [gyms] is empty: then there is no other machine it
/// could be. Ask only for what [convertsAcrossGyms]; everything else always
/// compares.
double? machineWeight(
  List<Gym> gyms,
  int exerciseId,
  double kilograms, {
  required int? fromGymId,
  required int? toGymId,
}) {
  final rate = _rateOf(gyms, exerciseId, fromGymId, toGymId);
  return rate == null ? null : kilograms * rate.times / rate.over;
}

/// [machineWeight] as a load to put on the machine: rounded to one it makes
/// ([roundToLoad]) when the conversion moved it.
double? machineLoad(
  List<Gym> gyms,
  int exerciseId,
  double kilograms,
  WeightUnit unit, {
  required int? fromGymId,
  required int? toGymId,
}) {
  final here = machineWeight(
    gyms,
    exerciseId,
    kilograms,
    fromGymId: fromGymId,
    toGymId: toGymId,
  );
  return here == null || here == kilograms ? here : roundToLoad(here, unit);
}

/// Logged weights as they count at the home gym ([homeGymOf]), for graphs
/// and stats.
class HomeWeights {
  HomeWeights(this._gyms, Iterable<Exercise> exercises)
    : _machines = {
        for (final exercise in exercises)
          if (convertsAcrossGyms(exercise)) exercise.id,
      },
      _home = homeGymOf(_gyms)?.id;

  /// Every weight as logged: for data with no machines to tell apart.
  HomeWeights.asLogged() : this(const [], const []);

  final List<Gym> _gyms;
  final Set<int> _machines;
  final int? _home;

  /// Each answer of [_rateOf], by gym then exercise: a graph asks for every
  /// set.
  final _rates = <int?, Map<int, _Rate?>>{};

  /// [kilograms] of [exerciseId] logged at [gymId] as home kilograms; null
  /// when [machineWeight] refuses them. Plates and dumbbells weigh the same
  /// everywhere.
  double? of(double kilograms, {required int exerciseId, required int? gymId}) {
    if (!_machines.contains(exerciseId)) return kilograms;
    final atGym = _rates[gymId] ??= {};
    var rate = atGym[exerciseId];
    if (rate == null) {
      if (atGym.containsKey(exerciseId)) return null;
      rate = atGym[exerciseId] = _rateOf(_gyms, exerciseId, gymId, _home);
      if (rate == null) return null;
    }
    return kilograms * rate.times / rate.over;
  }

  /// Changes when any answer of [of] may have.
  int get fingerprint {
    final machines = _machines.toList()..sort();
    return Object.hashAll([
      for (final gym in _gyms) ...[
        gym.id,
        gym.isPrimary,
        for (final id in machines) ...[
          gymFactorOf(gym, id).source,
          gymFactorOf(gym, id).value,
        ],
      ],
      ...machines,
    ]);
  }
}

/// One machine's weights carried from the gym it was last done at to the
/// gym of this workout.
class GymConversion {
  const GymConversion({
    required this.from,
    required this.to,
    required this.fromFactor,
    required this.toFactor,
  });

  final Gym from;
  final Gym to;
  final GymFactor fromFactor;
  final GymFactor toFactor;

  /// Whether both machines are measured, so weights carry across. Else
  /// last time's weights are only what was logged at [from].
  bool get isKnown => fromFactor.isKnown && toFactor.isKnown;

  /// Kilograms at [from] as kilograms at [to]; unchanged while either
  /// machine is not measured ([isKnown]).
  double convert(double kilograms) =>
      isKnown ? kilograms * fromFactor.value / toFactor.value : kilograms;

  /// Whether the conversion hangs on [to]'s factor; else on [from]'s, the
  /// workout being at home.
  bool get hangsOnTo => toFactor.source != FactorSource.home;

  /// The gym whose factor the conversion hangs on, and that factor.
  Gym get basisGym => hangsOnTo ? to : from;
  GymFactor get basis => hangsOnTo ? toFactor : fromFactor;

  /// [kilograms] at [from] as a likely range at [to], from how sure both
  /// factors are ([GymFactor.band]).
  ({double low, double high}) rangeOf(double kilograms) {
    if (!isKnown) return (low: kilograms, high: kilograms);
    // Within the limit: a wide spread must not divide by nothing.
    double low(GymFactor factor) =>
        math.max(minGymFactor, factor.value - factor.band);
    double high(GymFactor factor) =>
        math.min(maxGymFactor, factor.value + factor.band);
    return (
      low: kilograms * low(fromFactor) / high(toFactor),
      high: kilograms * high(fromFactor) / low(toFactor),
    );
  }

  /// The factor [basisGym] gets when [fromKilograms] at [from] feels like
  /// [toKilograms] at [to].
  double factorFor({
    required double fromKilograms,
    required double toKilograms,
  }) => hangsOnTo
      ? fromKilograms * fromFactor.value / toKilograms
      : toKilograms * toFactor.value / fromKilograms;
}

/// How [exerciseId] done at [fromGymId] carries to [toGymId]; null when
/// it does not convert ([converts] false: plates, dumbbells, bodyweight),
/// at the same gym, or when either gym is unknown.
GymConversion? gymConversionOf({
  required bool converts,
  required List<Gym> gyms,
  required int exerciseId,
  required int? fromGymId,
  required int? toGymId,
}) {
  if (!converts || fromGymId == null || toGymId == null) return null;
  if (fromGymId == toGymId) return null;
  Gym? from;
  Gym? to;
  for (final gym in gyms) {
    if (gym.id == fromGymId) from = gym;
    if (gym.id == toGymId) to = gym;
  }
  if (from == null || to == null) return null;
  return GymConversion(
    from: from,
    to: to,
    fromFactor: gymFactorOf(from, exerciseId),
    toFactor: gymFactorOf(to, exerciseId),
  );
}

/// [kilograms] rounded to the nearest load a stack or plates make in
/// [unit]: 2.5 kg, or 5 lb. A weight nearer to none than to the first step
/// stays as it is: rounded away, it would read as no weight.
double roundToLoad(double kilograms, WeightUnit unit) {
  final step = unit == WeightUnit.kilograms ? 2.5 : 5.0;
  final shown = unit.fromKilograms(kilograms);
  final steps = (shown / step).round();
  return steps == 0 ? kilograms : unit.toKilograms(steps * step);
}

/// [gym]'s factor rows worked out again from [sessions] for [exerciseIds]
/// (the machines and cables): a new estimate replaces an estimate, a factor
/// set by hand stays and only learns the new estimate, and an estimate with
/// no workouts left to come from goes.
List<GymExerciseMultiplier> refreshedFactors(
  Gym gym,
  List<WorkoutSession> sessions, {
  required int homeGymId,
  required Iterable<int> exerciseIds,
  DateTime? now,
}) {
  final ids = {
    ...exerciseIds,
    for (final row in gym.perExerciseMultipliers)
      if (row.manual) row.exerciseId,
  };
  final rows = <GymExerciseMultiplier>[];
  for (final id in ids) {
    final estimate = estimateExerciseFactor(
      sessions,
      exerciseId: id,
      homeGymId: homeGymId,
      gymId: gym.id,
      now: now,
    );
    final kept = _rowOf(gym.perExerciseMultipliers, id);
    if (kept != null && kept.manual) {
      rows.add(
        GymExerciseMultiplier(
          exerciseId: id,
          multiplier: kept.multiplier,
          manual: true,
          estimate: estimate?.factor,
          samples: estimate?.samples ?? 0,
          spread: estimate?.spread ?? 0,
        ),
      );
    } else if (estimate != null) {
      rows.add(
        GymExerciseMultiplier(
          exerciseId: id,
          multiplier: estimate.factor,
          estimate: estimate.factor,
          samples: estimate.samples,
          spread: estimate.spread,
        ),
      );
    }
  }
  return rows;
}

/// [rows] with [exerciseId]'s factor set by hand to [factor], its estimate
/// kept beside it.
List<GymExerciseMultiplier> withManualFactor(
  List<GymExerciseMultiplier> rows,
  int exerciseId,
  double factor,
) {
  final kept = _rowOf(rows, exerciseId);
  return [
    for (final row in rows)
      if (row.exerciseId != exerciseId) row,
    GymExerciseMultiplier(
      exerciseId: exerciseId,
      multiplier: factor,
      manual: true,
      estimate: kept == null ? null : _estimateOf(kept),
      samples: kept?.samples ?? 0,
      spread: kept?.spread ?? 0,
    ),
  ];
}

/// [rows] with [exerciseId] back on its estimate; without one, the machine
/// is not measured there any more.
List<GymExerciseMultiplier> withoutManualFactor(
  List<GymExerciseMultiplier> rows,
  int exerciseId,
) {
  final kept = _rowOf(rows, exerciseId);
  final estimate = kept == null ? null : _estimateOf(kept);
  return [
    for (final row in rows)
      if (row.exerciseId != exerciseId) row,
    if (kept != null && estimate != null)
      GymExerciseMultiplier(
        exerciseId: exerciseId,
        multiplier: estimate,
        estimate: estimate,
        samples: kept.samples,
        spread: kept.spread,
      ),
  ];
}

/// [gyms] with [homeId] made the primary gym: every factor set by hand
/// measured against it instead, so a machine keeps reading the same against
/// the new home. That takes the new home's factor for the same machine: a
/// factor set by hand on a machine the new home has none for is dropped, as
/// nothing links the two, and so is one that would leave the limit
/// ([isPlausibleFactor]). The old home learns the new home's factors set by
/// hand, turned around. Estimates are worked out again afterwards
/// ([refreshedFactors]).
List<Gym> rebasedOn(List<Gym> gyms, int homeId) {
  Gym? home;
  for (final gym in gyms) {
    if (gym.id == homeId) home = gym;
  }
  if (home == null || home.isPrimary) return gyms;
  // The new home's factors as they were, read before any gym changes.
  final homeFactors = {
    for (final row in home.perExerciseMultipliers) row.exerciseId: row,
  };
  for (final gym in gyms) {
    if (gym.id == homeId) {
      gym
        ..isPrimary = true
        ..perExerciseMultipliers = const [];
      continue;
    }
    if (gym.isPrimary) {
      gym
        ..perExerciseMultipliers = [
          for (final row in homeFactors.values)
            if (row.manual)
              GymExerciseMultiplier(
                exerciseId: row.exerciseId,
                multiplier: 1 / row.multiplier,
                manual: true,
              ),
        ]
        ..isPrimary = false;
      continue;
    }
    gym.perExerciseMultipliers = [
      for (final row in gym.perExerciseMultipliers)
        if (!row.manual)
          row
        else if (homeFactors[row.exerciseId] case final base?
            when isPlausibleFactor(row.multiplier / base.multiplier))
          GymExerciseMultiplier(
            exerciseId: row.exerciseId,
            multiplier: row.multiplier / base.multiplier,
            manual: true,
          ),
    ];
  }
  return gyms;
}

/// [setups] with [exerciseId]'s note set to [note]; an empty note removes
/// it.
List<GymMachineSetup> withSetupNote(
  List<GymMachineSetup> setups,
  int exerciseId,
  String note,
) {
  final trimmed = note.trim();
  return [
    for (final setup in setups)
      if (setup.exerciseId != exerciseId) setup,
    if (trimmed.isNotEmpty)
      GymMachineSetup(exerciseId: exerciseId, note: trimmed),
  ];
}

/// [gym]'s setup note for [exerciseId]; null without one.
String? setupNoteOf(Gym gym, int exerciseId) {
  for (final setup in gym.machineSetups) {
    if (setup.exerciseId == exerciseId) return setup.note;
  }
  return null;
}

/// [unavailable] with [exerciseId] taken out when the gym has it
/// ([available]), else in it once.
List<int> withAvailability(
  List<int> unavailable,
  int exerciseId, {
  required bool available,
}) => [
  for (final id in unavailable)
    if (id != exerciseId) id,
  if (!available) exerciseId,
];
