import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'hold_clock.dart';
import 'rest_time.dart';
import 'start_view.dart';
import 'workout_overview.dart';

/// The Workout tab: what to train next before a workout, the running
/// workout's exercises during one. It also buzzes when a rest timer runs
/// out or a hold reaches its target, on any screen ([RestAlarm],
/// [HoldAlarm]).
class WorkoutPage extends StatefulWidget {
  const WorkoutPage({super.key});

  @override
  State<WorkoutPage> createState() => _WorkoutPageState();
}

class _WorkoutPageState extends State<WorkoutPage> {
  late final AppLifecycleListener _resume;

  @override
  void initState() {
    super.initState();
    // Back from making room on a full device.
    _resume = AppLifecycleListener(onResume: _retryKeeping);
    // It may have failed as the app started, before anything here could say so.
    WidgetsBinding.instance.addPostFrameCallback((_) => _retryKeeping());
  }

  void _retryKeeping() {
    if (mounted) context.read<WorkoutCubit>().retryKeeping();
  }

  @override
  void dispose() {
    _resume.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HoldAlarm(child: RestAlarm(child: _content()));
  }

  Widget _content() {
    return BlocListener<WorkoutCubit, WorkoutState>(
      listenWhen: (previous, current) =>
          current.saveError != null && current.saveError != previous.saveError,
      listener: (context, state) => state.saveError == WorkoutCubit.notKept
          ? showFailureToast(
              context,
              WorkoutCubit.notKept,
              description:
                  'This device looks full. Free some space, then come back '
                  'here.',
              duration: const Duration(seconds: 8),
            )
          : showFailureToast(context, state.saveError!),
      child: BlocSelector<WorkoutCubit, WorkoutState, bool>(
        selector: (state) => state.isInProgress,
        builder: (context, isInProgress) =>
            isInProgress ? const WorkoutOverview() : const StartView(),
      ),
    );
  }
}
