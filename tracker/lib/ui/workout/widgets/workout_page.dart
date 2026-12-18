import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'hold_clock.dart';
import 'rest_time.dart';
import 'start_view.dart';
import 'workout_overview.dart';

/// The Workout tab: what to train next before a workout, the running
/// workout's exercises during one. It also buzzes when a rest timer runs
/// out or a hold reaches its target, on any screen ([RestAlarm],
/// [HoldAlarm]).
class WorkoutPage extends StatelessWidget {
  const WorkoutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return HoldAlarm(child: RestAlarm(child: _content()));
  }

  Widget _content() {
    return BlocListener<WorkoutCubit, WorkoutState>(
      listenWhen: (previous, current) =>
          current.saveError != null && current.saveError != previous.saveError,
      listener: (context, state) => showFToast(
        context: context,
        title: Text(state.saveError!),
        duration: const Duration(seconds: 4),
      ),
      child: BlocSelector<WorkoutCubit, WorkoutState, bool>(
        selector: (state) => state.isInProgress,
        builder: (context, isInProgress) =>
            isInProgress ? const WorkoutOverview() : const StartView(),
      ),
    );
  }
}
