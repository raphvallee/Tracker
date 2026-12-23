import 'package:tracker/ui/core/ui/plan_bar.dart';

import 'workout_entries.dart';

export 'package:tracker/ui/core/ui/plan_bar.dart';

/// The running workout's exercises as segments; [current] is the one being
/// done, or one of the superset being done. An exercise with no planned sets
/// is as wide as one set.
List<PlanSegment> planSegments(List<WorkoutEntry> entries, {int? current}) => [
  for (final run in entryRuns(entries))
    for (var i = run.start; i < run.end; i++)
      PlanSegment(
        sets: entries[i].planned,
        progress: entries[i].progress,
        isCurrent: current != null && run.contains(current),
        joinsPrevious: i > run.start,
      ),
];
