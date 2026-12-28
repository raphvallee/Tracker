import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/analytics.dart';
import 'package:tracker/domain/services/exercise_machines.dart';

// The number on a machine or cable is not the load the lifter moves:
// pulleys, cams and levers differ from gym to gym, plates and dumbbells do
// not. Each gym keeps a factor per machine: home kilograms per kilogram
// there, so 0.9 means 100 kg there is 90 kg at home. It only ever comes from
// logged workouts, never from what the lifter thinks the ratio is. The
// primary gym is home, at 1. The ratio belongs to one pair of machines: a
// gym has no overall factor, and a machine not measured there yet has none
// ([FactorSource.unknown]), so its weights are never converted. A gym with
// two of them names them ([ExerciseMachine]), and each then has its own
// factor against the most used one at home.
//
// An exercise can come in variants the person tells apart by feel
// ([ExerciseVariant]). Each is a world of its own: a baseline, factors and
// a trend per variant, and no way to carry a weight from one to another.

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

/// After how long a workout weighs half as much in a factor.
const double _halfLifeDays = 180;

/// The most a trend may climb or fall per day, as a share of its level:
/// 12% a month. Two close noisy workouts must not make a steep line.
const double _maxDailyChange = 0.004;

/// Which machine a set was done on, as far as weights can tell: a named one
/// ([ExerciseMachine.id]), else the one a gym has without a name. Two sets
/// of an exercise on the same slot always compare as logged.
typedef MachineSlot = ({int? machineId, int? gymId});

/// The slot of a set of [exercise] logged with [machineId] at [gymId]. A set
/// logged before the exercise had machines there belongs to the one that
/// stands for them ([ExerciseMachine.earlier]).
MachineSlot machineSlotOf(
  Exercise exercise, {
  required int? machineId,
  required int? gymId,
}) {
  if (machineId != null) return (machineId: machineId, gymId: null);
  for (final machine in exercise.machines) {
    if (machine.earlier && machine.gymId == gymId) {
      return (machineId: machine.id, gymId: null);
    }
  }
  return (machineId: null, gymId: gymId);
}

/// [exercise]'s machine with [id]; null without one.
ExerciseMachine? machineById(Exercise exercise, int? id) {
  if (id == null) return null;
  for (final machine in exercise.machines) {
    if (machine.id == id) return machine;
  }
  return null;
}

/// The machines of [exercise] that can be picked at [gymId] ([standsAt]).
List<ExerciseMachine> machinesAt(Exercise exercise, int? gymId) =>
    !convertsAcrossGyms(exercise)
    ? const []
    : [
        for (final machine in exercise.machines)
          if (standsAt(machine, gymId)) machine,
      ];

/// The variant the machine at [slot] is; null while [exercise] has none, and
/// at a gym where nobody said which it is yet.
ExerciseVariant? variantOf(Exercise exercise, MachineSlot slot) =>
    variantById(exercise, machineById(exercise, slot.machineId)?.variantId);

/// Whether weights may ever compare between two machines of [exercise]: with
/// variants, only when both are known to be the same one.
bool _sameVariant(Exercise exercise, MachineSlot a, MachineSlot b) {
  if (exercise.variants.isEmpty) return true;
  final variant = variantOf(exercise, a);
  return variant != null && variant.id == variantOf(exercise, b)?.id;
}

/// [sessions] with only those sets of [exercise] that were done on its
/// variant [variantId]. All of them without variants, or for null.
List<WorkoutSession> sessionsOfVariant(
  List<WorkoutSession> sessions,
  Exercise exercise,
  int? variantId,
) => exercise.variants.isEmpty || variantId == null
    ? sessions
    : sessionsWithSets(
        sessions,
        (session, set) =>
            set.exerciseId != exercise.id ||
            variantOf(
                  exercise,
                  machineSlotOf(
                    exercise,
                    machineId: set.machineId,
                    gymId: session.gymId,
                  ),
                )?.id ==
                variantId,
      );

/// The variant of [exercise] most workouts in [sessions] were done on, the
/// newest one between equals: what a graph or a page opens on. Null without
/// variants.
int? mainVariantOf(Exercise exercise, List<WorkoutSession> sessions) {
  if (exercise.variants.isEmpty) return null;
  final uses = <int, (int, DateTime)>{};
  for (final session in sessions) {
    final done = {
      for (final set in session.sets)
        if (set.exerciseId == exercise.id && !set.isWarmup)
          ?variantOf(
            exercise,
            machineSlotOf(
              exercise,
              machineId: set.machineId,
              gymId: session.gymId,
            ),
          )?.id,
    };
    for (final id in done) {
      final (count, last) = uses[id] ?? (0, session.startTime);
      uses[id] = (
        count + 1,
        session.startTime.isAfter(last) ? session.startTime : last,
      );
    }
  }
  var main = exercise.variants.first.id;
  for (final variant in exercise.variants) {
    final (count, last) = uses[variant.id] ?? (0, DateTime(0));
    final (most, newest) = uses[main] ?? (0, DateTime(0));
    if (count > most || (count == most && last.isAfter(newest))) {
      main = variant.id;
    }
  }
  return main;
}

/// How one exercise's machines compare, worked out from [sessions].
class MachineFactors {
  const MachineFactors({required this.baselines, required this.estimates});

  /// The machine the others are measured against: the home gym's most used
  /// one, else the most used named one. One per variant when there are some,
  /// none before there is a workout to go by.
  final Set<MachineSlot> baselines;
  final Map<MachineSlot, FactorEstimate> estimates;
}

/// Measures [exercise]'s machines against each other, from past workouts
/// only: each workout on another machine is set against the baseline's
/// estimated 1RM on its day, read from the workouts around it, so getting
/// stronger between two visits never reads as a lighter machine. A workout
/// with none on the baseline after it yet waits for one: the trend is never
/// carried past its last workout, so nothing assumes progress. A factor is
/// the recency-weighted median of those ratios. When a workout used two
/// machines only the first counts, the second one was done tired. Sets read as
/// for every 1RM ([oneRmOf]). Each variant is measured on its own.
MachineFactors measureMachines(
  Exercise exercise,
  List<WorkoutSession> sessions, {
  required int? homeGymId,
  DateTime? now,
}) {
  final slots = <MachineSlot, List<_Point>>{};
  for (final session in sessions) {
    final first = _firstSlot(
      session,
      (id) => id == exercise.id ? exercise : null,
    );
    if (first == null) continue;
    final best = _bestOneRm(session, exercise, slot: first.slot);
    if (best == null) continue;
    (slots[first.slot] ??= []).add(_Point(_dayOf(session.startTime), best));
  }
  MachineSlot? most(Iterable<MachineSlot> among) {
    MachineSlot? most;
    for (final slot in among) {
      final uses = slots[slot]?.length ?? 0;
      if (uses > 0 && uses > (slots[most]?.length ?? 0)) most = slot;
    }
    return most;
  }

  MachineSlot named(ExerciseMachine machine) =>
      (machineId: machine.id, gymId: null);
  final baselines = <MachineSlot>{};
  final estimates = <MachineSlot, FactorEstimate>{};
  for (final variantId in <int?>[
    if (exercise.variants.isEmpty) null,
    for (final variant in exercise.variants) variant.id,
  ]) {
    bool isOwn(ExerciseMachine machine) =>
        variantId == null || machine.variantId == variantId;
    final baseline =
        most([
          if (variantId == null) (machineId: null, gymId: homeGymId),
          for (final machine in machinesAt(exercise, homeGymId))
            if (isOwn(machine)) named(machine),
        ]) ??
        most([
          for (final machine in exercise.machines)
            if (isOwn(machine)) named(machine),
        ]);
    if (baseline == null) continue;
    baselines.add(baseline);
    estimates.addAll(
      _estimatesAgainst(
        {
          for (final MapEntry(key: slot, value: points) in slots.entries)
            if (_sameVariant(exercise, slot, baseline)) slot: points,
        },
        baseline,
        now: now,
      ),
    );
  }
  return MachineFactors(baselines: baselines, estimates: estimates);
}

/// The machines of all of [exercises] (by id) against the most used one of
/// them, by the rules of [measureMachines], and how many workouts started on
/// each one that was logged.
({
  ({int exerciseId, MachineSlot slot})? reference,
  Map<({int exerciseId, MachineSlot slot}), int> uses,
  Map<({int exerciseId, MachineSlot slot}), FactorEstimate> estimates,
})
measureAcrossExercises(
  Map<int, Exercise> exercises,
  List<WorkoutSession> sessions, {
  DateTime? now,
}) {
  final points = <({int exerciseId, MachineSlot slot}), List<_Point>>{};
  for (final session in sessions) {
    for (final set in session.sets) {
      final exercise = exercises[set.exerciseId];
      if (exercise == null || set.isWarmup || set.weight <= 0) continue;
      points.putIfAbsent((
        exerciseId: exercise.id,
        slot: machineSlotOf(
          exercise,
          machineId: set.machineId,
          gymId: session.gymId,
        ),
      ), () => []);
    }
    final first = _firstSlot(session, (id) => exercises[id]);
    if (first == null) continue;
    final best = _bestOneRm(
      session,
      exercises[first.exerciseId]!,
      slot: first.slot,
    );
    if (best == null) continue;
    points[first]!.add(_Point(_dayOf(session.startTime), best));
  }
  ({int exerciseId, MachineSlot slot})? reference;
  for (final MapEntry(key: machine, value: done) in points.entries) {
    if (done.length > (points[reference]?.length ?? 0)) reference = machine;
  }
  return (
    reference: reference,
    uses: {for (final e in points.entries) e.key: e.value.length},
    estimates: reference == null
        ? const {}
        : _estimatesAgainst(points, reference, now: now),
  );
}

/// The first machine [session] did a working set on, among the exercises
/// [exerciseOf] knows; null without one.
({int exerciseId, MachineSlot slot})? _firstSlot(
  WorkoutSession session,
  Exercise? Function(int id) exerciseOf,
) {
  WorkoutSet? first;
  Exercise? of;
  for (final set in session.sets) {
    if (set.isWarmup || set.weight <= 0) continue;
    if (first != null && set.order >= first.order) continue;
    final exercise = exerciseOf(set.exerciseId);
    if (exercise == null) continue;
    first = set;
    of = exercise;
  }
  if (first == null || of == null) return null;
  return (
    exerciseId: of.id,
    slot: machineSlotOf(of, machineId: first.machineId, gymId: session.gymId),
  );
}

/// The factor of each of [slots] against [baseline], where its workouts have
/// one on the baseline either side.
Map<T, FactorEstimate> _estimatesAgainst<T>(
  Map<T, List<_Point>> slots,
  T baseline, {
  DateTime? now,
}) {
  final home = slots[baseline] ?? const [];
  return {
    for (final MapEntry(key: slot, value: points) in slots.entries)
      if (slot != baseline) slot: ?_estimate(home, points, now: now),
  };
}

FactorEstimate? _estimate(
  List<_Point> home,
  List<_Point> away, {
  DateTime? now,
}) {
  if (home.isEmpty || away.isEmpty) return null;
  final today = now == null
      ? [...home, ...away].map((point) => point.day).reduce(math.max)
      : _dayOf(now);
  final ratios = <_Weighted>[];
  for (final point in away) {
    if (!_isBetween(home, point.day)) continue;
    final predicted = _trendAt(home, point.day);
    if (predicted == null || predicted <= 0) continue;
    final ratio = predicted / point.value;
    if (!isPlausibleFactor(ratio)) continue;
    final age = math.max(0.0, today - point.day);
    ratios.add(_Weighted(ratio, math.pow(0.5, age / _halfLifeDays).toDouble()));
  }
  if (ratios.isEmpty) return null;
  final factor = _weightedMedian(ratios);
  final spread = _weightedMedian([
    for (final ratio in ratios)
      _Weighted((ratio.value - factor).abs(), ratio.weight),
  ]);
  return FactorEstimate(factor: factor, samples: ratios.length, spread: spread);
}

/// The best estimated 1RM over [sessions] of [exercise] on [machine], as
/// logged there; null when no set gives one.
double? bestOneRmOn(
  Exercise exercise,
  List<WorkoutSession> sessions,
  ExerciseMachine machine,
) {
  double? best;
  for (final session in sessions) {
    final value = _bestOneRm(
      session,
      exercise,
      slot: (machineId: machine.id, gymId: null),
      assisted: true,
    );
    if (value != null && (best == null || value > best)) best = value;
  }
  return best;
}

/// The best working set of [exercise] on [slot] in [session] as an estimated 1RM
/// ([oneRmOf]); null when it has none with a weight that gives one. Assisted
/// sets count only when [assisted]: how two amounts of help compare says
/// nothing about how two machines do.
double? _bestOneRm(
  WorkoutSession session,
  Exercise exercise, {
  required MachineSlot slot,
  bool assisted = false,
}) {
  double? best;
  for (final set in session.sets) {
    if (set.exerciseId != exercise.id || set.isWarmup) continue;
    if (set.weight < 0 && !assisted) continue;
    if (machineSlotOf(
          exercise,
          machineId: set.machineId,
          gymId: session.gymId,
        ) !=
        slot) {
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

/// One session of an exercise on its trend across machines: its best working
/// set as an estimated 1RM, as logged and as on the baseline machine.
class GymTrendPoint {
  const GymTrendPoint({
    required this.date,
    required this.onBaseline,
    required this.logged,
    required this.atHome,
  });

  final DateTime date;

  /// Whether it was done on the machine the others are measured against.
  final bool onBaseline;
  final double logged;
  final double atHome;
}

/// [exercise]'s sessions as [GymTrendPoint]s, oldest first, each brought
/// home by its machine's factor. A session [machineWeight] cannot bring home
/// has no point; one on two machines counts its first, as
/// [measureMachines] does.
List<GymTrendPoint> gymTrendOf(
  List<WorkoutSession> sessions,
  Exercise exercise,
  List<Gym> gyms, {
  int? variantId,
}) {
  final home = baselineSlotOf(exercise, gyms, variantId: variantId);
  final points = <GymTrendPoint>[];
  for (final session in sessions) {
    final slot = _firstSlot(
      session,
      (id) => id == exercise.id ? exercise : null,
    )?.slot;
    if (slot == null) continue;
    final best = _bestOneRm(session, exercise, slot: slot);
    if (best == null) continue;
    final atHome = machineWeight(gyms, exercise, best, from: slot, to: home);
    if (atHome == null) continue;
    points.add(
      GymTrendPoint(
        date: session.startTime,
        onBaseline: slot == home,
        logged: best,
        atHome: atHome,
      ),
    );
  }
  return points..sort((a, b) => a.date.compareTo(b.date));
}

/// The baseline trend through [points] at [date]: the line [measureMachines]
/// sets other machines against, drawn up to a month past the baseline's
/// workouts. Null far from any of them.
double? homeTrendAt(List<GymTrendPoint> points, DateTime date) {
  final home = [
    for (final point in points)
      if (point.onBaseline) _Point(_dayOf(point.date), point.logged),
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
  /// The machine the others are measured against, always 1: the primary
  /// gym's, or the most used one there.
  home,

  /// Estimated from workouts on both machines.
  estimated,

  /// Not measured here yet: nothing to convert with. The value is a
  /// placeholder 1 that is never used to convert.
  unknown,
}

/// One machine's factor at one gym, and where it comes from.
class GymFactor {
  const GymFactor(this.value, this.source, {this.samples = 0, this.spread = 0});

  static const home = GymFactor(1, FactorSource.home);

  final double value;
  final FactorSource source;

  /// The workouts the estimate came from.
  final int samples;
  final double spread;

  static const unknown = GymFactor(1, FactorSource.unknown);

  /// Whether there is a factor to convert with.
  bool get isKnown => source != FactorSource.unknown;

  /// How far [value] may be off: nothing at home, the workouts'
  /// spread for an estimate (at least 5% for one workout, narrowing with
  /// more). Nothing for an unknown factor, which never converts.
  double get band => switch (source) {
    FactorSource.home || FactorSource.unknown => 0,
    FactorSource.estimated => math.max(
      spread,
      0.05 / math.sqrt(math.max(samples, 1)),
    ),
  };
}

/// The factor of [exercise]'s machine at [slot]: 1 for the baseline, else
/// the estimate; [GymFactor.unknown] before it is measured, and for a
/// machine whose gym is gone from [gyms].
GymFactor machineFactorOf(Exercise exercise, List<Gym> gyms, MachineSlot slot) {
  if (slot.machineId case final id?) {
    final machine = machineById(exercise, id);
    if (machine == null) return GymFactor.unknown;
    if (machine.gymId case final gymId?
        when !gyms.any((gym) => gym.id == gymId)) {
      return GymFactor.unknown;
    }
    if (machine.isBaseline) return GymFactor.home;
    final factor = machine.factor;
    return factor == null
        ? GymFactor.unknown
        : GymFactor(
            factor,
            FactorSource.estimated,
            samples: machine.samples,
            spread: machine.spread,
          );
  }
  // Nobody said which variant it is, so there is nothing to measure it with.
  if (exercise.variants.isNotEmpty) return GymFactor.unknown;
  final namedBaseline = exercise.machines.any((machine) => machine.isBaseline);
  final gymId = slot.gymId;
  if (gymId == null) {
    return gyms.isEmpty && !namedBaseline ? GymFactor.home : GymFactor.unknown;
  }
  for (final gym in gyms) {
    if (gym.id != gymId) continue;
    if (gym.isPrimary) {
      return namedBaseline ? GymFactor.unknown : GymFactor.home;
    }
    final row = _rowOf(gym.perExerciseMultipliers, exercise.id);
    if (row == null) return GymFactor.unknown;
    return GymFactor(
      row.multiplier,
      FactorSource.estimated,
      samples: row.samples,
      spread: row.spread,
    );
  }
  return GymFactor.unknown;
}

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

/// The machine [exercise]'s weights are brought home to, or those of its
/// variant [variantId]: the named one the others are measured against, else
/// the home gym's.
MachineSlot baselineSlotOf(
  Exercise exercise,
  List<Gym> gyms, {
  int? variantId,
}) {
  final homeId = homeGymOf(gyms)?.id;
  final own = [
    for (final machine in exercise.machines)
      if (variantId == null || machine.variantId == variantId) machine,
  ];
  final baseline =
      own.where((machine) => machine.isBaseline).firstOrNull ??
      // Not measured yet: a variant still has one of its own.
      (variantId == null
          ? null
          : own.where((machine) => machine.gymId == homeId).firstOrNull ??
                own.firstOrNull);
  return baseline == null
      ? (machineId: null, gymId: homeId)
      : (machineId: baseline.id, gymId: null);
}

/// How kilograms carry between two machines: times one factor, over the
/// other. Kept apart so that no caller rounds them into one ratio first.
typedef _Rate = ({double times, double over});

const _Rate _asIs = (times: 1, over: 1);

_Rate? _rateOf(
  List<Gym> gyms,
  Exercise exercise,
  MachineSlot from,
  MachineSlot to,
) {
  if (from.machineId == null && from.gymId == null) {
    if (gyms.isNotEmpty) return null;
    if (to.machineId == null) return _asIs;
  } else if (from == to) {
    return _asIs;
  }
  if (!_sameVariant(exercise, from, to)) return null;
  final times = machineFactorOf(exercise, gyms, from);
  final over = machineFactorOf(exercise, gyms, to);
  return times.isKnown && over.isKnown
      ? (times: times.value, over: over.value)
      : null;
}

/// [kilograms] of [exercise] on the machine at [from] as kilograms on the
/// one at [to]; null when the two cannot be compared, so the set is left
/// out. A machine compares with itself, else only when both are measured,
/// their gyms exist and they are the same variant. A set with neither a gym nor a machine compares only
/// while [gyms] is empty: then there is no other machine it could be. Ask
/// only for what [convertsAcrossGyms]; everything else always compares.
double? machineWeight(
  List<Gym> gyms,
  Exercise exercise,
  double kilograms, {
  required MachineSlot from,
  required MachineSlot to,
}) {
  final rate = _rateOf(gyms, exercise, from, to);
  return rate == null ? null : kilograms * rate.times / rate.over;
}

/// [machineWeight] as a load to put on the machine: rounded to one it makes
/// ([roundToLoad]) when the conversion moved it.
double? machineLoad(
  List<Gym> gyms,
  Exercise exercise,
  double kilograms,
  WeightUnit unit, {
  required MachineSlot from,
  required MachineSlot to,
}) {
  final here = machineWeight(gyms, exercise, kilograms, from: from, to: to);
  return here == null || here == kilograms ? here : roundToLoad(here, unit);
}

/// Logged weights as they count at the home gym ([homeGymOf]), for graphs
/// and stats.
class HomeWeights {
  HomeWeights(this._gyms, Iterable<Exercise> exercises)
    : _machines = {
        for (final exercise in exercises)
          if (convertsAcrossGyms(exercise)) exercise.id: exercise,
      };

  /// Every weight as logged: for data with no machines to tell apart.
  HomeWeights.asLogged() : this(const [], const []);

  final List<Gym> _gyms;
  final Map<int, Exercise> _machines;

  /// Each answer of [_rateOf], by gym, exercise and machine: a graph asks
  /// for every set.
  final _rates = <int?, Map<(int, int?), _Rate?>>{};

  /// [kilograms] of [exerciseId] logged at [gymId] on [machineId] as home
  /// kilograms; null when [machineWeight] refuses them. Plates and dumbbells
  /// weigh the same everywhere. Every variant comes home to its own machine,
  /// so what is read of one exercise is read of one variant at a time
  /// ([sessionsOfVariant]).
  double? of(
    double kilograms, {
    required int exerciseId,
    required int? gymId,
    required int? machineId,
  }) {
    final exercise = _machines[exerciseId];
    if (exercise == null) return kilograms;
    final atGym = _rates[gymId] ??= {};
    final key = (exerciseId, machineId);
    var rate = atGym[key];
    if (rate == null) {
      if (atGym.containsKey(key)) return null;
      final from = machineSlotOf(exercise, machineId: machineId, gymId: gymId);
      rate = atGym[key] = _rateOf(
        _gyms,
        exercise,
        from,
        baselineSlotOf(
          exercise,
          _gyms,
          variantId: variantOf(exercise, from)?.id,
        ),
      );
      if (rate == null) return null;
    }
    return kilograms * rate.times / rate.over;
  }

  /// Changes when any answer of [of] may have.
  int get fingerprint {
    final ids = _machines.keys.toList()..sort();
    return Object.hashAll([
      for (final gym in _gyms) ...[
        gym.id,
        gym.isPrimary,
        for (final id in ids)
          _rowOf(gym.perExerciseMultipliers, id)?.multiplier,
      ],
      for (final id in ids) ...[
        id,
        for (final machine in _machines[id]!.machines) ...[
          machine.id,
          machine.gymId,
          machine.variantId,
          machine.earlier,
          machine.isBaseline,
          machine.factor,
        ],
      ],
    ]);
  }
}

/// What a machine is called in a sentence: a named one by its name ("on
/// Hammer Strength"), else by the gym it stands in ("at Iron Temple").
class MachinePlace {
  const MachinePlace(this.name, {required this.named});

  final String name;
  final bool named;

  String get phrase => '${named ? 'on' : 'at'} $name';
}

/// The [MachinePlace] of [slot]; null when neither the machine nor its gym
/// is there any more. Among variants a machine is told by its gym, unless
/// that has two of its variant.
MachinePlace? machinePlaceOf(
  Exercise exercise,
  List<Gym> gyms,
  MachineSlot slot,
) {
  final machine = machineById(exercise, slot.machineId);
  if (machine == null && slot.machineId != null) return null;
  final gymId = machine == null ? slot.gymId : machine.gymId;
  final byName =
      machine != null &&
      machine.name.isNotEmpty &&
      (exercise.variants.isEmpty ||
          exercise.machines.any(
            (other) =>
                other.id != machine.id &&
                other.gymId == gymId &&
                other.variantId == machine.variantId,
          ));
  if (!byName) {
    for (final gym in gyms) {
      if (gym.id == gymId) return MachinePlace(gym.name, named: false);
    }
  }
  // It only has its variant's name, and no gym either.
  return machine == null
      ? null
      : MachinePlace(machineNameOf(exercise, machine), named: true);
}

/// One exercise's weights carried from the machine it was last done on to
/// the one of this workout.
class GymConversion {
  const GymConversion({
    required this.from,
    required this.to,
    required this.fromFactor,
    required this.toFactor,
  });

  final MachinePlace from;
  final MachinePlace to;
  final GymFactor fromFactor;
  final GymFactor toFactor;

  /// Whether both machines are measured, so weights carry across. Else
  /// last time's weights are only what was logged on [from].
  bool get isKnown => fromFactor.isKnown && toFactor.isKnown;

  /// Kilograms on [from] as kilograms on [to]; unchanged while either
  /// machine is not measured ([isKnown]).
  double convert(double kilograms) =>
      isKnown ? kilograms * fromFactor.value / toFactor.value : kilograms;

  /// Whether the conversion hangs on [to]'s factor; else on [from]'s, the
  /// workout being on the baseline.
  bool get hangsOnTo => toFactor.source != FactorSource.home;

  /// The machine whose factor the conversion hangs on, and that factor.
  MachinePlace get basisPlace => hangsOnTo ? to : from;
  GymFactor get basis => hangsOnTo ? toFactor : fromFactor;

  /// [kilograms] on [from] as a likely range on [to], from how sure both
  /// factors are ([GymFactor.band]).
  ({double low, double high}) rangeOf(double kilograms) {
    if (!isKnown) return (low: kilograms, high: kilograms);
    // Within the limit: a wide spread must not divide by nothing.
    double low(GymFactor factor) =>
        math.max(minGymFactor, factor.value - factor.band);
    double high(GymFactor factor) =>
        math.min(maxGymFactor, factor.value + factor.band);
    final a = kilograms * low(fromFactor) / high(toFactor);
    final b = kilograms * high(fromFactor) / low(toFactor);
    // An assisted weight is negative, which turns the two ends around.
    return (low: math.min(a, b), high: math.max(a, b));
  }
}

/// How [exercise] done on [from] carries to [to]; null when it does not
/// convert (plates, dumbbells, bodyweight), on the same machine, or when
/// either is unknown. Between two variants it never [GymConversion.isKnown].
GymConversion? gymConversionOf({
  required Exercise exercise,
  required List<Gym> gyms,
  required MachineSlot from,
  required MachineSlot to,
}) {
  if (!convertsAcrossGyms(exercise) || from == to) return null;
  final fromPlace = machinePlaceOf(exercise, gyms, from);
  final toPlace = machinePlaceOf(exercise, gyms, to);
  if (fromPlace == null || toPlace == null) return null;
  return GymConversion(
    from: fromPlace,
    to: toPlace,
    fromFactor: _sameVariant(exercise, from, to)
        ? machineFactorOf(exercise, gyms, from)
        : GymFactor.unknown,
    toFactor: machineFactorOf(exercise, gyms, to),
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

/// [gyms] with [homeId] made the primary gym. Every factor was measured
/// against the old one, so all of them go until they are estimated again
/// ([measureMachines]).
List<Gym> withHomeGym(List<Gym> gyms, int homeId) {
  if (!gyms.any((gym) => gym.id == homeId && !gym.isPrimary)) return gyms;
  for (final gym in gyms) {
    gym
      ..isPrimary = gym.id == homeId
      ..perExerciseMultipliers = const [];
  }
  return gyms;
}

/// What a gym's setup note names [machine] by ([GymMachineSetup.machineId]):
/// one that took over the sets from before it had a name keeps their note.
int? setupIdOf(ExerciseMachine? machine) =>
    machine == null || machine.earlier ? null : machine.id;

/// [setups] with the note of [exerciseId]'s machine [setupId] ([setupIdOf])
/// set to [note]; an empty note removes it.
List<GymMachineSetup> withSetupNote(
  List<GymMachineSetup> setups,
  int exerciseId,
  String note, {
  int? setupId,
}) {
  final trimmed = note.trim();
  return [
    for (final setup in setups)
      if (setup.exerciseId != exerciseId || setup.machineId != setupId) setup,
    if (trimmed.isNotEmpty)
      GymMachineSetup(
        exerciseId: exerciseId,
        note: trimmed,
        machineId: setupId,
      ),
  ];
}

/// [gym]'s setup note for [exerciseId]'s machine [setupId] ([setupIdOf]);
/// null without one.
String? setupNoteOf(Gym gym, int exerciseId, {int? setupId}) {
  for (final setup in gym.machineSetups) {
    if (setup.exerciseId == exerciseId && setup.machineId == setupId) {
      return setup.note;
    }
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
