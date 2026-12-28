import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/services/split_share.dart' show normalizedName;

/// What the machine that stands for earlier sets is called until the person
/// names it.
const firstMachineName = 'First machine';

/// What everything done so far becomes once an exercise gets a second
/// variant.
const firstVariantName = 'Variant 1';

/// [machines] with a new one called [name]. With [earlierSets] there are
/// sets at [gymId] from before the exercise had machines there: they were
/// done on another one, which then gets a name too, so the new one never
/// takes them over.
({List<ExerciseMachine> machines, int id}) withMachine(
  List<ExerciseMachine> machines, {
  required String name,
  required MachineLoading? loading,
  required int? gymId,
  required bool earlierSets,
  int? variantId,
}) {
  var id = _nextMachineId(machines);
  final standsFor = machines.any(
    (machine) => machine.earlier && machine.gymId == gymId,
  );
  return (
    machines: [
      ...machines,
      if (earlierSets && !standsFor)
        ExerciseMachine(
          id: id++,
          name: firstMachineName,
          gymId: gymId,
          variantId: variantId,
          earlier: true,
        ),
      ExerciseMachine(
        id: id,
        name: name,
        loading: loading,
        gymId: gymId,
        variantId: variantId,
      ),
    ],
    id: id,
  );
}

/// Whether [machine] can be picked at [gymId]: it stands there, or it has a
/// name and was added with no gym saved.
bool standsAt(ExerciseMachine machine, int? gymId) =>
    machine.gymId == gymId ||
    (machine.gymId == null && machine.name.isNotEmpty);

int _nextMachineId(List<ExerciseMachine> machines) =>
    machines.fold(0, (top, machine) => math.max(top, machine.id)) + 1;

/// [exercise]'s variant with [id]; null without one.
ExerciseVariant? variantById(Exercise exercise, int? id) {
  if (id == null) return null;
  for (final variant in exercise.variants) {
    if (variant.id == id) return variant;
  }
  return null;
}

/// What a row that asks for no variant in particular says.
const anyVariantName = 'Any variant';

/// The variants of [exercises] by exercise and id, for what lists a plan.
Map<(int, int), String> variantNamesOf(Iterable<Exercise> exercises) => {
  for (final exercise in exercises)
    for (final variant in exercise.variants)
      (exercise.id, variant.id): variant.name,
};

/// What [machine] is called: its own name, else its variant's.
String machineNameOf(Exercise exercise, ExerciseMachine machine) =>
    machine.name.isNotEmpty
    ? machine.name
    : variantById(exercise, machine.variantId)?.name ?? firstMachineName;

/// What a new variant of [exercise] is called until the person names it.
String nextVariantName(Exercise exercise) {
  final taken = {
    for (final variant in exercise.variants) normalizedName(variant.name),
  };
  var number = math.max(exercise.variants.length, 1) + 1;
  while (taken.contains(normalizedName('Variant $number'))) {
    number++;
  }
  return 'Variant $number';
}

/// Makes what [exercise] was done on so far its first variant, so none of it
/// changes: every machine, and the sets logged without one at [unnamedAt].
void startVariants(Exercise exercise, {required Iterable<int?> unnamedAt}) {
  final id = appendVariant(exercise, firstVariantName);
  for (final machine in exercise.machines) {
    machine.variantId = id;
  }
  for (final gymId in unnamedAt.toSet()) {
    if (exercise.machines.any((m) => m.earlier && m.gymId == gymId)) continue;
    exercise.machines = [
      ...exercise.machines,
      ExerciseMachine(
        id: _nextMachineId(exercise.machines),
        gymId: gymId,
        variantId: id,
        earlier: true,
      ),
    ];
  }
}

/// Gives [exercise] one more variant, called [name], and gives back its id.
/// The first one added by hand is its second ([startVariants]).
int appendVariant(Exercise exercise, String name) {
  final id = exercise.variants.fold(0, (top, v) => math.max(top, v.id)) + 1;
  exercise.variants = [
    ...exercise.variants,
    ExerciseVariant(id: id, name: name),
  ];
  return id;
}

/// The id of [exercise]'s machine that stands for [variantId] at [gymId],
/// added when there is none.
int standInFor(Exercise exercise, int variantId, int? gymId) {
  for (final machine in exercise.machines) {
    if (machine.variantId == variantId && standsAt(machine, gymId)) {
      return machine.id;
    }
  }
  final id = _nextMachineId(exercise.machines);
  exercise.machines = [
    ...exercise.machines,
    ExerciseMachine(id: id, gymId: gymId, variantId: variantId),
  ];
  return id;
}

/// The variant of [exercise] a workout asks for: its only one, the one of
/// the machine [picked] at another gym, else the one [planned]. Null when
/// any will do.
int? variantWanted(Exercise exercise, {int? picked, int? planned}) {
  if (exercise.variants.length == 1) return exercise.variants.single.id;
  for (final machine in exercise.machines) {
    if (machine.id == picked && machine.variantId != null) {
      return machine.variantId;
    }
  }
  return variantById(exercise, planned)?.id;
}

/// The machine of [exercise] to start on among [here], the ones at this gym:
/// the one picked, else the one done last here, else the first.
///
/// Among variants the first would be a guess: without one asked for
/// ([variantWanted]) or done here before there is none, and the person says
/// which it is.
ExerciseMachine? machineToUse(
  Exercise exercise,
  List<ExerciseMachine> here, {
  int? picked,
  int? planned,
  int? last,
}) {
  ExerciseMachine? among(Iterable<ExerciseMachine> machines, int? id) =>
      machines.where((machine) => machine.id == id).firstOrNull;
  if (among(here, picked) case final machine?) return machine;
  if (exercise.variants.isEmpty) return among(here, last) ?? here.firstOrNull;
  final wanted = variantWanted(exercise, picked: picked, planned: planned);
  if (wanted == null) {
    return among(here, last) ??
        here.where((machine) => machine.earlier).firstOrNull;
  }
  final own = here.where((machine) => machine.variantId == wanted);
  return among(own, last) ?? own.firstOrNull;
}
