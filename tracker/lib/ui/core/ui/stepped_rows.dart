import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A list whose rows are built over several frames: as many as [steps] says,
/// one step a frame, then all of them. For a list replaced at once by a key,
/// a tap or a page coming in, where a screen full of new rows is too much for
/// one frame. The first step nobody can see past must hold every row in view,
/// so nothing is seen to come in: a step before that one is only for a frame
/// in which the list itself is not seen.
class SteppedRows extends StatefulWidget {
  const SteppedRows({
    super.key,
    required this.run,
    required this.steps,
    required this.count,
    required this.builder,
  });

  /// Names what the list shows: another one starts over at the first of
  /// [steps]. Scrolled down, the rows in view are not the first ones, so then
  /// it does not.
  final Object? run;
  final List<int> steps;

  /// How many rows there are in all.
  final int count;

  /// Builds the list with its first [count] rows.
  final Widget Function(BuildContext context, int count) builder;

  @override
  State<SteppedRows> createState() => _SteppedRowsState();
}

class _SteppedRowsState extends State<SteppedRows> {
  int _step = 0;
  bool _waiting = false;

  int get _built {
    final steps = widget.steps;
    return _step < steps.length && steps[_step] < widget.count
        ? steps[_step]
        : widget.count;
  }

  @override
  void initState() {
    super.initState();
    _goOn();
  }

  @override
  void didUpdateWidget(SteppedRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.run != oldWidget.run) {
      final position = Scrollable.maybeOf(context)?.position;
      final scrolled = position != null && position.pixels > 0;
      _step = scrolled ? widget.steps.length : 0;
    }
    _goOn();
  }

  void _goOn() {
    if (_waiting || _built >= widget.count) return;
    _waiting = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _waiting = false;
        if (!mounted || _built >= widget.count) return;
        setState(() => _step++);
        _goOn();
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _built);
}
