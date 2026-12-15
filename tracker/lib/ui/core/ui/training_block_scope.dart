import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/repositories/workout_session_repository.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// When the current training block started, or null when there is none
/// (everything is in view) or no [SettingsCubit] is provided above
/// [context] (as in tests that pump a page without settings).
///
/// With [listen] the caller rebuilds when the block start changes, so a screen
/// that caches reads should listen and reload when the returned start
/// moves; without it the value is read once.
DateTime? blockStartOf(BuildContext context, {bool listen = false}) {
  try {
    return listen
        ? context.select<SettingsCubit, DateTime?>(
            (cubit) => cubit.state.blockStart,
          )
        : context.read<SettingsCubit>().state.blockStart;
  } on ProviderNotFoundException {
    return null;
  }
}

/// The sessions repository scoped to the current training block:
/// `blockSessions(context, repo)` reads only sessions from the block's
/// start on, and everything when there is no block.
WorkoutSessionRepository blockSessions(
  BuildContext context,
  TrackerRepository repo,
) => repo.sessions.since(blockStartOf(context));
