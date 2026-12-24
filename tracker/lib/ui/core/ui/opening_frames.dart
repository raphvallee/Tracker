import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tracker/routing/tab_navigation.dart';

/// Spreads the building of a page or a sheet over its first two frames.
///
/// What slides in is still wholly off the screen in its first frame: the
/// animation starts from there. So nothing is painted then, and [split] lays
/// out only the top part of a page, whose lists build their rows as there is
/// room for them. The second frame, the first one anybody sees, has all of
/// it. What opens without an animation is whole from the first frame.
class OpeningFrames extends StatefulWidget {
  const OpeningFrames({super.key, this.split = false, required this.child});

  /// Lays out only a part of [child] in the first frame, for a page that
  /// fills the screen whatever its size.
  final bool split;
  final Widget child;

  /// Whether the page or sheet [context] is in is off the screen now, in its
  /// first frame, or in a hidden tab, which is built before it is first opened:
  /// a page that is one big widget can leave parts of itself to the frames
  /// after.
  static bool isFirst(BuildContext context) =>
      TabVisibilityScope.shownOf(context)?.value == false ||
      (context
              .findAncestorStateOfType<_OpeningFramesState>()
              ?._startsOffScreen ??
          false);

  @override
  State<OpeningFrames> createState() => _OpeningFramesState();
}

class _OpeningFramesState extends State<OpeningFrames> {
  bool? _offScreen;
  Animation<double>? _animation;

  bool get _startsOffScreen =>
      _animation?.status == AnimationStatus.forward && _animation?.value == 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animation = ModalRoute.of(context)?.animation;
    _offScreen ??= _startsOffScreen;
  }

  @override
  Widget build(BuildContext context) => _OpeningFrames(
    offScreen: _offScreen!,
    split: widget.split,
    child: widget.child,
  );
}

/// A part of a page that is one big widget, not a list, built [frames] frames
/// after the page's first one, so the page is not built all at once. Only this
/// builds then, not the page. Use it for what is under the bottom of the
/// screen, or off the screen with the whole page ([frames] 1), so nothing is
/// seen to come in. What opens without an animation is whole from the start,
/// and so is a part that joins a page already open, unless it is [arriving].
class LaterFrame extends StatefulWidget {
  const LaterFrame({
    super.key,
    required this.frames,
    this.height = 0,
    this.arriving = false,
    required this.child,
  });

  final int frames;

  /// About how tall [child] is: the room kept for it until it is built.
  final double height;

  /// Whether this part comes in with something else than a page, which nobody
  /// sees for its first [frames] frames.
  final bool arriving;
  final Widget child;

  @override
  State<LaterFrame> createState() => _LaterFrameState();
}

class _LaterFrameState extends State<LaterFrame> {
  /// How many frames are left to wait; null until it is known.
  int? _left;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_left != null) return;
    _left = widget.arriving || OpeningFrames.isFirst(context)
        ? widget.frames
        : 0;
    _wait();
  }

  void _wait() {
    if (_left == 0) return;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        _left = _left! - 1;
        _left == 0 ? setState(() {}) : _wait();
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) =>
      _left == 0 ? widget.child : SizedBox(height: widget.height);
}

class _OpeningFrames extends SingleChildRenderObjectWidget {
  const _OpeningFrames({
    required this.offScreen,
    required this.split,
    required super.child,
  });

  final bool offScreen;
  final bool split;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOpeningFrames(first: offScreen, split: split);
}

class _RenderOpeningFrames extends RenderProxyBox {
  _RenderOpeningFrames({required this._first, required this.split});

  /// How much of the page's height the first frame lays out. Lists build a
  /// little more than that, and the first frame also makes the route.
  static const double _part = 0.4;

  final bool split;
  bool _first;
  bool _asked = false;

  void _showNext() {
    if (_asked) return;
    _asked = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _first = false;
        if (!attached) return;
        if (split) markNeedsLayout();
        markNeedsPaint();
      })
      ..ensureVisualUpdate();
  }

  @override
  void performLayout() {
    if (!_first) return super.performLayout();
    _showNext();
    if (!split || !constraints.hasBoundedHeight) return super.performLayout();
    final all = constraints.biggest;
    child?.layout(BoxConstraints.tight(Size(all.width, all.height * _part)));
    size = all;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_first) super.paint(context, offset);
  }
}
