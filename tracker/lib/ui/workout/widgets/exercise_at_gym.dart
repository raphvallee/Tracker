import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/domain/services/set_prefill.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'block_previous.dart';

/// What an exercise brings to a workout at one gym: last time's sets as
/// they read there, how they were converted, and how its machine is set up.
class ExerciseAtGym {
  const ExerciseAtGym({
    this.exercise,
    this.gym,
    this.machines = const [],
    this.machine,
    this.logged,
    this.previous,
    this.conversion,
    this.effectiveReps = false,
  });

  final Exercise? exercise;

  /// The workout's gym; null without one.
  final Gym? gym;

  /// The machines to choose from at [gym]; empty while it has just the one,
  /// without a name.
  final List<ExerciseMachine> machines;

  /// The one the next sets are done on: the one picked for this workout,
  /// else the one last used here. Null without [machines].
  final ExerciseMachine? machine;

  /// Last time's sets as logged, on the machine they were done on.
  final PreviousPerformance? logged;

  /// Last time's sets as they read here: [logged] converted, else
  /// [logged] itself. Null where [machineWeight] refuses them: they say
  /// nothing about this machine, so nothing is suggested.
  final PreviousPerformance? previous;

  /// How [logged] carries from the machine it was done on to this one; null
  /// on the same one or for what is no machine. Two that are not both
  /// measured have one that does not convert ([GymConversion.isKnown]).
  final GymConversion? conversion;

  /// The same with [previous] in the order [row]'s sets stand beside it.
  ExerciseAtGym beside(PlanExercise row) => row.lastOrder == null
      ? this
      : ExerciseAtGym(
          exercise: exercise,
          gym: gym,
          machines: machines,
          machine: machine,
          logged: logged,
          previous: row.lastTime(previous),
          conversion: conversion,
          effectiveReps: effectiveReps,
        );

  /// Whether there is a last time whose weights say nothing here.
  bool get incomparable => logged != null && previous == null;

  /// Whether [previous] is [logged] converted.
  bool get converted => conversion?.isKnown ?? false;

  /// Whether rated sets count their reps in reserve (the setting): a set
  /// rated very easy or very hard then moves the pending rows too.
  final bool effectiveReps;

  /// Whether [set] was done on the machine of the next ones: only then does
  /// its weight say anything about theirs.
  bool isOnMachine(ActiveSet set) =>
      machines.isEmpty || (set.machineId ?? _earlierId) == machine?.id;

  /// The machine that stands for sets logged before there were any here.
  int? get _earlierId {
    for (final machine in machines) {
      if (machine.earlier) return machine.id;
    }
    return null;
  }

  /// Whether the exercise comes in variants.
  bool get hasVariants => isMachine && exercise!.variants.isNotEmpty;

  /// The variant the next sets are done on; null without any, and while
  /// nobody said which one this gym's is ([asksVariant]).
  ExerciseVariant? get variant =>
      hasVariants ? variantById(exercise!, machine?.variantId) : null;

  /// Whether the person still has to say which variant this gym's is.
  bool get asksVariant => hasVariants && variant == null;

  /// Which variant [set] was done on; null while nobody said.
  ExerciseVariant? variantOfSet(ActiveSet set) => !hasVariants
      ? null
      : variantById(
          exercise!,
          machineById(exercise!, set.machineId ?? _earlierId)?.variantId,
        );

  /// A machine or a cable: its weights differ from gym to gym.
  bool get isMachine {
    final exercise = this.exercise;
    return exercise != null && convertsAcrossGyms(exercise);
  }

  /// How the machine is set up at [gym]; null without a note.
  String? get setupNote {
    final gym = this.gym;
    final exercise = this.exercise;
    return gym == null || exercise == null
        ? null
        : setupNoteOf(gym, exercise.id, setupId: setupIdOf(machine));
  }
}

/// The placeholder for pending row [index] once some sets are [logged]:
/// a working set logged at another weight than last time's is the weight the
/// rest continue with ([carriedWeight]). When last time's weights were
/// converted for this gym they are guesses, so the rest follow how far the
/// logged ones landed from them instead ([loggedCorrection]): a first set
/// heavier than the guess, or with effective reps one rated very easy,
/// brings the rest along.
SetGhost correctedGhost(
  SetGhost ghost, {
  required int index,
  required List<ActiveSet> logged,
  required ExerciseAtGym? atGym,
  required WeightUnit unit,
}) {
  final weight = ghost.weight;
  final last = atGym?.previous?.sets;
  if (weight == null ||
      last == null ||
      ghost.warmup ||
      index < logged.length ||
      index >= last.length ||
      last[index].isWarmup) {
    return ghost;
  }
  if (!(atGym?.converted ?? false)) {
    // Done without weight after a weighted set last time: it stays without.
    if (logged.isNotEmpty &&
        last[index].weight == 0 &&
        last[logged.length - 1].weight != 0) {
      return ghost;
    }
    final carried = carriedWeight([
      for (final set in logged) (weight: set.weight, warmup: set.isWarmup),
    ], last);
    return carried == null
        ? ghost
        : SetGhost(weight: carried, reps: ghost.reps, warmup: ghost.warmup);
  }
  final ratio = loggedCorrection(
    [
      for (final set in logged)
        (
          weight: set.weight,
          reps: set.reps,
          rpe: set.rpe,
          warmup: set.isWarmup,
        ),
    ],
    last,
    effectiveReps: atGym?.effectiveReps ?? false,
  );
  if (ratio == 1) return ghost;
  return SetGhost(
    weight: roundToLoad(weight * ratio, unit),
    reps: ghost.reps,
    warmup: ghost.warmup,
  );
}

/// Builds with what [exerciseId] brings to a workout at [gymId], kept up
/// to date as the gyms change: null until it has loaded.
class WithExerciseAtGym extends StatefulWidget {
  const WithExerciseAtGym({
    super.key,
    required this.exerciseId,
    required this.gymId,
    this.machineId,
    this.plannedVariant,
    required this.builder,
  });

  final int exerciseId;
  final int? gymId;

  /// The machine picked, among the exercise's own; null for the one it was
  /// last done on at this gym.
  final int? machineId;

  /// The variant asked for when no machine is picked; null for any.
  final int? plannedVariant;
  final Widget Function(BuildContext context, ExerciseAtGym? atGym) builder;

  @override
  State<WithExerciseAtGym> createState() => _WithExerciseAtGymState();
}

class _WithExerciseAtGymState extends State<WithExerciseAtGym>
    with DataRefresh {
  StreamSubscription<List<Gym>>? _subscription;
  List<Gym>? _gyms;
  LastTime? _last;
  Exercise? _exercise;
  (int, int?, int?, int?)? _loadedFor;
  TrainingBlock? _loadedForBlock;
  WeightUnit? _loadedForUnit;
  bool _loaded = false;
  bool _noRepository = false;

  /// What was last built, and what from: it stays the same one until
  /// something in it changes, so what it is shown in can tell.
  (Object, ExerciseAtGym)? _built;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load(currentBlockIn(context), weightUnitOf(context));
  }

  @override
  void didUpdateWidget(covariant WithExerciseAtGym oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load(currentBlockIn(context), weightUnitOf(context));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _load(TrainingBlock? block, WeightUnit unit) {
    final key = (
      widget.exerciseId,
      widget.gymId,
      widget.machineId,
      widget.plannedVariant,
    );
    if (_loadedFor == key &&
        _loadedForBlock == block &&
        _loadedForUnit == unit) {
      return;
    }
    // Another machine of the same exercise: what is shown stays until it is
    // read, so nothing blinks.
    final another = _loadedFor?.$1 != key.$1;
    _loadedFor = key;
    _loadedForBlock = block;
    _loadedForUnit = unit;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) {
      _noRepository = true;
      return;
    }
    _subscription ??= repo.gyms.watchAll().listen((gyms) {
      if (mounted) setState(() => _gyms = gyms);
    });
    if (another) _loaded = false;
    unawaited(_read(repo, block, unit));
  }

  Future<void> _read(
    TrackerRepository repo,
    TrainingBlock? block,
    WeightUnit unit,
  ) async {
    final id = widget.exerciseId;
    final key = _loadedFor;
    final exercise = await repo.exercises.getById(id);
    final last = await lastTimeAt(
      repo,
      id,
      exercise: exercise,
      gymId: widget.gymId,
      picked: widget.machineId,
      planned: widget.plannedVariant,
      block: block,
      unit: unit,
    );
    if (!mounted ||
        _loadedFor != key ||
        _loadedForBlock != block ||
        _loadedForUnit != unit) {
      return;
    }
    setState(() {
      _last = last;
      _exercise = exercise;
      _loaded = true;
    });
  }

  // A past workout edited, or the exercise itself, while this is open.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.sessions.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo != null) {
      await _read(repo, currentBlockIn(context), weightUnitOf(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Listening here reloads when the block (or the unit its carry-over was
    // rounded in) changes under us.
    final block = currentBlockIn(context, listen: true);
    final unit = weightUnitOf(context);
    if (!_noRepository && RepositoryScope.maybeOf(context) != null) {
      _load(block, unit);
    }
    if (_noRepository) return widget.builder(context, const ExerciseAtGym());
    final gyms = _gyms;
    if (!_loaded || gyms == null) return widget.builder(context, null);
    final effectiveReps = countsEffectiveReps(context);
    final from = (gyms, _exercise, _last, widget.gymId, unit, effectiveReps);
    if (_built case final built? when built.$1 == from) {
      return widget.builder(context, built.$2);
    }
    Gym? gym;
    for (final candidate in gyms) {
      if (candidate.id == widget.gymId) gym = candidate;
    }
    final exercise = _exercise;
    final last = _last;
    final read = last?.readAt(exercise, gyms, unit);
    final atGym = ExerciseAtGym(
      exercise: exercise,
      gym: gym,
      machines: exercise == null
          ? const []
          : machinesAt(exercise, widget.gymId),
      machine: last?.machine,
      logged: read?.logged,
      previous: read?.previous,
      conversion: read?.conversion,
      effectiveReps: effectiveReps,
    );
    _built = (from, atGym);
    return widget.builder(context, atGym);
  }
}
