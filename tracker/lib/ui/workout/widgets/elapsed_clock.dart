import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// "42:13" or "1:02:13".
String formatElapsed(Duration elapsed) {
  final total = elapsed.isNegative ? 0 : elapsed.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total ~/ 60) % 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// The workout's length as a save would store it: the time since [start],
/// ticking every second, or standing at [end] while a restored workout keeps
/// it.
class ElapsedClock extends StatefulWidget {
  const ElapsedClock({
    super.key,
    required this.start,
    this.keepsEnd = false,
    this.end,
    this.style,
  });

  final DateTime start;

  /// See [WorkoutState.keepsEndTime]; a kept end that is not known, or is the
  /// start, shows no length.
  final bool keepsEnd;
  final DateTime? end;
  final TextStyle? style;

  @override
  State<ElapsedClock> createState() => _ElapsedClockState();
}

class _ElapsedClockState extends State<ElapsedClock> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  @override
  void didUpdateWidget(ElapsedClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _tick();
  }

  /// Runs the timer only while the clock moves.
  void _tick() {
    if (widget.keepsEnd) {
      _ticker?.cancel();
      _ticker = null;
    } else {
      _ticker ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    switch (widget.keepsEnd ? widget.end : DateTime.now()) {
      final end? when !widget.keepsEnd || end != widget.start => formatElapsed(
        end.difference(widget.start),
      ),
      _ => '--:--',
    },
    style: (widget.style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
    maxLines: 1,
  );
}
