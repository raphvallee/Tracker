import 'package:flutter/widgets.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// Reads the library as the Exercises tab shows it: every exercise, the
/// current training block's workouts and the current split.
Future<ExerciseLibrary> readExerciseLibrary(
  BuildContext context,
  TrackerRepository repo,
) async {
  final sessionsRepo = blockSessions(context, repo);
  final settings = SettingsCubit.maybeOf(context);
  final (exercises, sessions, splits) = await (
    repo.exercises.getAll(),
    sessionsRepo.getAll(),
    repo.splits.getAll(),
  ).wait;
  return ExerciseLibrary.read(
    exercises: exercises,
    sessions: sessions,
    splits: splits,
    currentSplitId: settings?.state.currentSplitId,
    now: DateTime.now(),
  );
}
