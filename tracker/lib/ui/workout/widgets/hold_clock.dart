import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/active_hold.dart';
import 'package:tracker/domain/models/hold_time.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/hold_entry.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/swipeable_text.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Builds with what [hold]'s clock shows, again on each whole second while
/// it runs; null without a hold.
class HoldTicker extends StatefulWidget {
  const HoldTicker({super.key, required this.hold, required this.builder});

  final ActiveHold? hold;
  final Widget Function(BuildContext context, HoldReading? reading) builder;

  @override
  State<HoldTicker> createState() => _HoldTickerState();
}

class _HoldTickerState extends State<HoldTicker> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(HoldTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hold != widget.hold) _schedule();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _schedule() {
    _tick?.cancel();
    final hold = widget.hold;
    if (hold == null || !hold.isRunning) return;
    final into = DateTime.now().difference(hold.start).inMilliseconds % 1000;
    _tick = Timer(Duration(milliseconds: 1000 - into), () {
      setState(() {});
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.hold?.readAt(DateTime.now()));
}

/// The clock of a hold: "3" while getting in position, then "0:42".
String holdClockLabel(HoldReading reading) => reading.isCountingDown
    ? '${reading.countdown}'
    : holdLabel(reading.seconds);

/// The line under the clock: "0:18 to go", "0:08 past your target".
String holdStatus(HoldReading reading, {String? last}) {
  if (reading.isCountingDown) return 'Get in position';
  final target = reading.target;
  if (target == null) return last == null ? 'Holding' : 'Last time $last';
  final left = target - reading.seconds;
  return left > 0
      ? '${holdLabel(left)} to go'
      : left == 0
      ? 'Target reached'
      : '${holdLabel(-left)} past your target';
}

/// How much of the target is held, gliding from second to second. It keeps
/// its room through the countdown, unseen.
class HoldProgress extends StatelessWidget {
  const HoldProgress({
    super.key,
    required this.reading,
    required this.color,
    required this.track,
    this.height = 8,
  });

  final HoldReading reading;
  final Color color;
  final Color track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final progress = reading.progress;
    if (progress == null) return const SizedBox.shrink();
    return Opacity(
      opacity: reading.isCountingDown ? 0 : 1,
      child: RepaintBoundary(
        child: Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: track,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: AnimatedFractionallySizedBox(
            duration: Motion.of(context, const Duration(seconds: 1)),
            alignment: AlignmentDirectional.centerStart,
            widthFactor: progress,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    );
  }
}

/// Buzzes the phone once as a hold reaches its target, whatever screen is
/// shown, and keeps the screen on while one runs. It sits under the Workout
/// tab, which lives as long as the app does.
class HoldAlarm extends StatefulWidget {
  const HoldAlarm({super.key, required this.child});

  final Widget child;

  @override
  State<HoldAlarm> createState() => _HoldAlarmState();
}

class _HoldAlarmState extends State<HoldAlarm> {
  /// How long past its target a hold keeps the screen on: one that was
  /// forgotten lets it go off.
  static const _awakeFor = Duration(minutes: 15);

  Timer? _buzz;
  Timer? _sleep;
  ActiveHold? _hold;
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    _follow(context.read<WorkoutCubit>().state.hold);
  }

  @override
  void dispose() {
    _buzz?.cancel();
    _sleep?.cancel();
    _keepAwake(false);
    super.dispose();
  }

  void _follow(ActiveHold? hold) {
    final running = hold != null && hold.isRunning ? hold : null;
    if (running == _hold) return;
    _hold = running;
    _buzz?.cancel();
    _sleep?.cancel();
    if (running == null) {
      _keepAwake(false);
      return;
    }
    final now = DateTime.now();
    final due = running.due;
    if (due != null && due.isAfter(now)) {
      _buzz = Timer(due.difference(now), () {
        // Never late, after the app slept.
        if (DateTime.now().difference(due) < const Duration(seconds: 3)) {
          Haptics.alarm();
        }
      });
    }
    final awake = (due ?? running.start).add(_awakeFor).difference(now);
    _keepAwake(awake > Duration.zero);
    if (_awake) _sleep = Timer(awake, () => _keepAwake(false));
  }

  void _keepAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    unawaited(_toggleWakelock(on));
  }

  static Future<void> _toggleWakelock(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } on Object catch (error, stackTrace) {
      // The hold runs on; the screen may just go off.
      AppLog.error('wakelock', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<WorkoutCubit, WorkoutState>(
        listenWhen: (a, b) => a.hold != b.hold,
        listener: (_, state) => _follow(state.hold),
        child: widget.child,
      );
}

/// Opens the running hold over the whole screen: it grows out of the set's
/// card ([cardRect], null once that is gone) and shrinks back into it when
/// the hold ends or it is left. Completes once it is closing.
Future<void> showFullScreenHold(
  BuildContext context, {
  required String title,
  required Rect? Function() cardRect,
  required String? last,
  required VoidCallback onLeave,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  _FullScreenRoute(
    duration: Motion.of(context, Motion.roomIn),
    cardRect: cardRect,
    builder: (_) => _FullScreenHold(title: title, last: last, onLeave: onLeave),
  ),
);

class _FullScreenRoute extends PageRoute<void> {
  _FullScreenRoute({
    required this.duration,
    required this.cardRect,
    required this.builder,
  });

  final Duration duration;
  final Rect? Function() cardRect;
  final WidgetBuilder builder;

  @override
  Duration get transitionDuration => duration;

  @override
  bool get opaque => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      // Closing runs the same curve backwards.
      final t = animation.status == AnimationStatus.reverse
          ? Motion.exit.transform(animation.value)
          : Motion.enter.transform(animation.value);
      return IgnorePointer(
        ignoring: animation.status == AnimationStatus.reverse,
        child: Opacity(
          // Only as it leaves the card, so neither cuts to the other.
          opacity: (t / 0.2).clamp(0.0, 1.0),
          child: ClipRRect(clipper: _Grow(t, cardRect), child: child),
        ),
      );
    },
  );
}

/// The card's rectangle growing to the screen's.
class _Grow extends CustomClipper<RRect> {
  const _Grow(this.t, this.cardRect);

  final double t;
  final Rect? Function() cardRect;

  @override
  RRect getClip(Size size) {
    final screen = Offset.zero & size;
    final card =
        cardRect() ??
        Rect.fromCenter(
          center: screen.center,
          width: size.width * 0.9,
          height: size.height * 0.4,
        );
    return RRect.fromRectAndRadius(
      Rect.lerp(card, screen, t)!,
      Radius.circular(14 * (1 - t)),
    );
  }

  @override
  bool shouldReclip(_Grow oldClipper) => true;
}

class _FullScreenHold extends StatefulWidget {
  const _FullScreenHold({
    required this.title,
    required this.last,
    required this.onLeave,
  });

  /// "Plank, set 2".
  final String title;
  final String? last;

  /// Left with the hold still running.
  final VoidCallback onLeave;

  @override
  State<_FullScreenHold> createState() => _FullScreenHoldState();
}

class _FullScreenHoldState extends State<_FullScreenHold> {
  /// The hold as it last ran, shown while the page closes.
  late ActiveHold? _hold = context.read<WorkoutCubit>().state.hold;
  bool _closing = false;

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final ink = accents.liveForeground;
    final label = theme.typography.body.lg.copyWith(
      color: ink,
      fontWeight: FontWeight.w600,
    );
    final page = HoldTicker(
      hold: _hold,
      builder: (context, reading) {
        if (reading == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: SwipeableText(
                    widget.title,
                    style: label.copyWith(
                      fontSize: theme.typography.body.md.fontSize,
                    ),
                  ),
                ),
                HoldSizeButton(
                  icon: FLucideIcons.minimize2,
                  label: 'Leave full screen',
                  color: ink,
                  onTap: _close,
                ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          holdClockLabel(reading),
                          maxLines: 1,
                          style: holdNumberStyle(context, 124, color: ink),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    HoldProgress(
                      reading: reading,
                      color: ink,
                      track: ink.withValues(alpha: 0.25),
                      height: 10,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      holdStatus(reading, last: widget.last),
                      textAlign: TextAlign.center,
                      style: label,
                    ),
                  ],
                ),
              ),
            ),
            HoldStopButton(
              reading: reading,
              fill: ink,
              ink: theme.colors.foreground,
            ),
          ],
        );
      },
    );
    return BlocListener<WorkoutCubit, WorkoutState>(
      listenWhen: (a, b) => a.hold != b.hold,
      listener: (context, state) {
        final hold = state.hold;
        if (hold != null && hold.isRunning) {
          setState(() => _hold = hold);
        } else {
          // Its last reading stays as the page shrinks away.
          if (hold != null) setState(() => _hold = hold);
          _close();
        }
      },
      child: PopScope(
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) return;
          _closing = true;
          final hold = context.read<WorkoutCubit>().state.hold;
          if (hold != null && hold.isRunning) widget.onLeave();
        },
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value:
              ThemeData.estimateBrightnessForColor(accents.live) ==
                  Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: Material(
            color: accents.live,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: page,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grows a hold to the full screen, or back.
class HoldSizeButton extends StatelessWidget {
  const HoldSizeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FTappable(
    semanticsLabel: label,
    excludeSemantics: true,
    onPress: onTap,
    child: SizedBox(
      width: 44,
      height: 44,
      child: AppIcon(icon, size: 20, color: color),
    ),
  );
}

/// Ends the hold: Stop, or Cancel while still getting in position.
class HoldStopButton extends StatelessWidget {
  const HoldStopButton({super.key, required this.reading, this.fill, this.ink});

  final HoldReading reading;

  /// Ink by default.
  final Color? fill;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final counting = reading.isCountingDown;
    return AccentButton(
      large: true,
      prefix: counting ? null : FLucideIcons.square,
      label: counting ? 'Cancel' : 'Stop',
      labelKey: counting,
      fill: fill ?? colors.foreground,
      ink: ink ?? colors.background,
      onPress: () {
        Haptics.grab();
        context.read<WorkoutCubit>().stopHold();
      },
    );
  }
}
