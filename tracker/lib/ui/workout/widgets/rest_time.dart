import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/rest_alerts.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'elapsed_clock.dart';

/// The default rest while the rest clock is a timer; null with the
/// stopwatch, or without settings.
int? timerDefaultRest(SettingsState? settings) =>
    settings != null && settings.restClock == RestClock.timer
    ? settings.defaultRestSeconds
    : null;

/// How long the timer counts down after [workout]'s last set: the rest its
/// exercise plans, else the default. Null while the rest clock is a
/// stopwatch.
Duration? restTimerLength(WorkoutState workout, SettingsState? settings) {
  final fallback = timerDefaultRest(settings);
  if (fallback == null) return null;
  return Duration(seconds: ownRest(workout.restSeconds) ?? fallback);
}

/// How long since the workout's last set ([since]), beside the next step.
///
/// Without a [rest] it is the stopwatch: the time counting up, nothing to
/// set. With one it is the timer: a box beside Log that empties as the rest
/// runs out, then once it reaches 0:00 turns to an ink outline and counts up
/// from the full rest (2:00 ... 0:01, 0:00, 2:01). [compact] is the time
/// alone, for the bar on the phone keyboard, or as large as [style] has it.
class RestTime extends StatefulWidget {
  const RestTime({
    super.key,
    required this.since,
    this.rest,
    this.compact = false,
    this.style,
  });

  final DateTime since;
  final Duration? rest;
  final bool compact;

  /// Over the style of a [compact] time. Its color stays the clock's.
  final TextStyle? style;

  @override
  State<RestTime> createState() => _RestTimeState();
}

class _RestTimeState extends State<RestTime> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(RestTime oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.since != widget.since) {
      _tick?.cancel();
      _schedule();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Ticks on each whole second since the set, so the time turns over when
  /// it should rather than up to a second late.
  void _schedule() {
    final ms = DateTime.now().difference(widget.since).inMilliseconds;
    final into = ms.isNegative ? 0 : ms % 1000;
    _tick = Timer(Duration(milliseconds: 1000 - into), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final elapsed = DateTime.now().difference(widget.since);
    final compactStyle = theme.typography.body.sm
        .copyWith(
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        )
        .merge(widget.style);
    final timeStyle = theme.typography.body.lg.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelStyle = theme.typography.body.xs.copyWith(
      fontSize: 11,
      height: 1.2,
      color: theme.colors.mutedForeground,
    );
    final rest = widget.rest;
    if (rest == null) {
      final time = formatElapsed(elapsed);
      if (widget.compact) {
        return Semantics(
          label: 'Resting',
          child: Text(
            time,
            maxLines: 1,
            style: compactStyle.copyWith(color: accents.live),
          ),
        );
      }
      return ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 52),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              time,
              maxLines: 1,
              style: timeStyle.copyWith(color: accents.live),
            ),
            Text('Resting', style: labelStyle),
          ],
        ),
      );
    }

    final reading = readRest(elapsed, rest.inSeconds);
    final time = restLabel(reading.seconds);
    final done = reading.done;
    final ink = done ? theme.colors.foreground : accents.live;
    // At 0:00 the box turns over in one 220 ms motion: the outline, the
    // time's colour and the label (M1).
    final duration = Motion.of(context, Motion.state);
    final status = done ? 'Rest done' : 'Rest left';
    if (widget.compact) {
      return Semantics(
        label: status,
        child: AnimatedDefaultTextStyle(
          duration: duration,
          style: compactStyle.copyWith(color: ink),
          child: Text(time, maxLines: 1),
        ),
      );
    }
    return AnimatedContainer(
      duration: duration,
      curve: Motion.enter,
      // Large text needs more than the button's height.
      constraints: const BoxConstraints(minWidth: 78, minHeight: 52),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
      // Over the fill, so it drains under the outline.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: done
              ? theme.colors.foreground
              : theme.colors.tint(accents.live, 0.28),
          width: done ? 1.5 : 1,
        ),
      ),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: <Widget>[
          // What is left of the rest. A step a second is under a pixel for
          // the usual rests, so it moves without an animation of its own.
          Positioned.fill(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: reading.left,
                heightFactor: 1,
                child: ColoredBox(color: accents.liveSoft),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AnimatedDefaultTextStyle(
                  duration: duration,
                  style: timeStyle.copyWith(color: ink),
                  child: Text(time, maxLines: 1),
                ),
                AnimatedSwitcher(
                  duration: duration,
                  switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
                  switchOutCurve: const Interval(0.7, 1),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: <Widget>[...previous, ?current],
                  ),
                  child: Text(
                    status,
                    key: ValueKey(done),
                    maxLines: 1,
                    style: labelStyle.copyWith(
                      color: done ? theme.colors.foreground : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Says once when the running workout's rest timer reaches 0:00, whatever
/// screen is shown: the phone buzzes, or shows a notification while the app is
/// out of sight, where it does not run. It sits under the Workout tab, which
/// lives as long as the app does. A rest that ran out while the app slept does
/// not buzz late.
///
/// The system only holds a notification while the app is out of sight. Logging a
/// set then asks nothing of it, and none can show over the app or be left
/// behind by a change made in it.
class RestAlarm extends StatefulWidget {
  const RestAlarm({super.key, required this.child});

  final Widget child;

  @override
  State<RestAlarm> createState() => _RestAlarmState();
}

class _RestAlarmState extends State<RestAlarm> {
  static const _alerts = RestAlerts();

  /// Asked of the system once per run of the app; it asks the person once ever.
  static bool _asked = false;

  late final AppLifecycleListener _sight;
  Timer? _timer;
  DateTime? _due;
  bool _started = false;
  bool _hidden = false;

  /// Whether the system says that [_due] is reached, and the phone need not
  /// buzz; null while the app is in sight.
  Future<bool>? _handedOver;

  @override
  void initState() {
    super.initState();
    _sight = AppLifecycleListener(onHide: _hide, onShow: _show);
    // One from before the app was closed.
    unawaited(_alerts.clear());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _schedule();
  }

  @override
  void dispose() {
    _sight.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    final workout = context.read<WorkoutCubit>().state;
    final due = restOverAt(
      inProgress: workout.isInProgress,
      lastSetAt: workout.lastSetAt,
      rest: restTimerLength(workout, SettingsCubit.maybeOf(context)?.state),
      holding: workout.hold?.isRunning ?? false,
    );
    if (due == _due) return;
    _due = due;
    _handedOver = null;
    _timer?.cancel();
    _timer = switch (_left) {
      final left? => Timer(left, () => _ring(due!)),
      null => null,
    };
    if (_hidden) _handOver();
  }

  /// How long until [_due]; null when it is over or there is none.
  Duration? get _left {
    final left = _due?.difference(DateTime.now());
    return left == null || left.isNegative ? null : left;
  }

  Future<void> _ring(DateTime due) async {
    if (DateTime.now().difference(due) >= const Duration(seconds: 3)) return;
    if (await _handedOver ?? false) return;
    Haptics.alarm();
  }

  void _hide() {
    _hidden = true;
    _handOver();
  }

  void _handOver() {
    if (_left case final left?) {
      _handedOver = _alerts.schedule(left);
    } else {
      unawaited(_alerts.clear());
    }
  }

  void _show() {
    _hidden = false;
    // Kept for a rest that is over: the system has said so.
    if (_left != null) _handedOver = null;
    unawaited(_alerts.clear());
  }

  /// The first rest to wait for is when it matters whether the phone may say
  /// that it is over.
  void _workoutChanged() {
    _schedule();
    if (_asked || _left == null) return;
    _asked = true;
    unawaited(_alerts.ask());
  }

  @override
  Widget build(BuildContext context) {
    Widget child = BlocListener<WorkoutCubit, WorkoutState>(
      listenWhen: (a, b) =>
          a.lastSetAt != b.lastSetAt ||
          a.restSeconds != b.restSeconds ||
          a.isInProgress != b.isInProgress ||
          a.hold?.isRunning != b.hold?.isRunning,
      listener: (_, _) => _workoutChanged(),
      child: widget.child,
    );
    if (SettingsCubit.maybeOf(context) != null) {
      child = BlocListener<SettingsCubit, SettingsState>(
        listenWhen: (a, b) =>
            a.restClock != b.restClock ||
            a.defaultRestSeconds != b.defaultRestSeconds,
        listener: (_, _) => _schedule(),
        child: child,
      );
    }
    return child;
  }
}
