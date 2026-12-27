import 'dart:math' as math;

import 'package:tracker/domain/models/exercise.dart';

/// What the machine that stands for earlier sets is called until the person
/// names it.
const firstMachineName = 'First machine';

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
}) {
  var id = machines.fold(0, (top, machine) => math.max(top, machine.id)) + 1;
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
          earlier: true,
        ),
      ExerciseMachine(id: id, name: name, loading: loading, gymId: gymId),
    ],
    id: id,
  );
}

/// The machine to start on among [here], the ones at this gym: the one
/// picked, else the one done last here, else the first. Null without any.
ExerciseMachine? machineToUse(
  List<ExerciseMachine> here, {
  int? picked,
  int? last,
}) {
  for (final id in [?picked, ?last]) {
    for (final machine in here) {
      if (machine.id == id) return machine;
    }
  }
  return here.firstOrNull;
}
