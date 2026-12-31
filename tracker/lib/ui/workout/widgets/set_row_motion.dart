import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/step_button.dart';

/// The motion of the exercise page's set rows. Two rows move on every frame
/// as one set gives way to the next, each with text fields in it, so nothing
/// here builds or lays out a row's parts again as it moves: they are laid out
/// once, and the render objects below read where the motion stands and only
/// give them their places, their room and how much of them shows.

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Where a set row's motion stands. It tells when that changes.
class SetMotion implements Listenable {
  const SetMotion._({
    required this._all,
    required this._open,
    required this._labels,
    required this._logged,
    required this._compare,
    required this._record,
  });

  final Listenable _all;
  final Animation<double> _open;
  final Animation<double> _labels;
  final Animation<double> _logged;
  final Animation<double> _compare;
  final Animation<double> _record;

  /// 0 folded, 1 open: the numbers and the room the row takes.
  double get open => _open.value;

  /// How far the labels over the open row's numbers have faded in.
  double get labels => _labels.value;

  /// 0 waiting, 1 logged: how much of the row's edge is filled.
  double get logged => _logged.value;

  /// How much of the comparison under the numbers is there.
  double get compare => _compare.value;

  /// 0 a set like any other, 1 the workout's PR: how far its mark is there.
  double get record => _record.value;

  /// The same, all the way open.
  SetMotion get opened => SetMotion._(
    all: _all,
    open: kAlwaysCompleteAnimation,
    labels: _labels,
    logged: _logged,
    compare: _compare,
    record: _record,
  );

  @override
  void addListener(VoidCallback listener) => _all.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _all.removeListener(listener);
}

/// Which looks of the row there is anything of: the open one while the row is
/// open or on its way, the folded one while it is not all the way open.
typedef SetLooks = ({bool open, bool folded, bool comparing, bool record});

/// Moves a set row between its looks over 220 ms. Folding mirrors opening
/// (the same curve, backwards), so when the set being done switches, what
/// one row gives up the other takes at every frame and the rows below stay
/// put. The open row's labels go in the first 30 % of its folding and come
/// in over the last 60 % of its opening, so it reads as one set closing,
/// then the next opening. Logging fills the row's edge over 220 ms. A PR's
/// mark then grows in; when a heavier set takes it over, one goes as the
/// other comes. With reduced motion every change is immediate.
///
/// [builder] only builds when a look comes or goes, not on the frames between:
/// what moves reads the [SetMotion] itself.
class SetRowMotion extends StatefulWidget {
  const SetRowMotion({
    super.key,
    required this.open,
    required this.logged,
    required this.comparing,
    required this.record,
    required this.best,
    required this.still,
    required this.builder,
    this.onOpening,
  });

  final bool open;
  final bool logged;
  final bool comparing;

  /// The set is the workout's PR, over [best].
  final bool record;
  final PersonalBest? best;

  /// Nothing moves while this is true: a row whose set changes waits for the
  /// other ones that move with it to be built.
  final ValueListenable<bool> still;
  final Widget Function(BuildContext context, SetMotion motion, SetLooks looks)
  builder;

  /// Called each frame the row opens, with the row's context and the share
  /// of what was left of the way that frame covered: 1 once it is open, on
  /// the frame after, against the final layout.
  final void Function(BuildContext context, double share)? onOpening;

  @override
  State<SetRowMotion> createState() => _SetRowMotionState();
}

class _SetRowMotionState extends State<SetRowMotion>
    with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.open ? 1 : 0,
  );
  // Each runs backwards on the way back: easing in, backwards, eases out,
  // and easeInCubic is easeOutCubic flipped, so a folding row loses height
  // exactly as fast as an opening one gains it.
  late final CurvedAnimation _openness = CurvedAnimation(
    parent: _open,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final CurvedAnimation _labels = CurvedAnimation(
    parent: _open,
    curve: const Interval(0.4, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.7, 1),
  );
  late final AnimationController _logged = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.logged ? 1 : 0,
  );
  late final CurvedAnimation _loggedness = CurvedAnimation(
    parent: _logged,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final AnimationController _compare = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: widget.comparing ? 1 : 0,
  );
  late final CurvedAnimation _compared = CurvedAnimation(
    parent: _compare,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  late final AnimationController _record = AnimationController(
    vsync: this,
    duration: Motion.record,
    value: widget.record ? 1 : 0,
  );
  late final CurvedAnimation _filled = CurvedAnimation(
    parent: _record,
    curve: const Interval(0.3, 1, curve: Motion.enter),
    reverseCurve: const Interval(0.3, 1, curve: Motion.exit),
  );
  late final SetMotion _motion = SetMotion._(
    all: Listenable.merge([_open, _logged, _compare, _record]),
    open: _openness,
    labels: _labels,
    logged: _loggedness,
    compare: _compared,
    record: _filled,
  );

  late SetLooks _looks;

  /// How open the row was on the last frame [SetRowMotion.onOpening] saw.
  double _followed = 0;

  /// What to do once the rows need not stand still any more, by controller.
  final Map<AnimationController, VoidCallback> _waiting = {};

  /// The rows with a look that is over, but still built: each takes it out in
  /// a frame of its own, once the motion is.
  static final Set<_SetRowMotionState> _finished = {};
  static bool _clearing = false;

  static void _clearNext() {
    if (_clearing) return;
    _clearing = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _clearing = false;
        if (_finished.isEmpty) return;
        final state = _finished.first;
        _finished.remove(state);
        state.setState(() => state._looks = state._now);
        if (_finished.isNotEmpty) _clearNext();
      })
      ..ensureVisualUpdate();
  }

  SetLooks get _now => (
    open: widget.open || _motion.open > 0,
    folded: !widget.open || _motion.open < 1,
    comparing: widget.comparing || _motion.compare > 0,
    record: widget.record || _motion.record > 0,
  );

  @override
  void initState() {
    super.initState();
    _open
      ..addListener(_onOpenFrame)
      ..addStatusListener(_onOpenStatus);
    _motion.addListener(_onFrame);
    widget.still.addListener(_onStill);
    _looks = _now;
  }

  /// A look that comes is built at once; one that is over takes no room and is
  /// not drawn, so it can go later.
  void _onFrame() {
    final now = _now;
    if (now == _looks) return;
    final both = (
      open: now.open || _looks.open,
      folded: now.folded || _looks.folded,
      comparing: now.comparing || _looks.comparing,
      record: now.record || _looks.record,
    );
    if (both != _looks) setState(() => _looks = both);
    _finished.add(this);
    _clearNext();
  }

  void _onStill() {
    if (widget.still.value) return;
    final waiting = [..._waiting.values];
    _waiting.clear();
    for (final start in waiting) {
      start();
    }
  }

  void _onOpenFrame() {
    if (_open.status != AnimationStatus.forward) return;
    final now = _openness.value;
    final left = 1 - _followed;
    if (left > 0) {
      widget.onOpening?.call(
        context,
        ((now - _followed) / left).clamp(0.0, 1.0),
      );
    }
    _followed = now;
  }

  void _onOpenStatus(AnimationStatus status) {
    if (status == AnimationStatus.forward) {
      _followed = _openness.value;
    } else if (status == AnimationStatus.completed &&
        widget.onOpening != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) widget.onOpening?.call(context, 1);
      });
    }
  }

  @override
  void didUpdateWidget(SetRowMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.still, oldWidget.still)) {
      oldWidget.still.removeListener(_onStill);
      widget.still.addListener(_onStill);
    }
    final instant = Motion.reduced(context);
    if (widget.open != oldWidget.open) _drive(_open, widget.open, instant);
    if (widget.logged != oldWidget.logged) {
      _drive(_logged, widget.logged, instant);
    }
    if (widget.comparing != oldWidget.comparing) {
      _drive(_compare, widget.comparing, instant);
    }
    if (widget.record != oldWidget.record) {
      // The best to beat was only just read, or changed: nothing was lifted
      // now, so there is nothing to watch.
      final read = widget.best != oldWidget.best;
      _drive(_record, widget.record, instant || read);
    }
    _looks = _now;
    _finished.remove(this);
  }

  void _drive(AnimationController controller, bool on, bool instant) {
    if (widget.still.value) {
      _waiting[controller] = () => _move(controller, on, instant);
    } else {
      _waiting.remove(controller);
      _move(controller, on, instant);
    }
  }

  void _move(AnimationController controller, bool on, bool instant) {
    if (instant) {
      controller.value = on ? 1 : 0;
    } else if (on) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  @override
  void dispose() {
    _finished.remove(this);
    widget.still.removeListener(_onStill);
    _openness.dispose();
    _labels.dispose();
    _loggedness.dispose();
    _compared.dispose();
    _filled.dispose();
    _open.dispose();
    _logged.dispose();
    _compare.dispose();
    _record.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _motion, _looks);
}

/// A part of a set row whose look follows the motion: built again on the
/// frames that change something of [from], which are few.
class SetMotionPart extends StatefulWidget {
  const SetMotionPart({
    super.key,
    required this.motion,
    required this.from,
    required this.builder,
  });

  final SetMotion motion;

  /// What of the motion it is built from.
  final List<double> Function(SetMotion motion) from;
  final WidgetBuilder builder;

  @override
  State<SetMotionPart> createState() => _SetMotionPartState();
}

class _SetMotionPartState extends State<SetMotionPart> {
  late List<double> _from = widget.from(widget.motion);

  @override
  void initState() {
    super.initState();
    widget.motion.addListener(_follow);
  }

  void _follow() {
    final now = widget.from(widget.motion);
    if (!listEquals(now, _from)) setState(() => _from = now);
  }

  @override
  void didUpdateWidget(SetMotionPart old) {
    super.didUpdateWidget(old);
    if (!identical(old.motion, widget.motion)) {
      old.motion.removeListener(_follow);
      widget.motion.addListener(_follow);
    }
    _from = widget.from(widget.motion);
  }

  @override
  void dispose() {
    widget.motion.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// A render object that reads [motion] as it lays out and paints.
mixin _Moves on RenderBox {
  SetMotion get motion => _motion;
  late SetMotion _motion;
  set motion(SetMotion value) {
    if (identical(value, _motion)) return;
    if (attached) {
      _motion.removeListener(moved);
      value.addListener(moved);
    }
    _motion = value;
    markNeedsLayout();
  }

  /// A frame of the motion.
  void moved() => markNeedsLayout();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(moved);
  }

  @override
  void detach() {
    _motion.removeListener(moved);
    super.detach();
  }

  final Map<Object, LayerHandle<ContainerLayer>> _layers = {};

  LayerHandle<T> _handle<T extends ContainerLayer>((Object, Type) name) =>
      (_layers[name] ??= LayerHandle<T>()) as LayerHandle<T>;

  /// [child] at [offset], [opacity] of it there, cut to [clip].
  void _paintPart(
    PaintingContext context,
    RenderBox child,
    Offset offset,
    Object name, {
    double opacity = 1,
    Rect? clip,
  }) {
    final alpha = (opacity * 255).round();
    if (alpha == 0 || (clip?.isEmpty ?? false)) return;
    void faded(PaintingContext context, Offset offset) {
      if (alpha == 255) {
        context.paintChild(child, offset);
        return;
      }
      final handle = _handle<OpacityLayer>((name, OpacityLayer));
      handle.layer = context.pushOpacity(
        offset,
        alpha,
        (context, offset) => context.paintChild(child, offset),
        oldLayer: handle.layer,
      );
    }

    if (clip == null) {
      faded(context, offset);
      return;
    }
    final handle = _handle<ClipRectLayer>((name, ClipRectLayer));
    handle.layer = context.pushClipRect(
      needsCompositing,
      Offset.zero,
      clip,
      (context, _) => faded(context, offset),
      oldLayer: handle.layer,
    );
  }

  @override
  void dispose() {
    for (final handle in _layers.values) {
      handle.layer = null;
    }
    super.dispose();
  }

  /// The parts fade in layers of their own.
  @override
  bool get alwaysNeedsCompositing => true;
}

Offset _offsetOf(RenderBox child) =>
    (child.parentData! as BoxParentData).offset;

/// How much of [SetRoom]'s child is there.
typedef SetRoomShare = double Function(SetMotion motion);

/// [child] taking a share of its height and fading with that room, so it never
/// opens empty. It is laid out once: its room closing over it costs nothing
/// of what is in it.
class SetRoom extends SingleChildRenderObjectWidget {
  /// The room of a part of the open look.
  SetRoom.open({super.key, required this.motion, required Widget child})
    : share = _open,
      super(child: RepaintBoundary(child: child));

  /// The room of a part of the folded look.
  SetRoom.folded({super.key, required this.motion, required Widget child})
    : share = _folded,
      super(child: RepaintBoundary(child: child));

  /// The room of the open row's comparison.
  SetRoom.comparison({super.key, required this.motion, required Widget child})
    : share = _compared,
      super(child: RepaintBoundary(child: child));

  static double _open(SetMotion motion) => motion.open;
  static double _folded(SetMotion motion) => 1 - motion.open;
  static double _compared(SetMotion motion) => motion.open * motion.compare;

  final SetMotion motion;
  final SetRoomShare share;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSetRoom(motion, share);

  @override
  void updateRenderObject(BuildContext context, RenderSetRoom renderObject) =>
      renderObject
        ..motion = motion
        ..share = share;
}

class RenderSetRoom extends RenderBox
    with RenderObjectWithChildMixin<RenderBox>, _Moves {
  RenderSetRoom(SetMotion motion, this._share) {
    _motion = motion;
  }

  SetRoomShare _share;
  set share(SetRoomShare value) {
    if (value == _share) return;
    _share = value;
    markNeedsLayout();
  }

  double? _laidOut;

  @override
  void moved() {
    if (_share(motion) != _laidOut) markNeedsLayout();
  }

  @override
  void performLayout() {
    final share = _laidOut = _share(motion);
    final child = this.child!
      ..layout(
        BoxConstraints(maxWidth: constraints.maxWidth),
        parentUsesSize: true,
      );
    final width = constraints.constrainWidth(constraints.maxWidth);
    (child.parentData! as BoxParentData).offset = Offset(
      (width - child.size.width) / 2,
      0,
    );
    size = constraints.constrain(Size(width, child.size.height * share));
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _offsetOf(child!),
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    final share = _share(motion);
    if (share <= 0) return;
    _paintPart(
      context,
      child!,
      offset + _offsetOf(child!),
      0,
      opacity: ((share - 0.3) / 0.7).clamp(0.0, 1.0),
      clip: share == 1 ? null : offset & size,
    );
  }
}

/// The mark of a PR: it grows in once the set is logged.
class SetMark extends SingleChildRenderObjectWidget {
  SetMark({super.key, required this.motion, required Widget child})
    : super(child: RepaintBoundary(child: child));

  final SetMotion motion;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSetMark(motion);

  @override
  void updateRenderObject(BuildContext context, RenderSetMark renderObject) =>
      renderObject.motion = motion;
}

class RenderSetMark extends RenderProxyBox with _Moves {
  RenderSetMark(SetMotion motion) {
    _motion = motion;
  }

  double? _painted;

  @override
  void moved() {
    if (motion.record != _painted) markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final record = _painted = motion.record;
    final alpha = (record * 255).round();
    if (alpha == 0) return;
    if (record == 1) {
      context.paintChild(child!, offset);
      return;
    }
    final scale = 0.6 + 0.4 * record;
    final middle = size.center(Offset.zero);
    final transform = Matrix4.identity()
      ..translateByDouble(middle.dx, middle.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-middle.dx, -middle.dy, 0, 1);
    final faded = _handle<OpacityLayer>((0, OpacityLayer));
    faded.layer = context.pushOpacity(offset, alpha, (context, offset) {
      final scaled = _handle<TransformLayer>((0, TransformLayer));
      scaled.layer = context.pushTransform(
        needsCompositing,
        offset,
        transform,
        (context, offset) => context.paintChild(child!, offset),
        oldLayer: scaled.layer,
      );
    }, oldLayer: faded.layer);
  }
}

/// The colors of a set row's edge.
typedef SetEdgeColors = ({
  /// A waiting row's.
  Color rest,

  /// The open row's.
  Color current,

  /// What logging fills it with.
  Color live,
});

enum SetFrameSlot { content, labels }

/// A set row: [content], with [labels] over it while it is open, beside its
/// edge. The edges of an exercise's rows are the plan bar on its side, a
/// piece per set: it fills from the top as the set is logged. Sets done
/// without a rest in between ([joinsAbove], [joinsBelow]) have square ends
/// towards each other, as a superset has on the plan bar.
class SetFrame
    extends SlottedMultiChildRenderObjectWidget<SetFrameSlot, RenderBox> {
  const SetFrame({
    super.key,
    required this.motion,
    required this.colors,
    required this.content,
    this.joinsAbove = false,
    this.joinsBelow = false,
    this.labels,
    this.labelLines = 1,
  });

  final SetMotion motion;
  final SetEdgeColors colors;
  final bool joinsAbove;
  final bool joinsBelow;
  final Widget content;
  final Widget? labels;

  /// How many lines [labels] take: two where large text has no room for
  /// them side by side.
  final int labelLines;

  /// How wide the edge is.
  static const edge = 5.0;

  /// Where the content starts, past the edge.
  static const start = 17.0;

  /// The room over the open row's labels, and between them and its numbers.
  static const _labelGap = 8.0;

  /// How tall the labels are: a line of their text.
  static double labelHeight(BuildContext context) =>
      math.max(16, MediaQuery.textScalerOf(context).scale(16));

  /// Where the open row's content starts, under its labels.
  static double openTop(BuildContext context, {int lines = 1}) =>
      lines * labelHeight(context) + 2 * _labelGap;

  @override
  Iterable<SetFrameSlot> get slots => SetFrameSlot.values;

  @override
  Widget? childForSlot(SetFrameSlot slot) => switch (slot) {
    SetFrameSlot.content => content,
    SetFrameSlot.labels => labels,
  };

  @override
  RenderSetFrame createRenderObject(BuildContext context) => RenderSetFrame(
    motion,
    colors,
    openTop(context, lines: labelLines),
    joinsAbove: joinsAbove,
    joinsBelow: joinsBelow,
  );

  @override
  void updateRenderObject(BuildContext context, RenderSetFrame renderObject) =>
      renderObject
        ..motion = motion
        ..colors = colors
        ..openTop = openTop(context, lines: labelLines)
        ..joinsAbove = joinsAbove
        ..joinsBelow = joinsBelow;
}

class RenderSetFrame extends RenderBox
    with SlottedContainerRenderObjectMixin<SetFrameSlot, RenderBox>, _Moves {
  RenderSetFrame(
    SetMotion motion,
    this._colors,
    this._openTop, {
    required this._joinsAbove,
    required this._joinsBelow,
  }) {
    _motion = motion;
  }

  SetEdgeColors _colors;
  set colors(SetEdgeColors value) {
    if (value == _colors) return;
    _colors = value;
    markNeedsPaint();
  }

  double _openTop;
  set openTop(double value) {
    if (value == _openTop) return;
    _openTop = value;
    markNeedsLayout();
  }

  bool _joinsAbove;
  set joinsAbove(bool value) {
    if (value == _joinsAbove) return;
    _joinsAbove = value;
    markNeedsPaint();
  }

  bool _joinsBelow;
  set joinsBelow(bool value) {
    if (value == _joinsBelow) return;
    _joinsBelow = value;
    markNeedsPaint();
  }

  /// The least a row takes: a finger's height.
  static const _minHeight = 44.0;

  RenderBox get _content => childForSlot(SetFrameSlot.content)!;

  @override
  void performLayout() {
    final t = motion.open;
    final width = constraints.maxWidth;
    final room = BoxConstraints.tightFor(
      width: math.max(0, width - SetFrame.start),
    );
    final content = _content..layout(room, parentUsesSize: true);
    final top = _lerp(2, _openTop, t);
    final bottom = _lerp(2, 6, t);
    _place(content, Offset(SetFrame.start, top));
    size = constraints.constrain(
      Size(width, math.max(_minHeight, top + content.size.height + bottom)),
    );
    if (childForSlot(SetFrameSlot.labels) case final labels?) {
      labels.layout(room, parentUsesSize: true);
      // They rise the last 4px into place as they fade in.
      _place(
        labels,
        Offset(SetFrame.start, SetFrame._labelGap + 4 * (1 - motion.labels)),
      );
    }
  }

  static void _place(RenderBox child, Offset offset) =>
      (child.parentData! as BoxParentData).offset = offset;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final slot in SetFrameSlot.values.reversed) {
      final child = childForSlot(slot);
      if (child == null) continue;
      final hit = result.addWithPaintOffset(
        offset: _offsetOf(child),
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final (:rest, :current, :live) = _colors;
    const round = Radius.circular(SetFrame.edge / 2);
    RRect piece(double height, {required bool whole}) =>
        RRect.fromRectAndCorners(
          offset & Size(SetFrame.edge, height),
          topLeft: _joinsAbove ? Radius.zero : round,
          topRight: _joinsAbove ? Radius.zero : round,
          bottomLeft: whole && _joinsBelow ? Radius.zero : round,
          bottomRight: whole && _joinsBelow ? Radius.zero : round,
        );
    final logged = motion.logged;
    if (logged < 1) {
      context.canvas.drawRRect(
        piece(size.height, whole: true),
        Paint()..color = Color.lerp(rest, current, motion.open)!,
      );
    }
    if (logged > 0) {
      context.canvas.drawRRect(
        piece(size.height * logged, whole: logged == 1),
        Paint()..color = live,
      );
    }
    context.paintChild(_content, offset + _offsetOf(_content));
    if (childForSlot(SetFrameSlot.labels) case final labels?) {
      _paintPart(
        context,
        labels,
        offset + _offsetOf(labels),
        SetFrameSlot.labels,
        opacity: motion.labels,
      );
    }
  }
}

enum SetLineSlot { name, weight, unit, times, reps, end }

/// A set's line: its name, weight × reps as one phrase, then what there is to
/// say about it. The name, the unit and the end fold away as the row opens,
/// and the numbers glide into the room they leave.
///
/// [weight] and [reps] are [SetNumber]s, told their width now and the one
/// they have once the row is open. Folded they are as wide as their number.
/// An [end] too wide for what the phrase leaves, on a narrow phone in large
/// text, goes under it.
class SetLine
    extends SlottedMultiChildRenderObjectWidget<SetLineSlot, RenderBox> {
  const SetLine({
    super.key,
    required this.motion,
    this.name,
    required this.weight,
    this.unit,
    required this.times,
    required this.reps,
    this.end,
  });

  final SetMotion motion;
  final Widget? name;
  final Widget weight;
  final Widget? unit;
  final Widget times;
  final Widget reps;
  final Widget? end;

  @override
  Iterable<SetLineSlot> get slots => SetLineSlot.values;

  @override
  Widget? childForSlot(SetLineSlot slot) => switch (slot) {
    SetLineSlot.name => name,
    SetLineSlot.weight => weight,
    SetLineSlot.unit => unit,
    SetLineSlot.times => times,
    SetLineSlot.reps => reps,
    SetLineSlot.end => end,
  };

  @override
  RenderSetLine createRenderObject(BuildContext context) =>
      RenderSetLine(motion, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderSetLine renderObject) =>
      renderObject
        ..motion = motion
        ..direction = Directionality.of(context);
}

class RenderSetLine extends RenderBox
    with SlottedContainerRenderObjectMixin<SetLineSlot, RenderBox>, _Moves {
  RenderSetLine(SetMotion motion, this._direction) {
    _motion = motion;
  }

  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  /// The least room between the phrase and the end beside it.
  static const _endGap = 10.0;

  /// The room the parts that fold away have now, which cuts them.
  final Map<SetLineSlot, Rect> _rooms = {};

  @override
  void performLayout() {
    final t = motion.open;
    final width = constraints.maxWidth;
    RenderBox? laidOut(SetLineSlot slot, [BoxConstraints? own]) =>
        childForSlot(slot)
          ?..layout(own ?? const BoxConstraints(), parentUsesSize: true);
    final unit = laidOut(SetLineSlot.unit);
    final times = laidOut(SetLineSlot.times)!;
    // As wide as its sign is drawn, which large text widens.
    final timesWidth = times.size.width;
    final unitWidth = unit?.size.width ?? 0;
    final opened = math.max(0.0, (width - timesWidth) / 2);
    double wanted(SetLineSlot slot) =>
        childForSlot(slot)?.getMaxIntrinsicWidth(double.infinity) ?? 0;
    // A number is never cut: where the phrase needs more than the name
    // leaves, a long weight in large text, the name gives up to half of its
    // room and draws smaller.
    final nameRoom = wanted(SetLineSlot.name);
    final phrase =
        wanted(SetLineSlot.weight) +
        unitWidth +
        timesWidth +
        wanted(SetLineSlot.reps);
    final name = laidOut(
      SetLineSlot.name,
      BoxConstraints(
        maxWidth: math.max(nameRoom / 2, math.min(nameRoom, width - phrase)),
      ),
    );
    final nameWidth = name?.size.width ?? 0;
    // Two numbers never need more than there is, and a short one leaves its
    // half to a long one: "142.5" beside "8" in large text.
    final room = math.max(0.0, width - nameWidth - unitWidth - timesWidth);
    final foldedWeight = math.min(
      wanted(SetLineSlot.weight),
      math.max(room / 2, room - wanted(SetLineSlot.reps)),
    );
    final foldedReps = math.min(wanted(SetLineSlot.reps), room - foldedWeight);
    BoxConstraints cellOf(double room) =>
        BoxConstraints(minWidth: room, maxWidth: math.max(room, opened));
    final weightCell = _lerp(foldedWeight, opened, t);
    final repsCell = _lerp(foldedReps, opened, t);
    final weight = laidOut(SetLineSlot.weight, cellOf(weightCell))!;
    final reps = laidOut(SetLineSlot.reps, cellOf(repsCell))!;

    // Laid out for the folded row, whatever the motion.
    final beside =
        width -
        nameWidth -
        foldedWeight -
        unitWidth -
        timesWidth -
        foldedReps -
        _endGap;
    var end = childForSlot(SetLineSlot.end);
    final needs = end?.getMaxIntrinsicWidth(double.infinity) ?? 0;
    final under = end != null && needs > beside;
    // Under the phrase, or as far under the name as it takes to fit. There
    // it is as wide as what it says, so that it starts where the phrase does
    // instead of ending at the far edge, away from its set.
    final underStart = math.max(0.0, math.min(nameWidth, width - needs));
    end = laidOut(
      SetLineSlot.end,
      BoxConstraints.tightFor(
        width: math.max(
          0,
          under ? math.min(needs, width - underStart) : beside,
        ),
      ),
    );

    final timesRoom = _lerp(40, 52, t);
    final line = [
      weight.size.height,
      reps.size.height,
      timesRoom,
      if (name != null && t < 1) name.size.height,
      if (end != null && !under && t < 1) end.size.height,
    ].reduce(math.max);
    final underRoom = under ? end!.size.height * (1 - t) : 0.0;
    size = constraints.constrain(Size(width, line + underRoom));

    final ltr = _direction == TextDirection.ltr;
    void place(RenderBox child, double start, double room, double top) {
      final left = ltr ? start : width - start - room;
      (child.parentData! as BoxParentData).offset = Offset(left, top);
    }

    void cut(
      SetLineSlot slot,
      double start,
      double room,
      double top,
      double h,
    ) => _rooms[slot] = Rect.fromLTWH(
      ltr ? start : width - start - room,
      top,
      math.max(0, room),
      h,
    );

    double middle(RenderBox child) => (timesRoom - child.size.height) / 2;

    var x = 0.0;
    if (name != null) {
      final room = nameWidth * (1 - t);
      // Its end stays with the number beside it.
      place(name, x + room - nameWidth, nameWidth, 0);
      cut(SetLineSlot.name, x, room, 0, line);
      x += room;
    }
    place(weight, x, weightCell, 0);
    x += weightCell;
    if (unit != null) {
      final room = unitWidth * (1 - t);
      place(unit, x, unitWidth, middle(unit));
      cut(SetLineSlot.unit, x, room, 0, line);
      x += room;
    }
    place(
      times,
      x + (timesWidth - times.size.width) / 2,
      times.size.width,
      middle(times),
    );
    x += timesWidth;
    place(reps, x, repsCell, 0);
    x += repsCell;
    if (end != null) {
      if (under) {
        place(end, underStart, end.size.width, line);
        cut(SetLineSlot.end, underStart, end.size.width, line, underRoom);
      } else {
        // It leaves to the side as the reps grow towards it.
        place(end, x + _endGap, end.size.width, 0);
        cut(SetLineSlot.end, x, width - x, 0, line);
      }
    }
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final slot in SetLineSlot.values.reversed) {
      final child = childForSlot(slot);
      if (child == null) continue;
      if (!(_rooms[slot]?.contains(position) ?? true)) continue;
      final hit = result.addWithPaintOffset(
        offset: _offsetOf(child),
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final folded = 1 - motion.open;
    for (final slot in SetLineSlot.values) {
      final child = childForSlot(slot);
      if (child == null) continue;
      final at = offset + _offsetOf(child);
      switch (slot) {
        case SetLineSlot.name || SetLineSlot.unit || SetLineSlot.end:
          _paintPart(
            context,
            child,
            at,
            slot,
            opacity: folded,
            clip: folded == 1 ? null : _rooms[slot]!.shift(offset),
          );
        case SetLineSlot.weight || SetLineSlot.times || SetLineSlot.reps:
          context.paintChild(child, at);
      }
    }
  }
}

enum SetNumberSlot { less, field, more, opened, error }

/// A set's weight or reps: the number alone while the row is folded, and as
/// it opens bigger, in a box, with its steppers beside it.
///
/// [field] is one text field throughout, so the number keeps its focus. It
/// has the open row's size as soon as there is anything of that look
/// ([large]), and is drawn smaller until it gets there, so the number grows
/// into place without a letter being laid out again.
class SetNumber
    extends SlottedMultiChildRenderObjectWidget<SetNumberSlot, RenderBox> {
  const SetNumber({
    super.key,
    required this.motion,
    required this.large,
    required this.smallHeight,
    required this.smallScale,
    required this.background,
    required this.outline,
    required this.field,
    this.openHeight = 32,
    this.less,
    this.more,
    this.opened,
    this.error,
  });

  /// How tall the open row's number is. Larger text makes it taller.
  final double openHeight;

  final SetMotion motion;
  final bool large;

  /// How tall the folded row's number is, and how big it is next to the open
  /// row's.
  final double smallHeight;
  final double smallScale;

  /// The open box's colors.
  final Color background;
  final Color outline;

  final Widget field;
  final Widget? less;
  final Widget? more;

  /// What stands under the number in the open row.
  final Widget? opened;

  /// What is wrong with it, under its box.
  final Widget? error;

  @override
  Iterable<SetNumberSlot> get slots => SetNumberSlot.values;

  @override
  Widget? childForSlot(SetNumberSlot slot) => switch (slot) {
    SetNumberSlot.less => less,
    SetNumberSlot.field => field,
    SetNumberSlot.more => more,
    SetNumberSlot.opened => opened,
    SetNumberSlot.error => error,
  };

  @override
  RenderSetNumber createRenderObject(BuildContext context) => RenderSetNumber(
    motion,
    large: large,
    openHeight: openHeight,
    smallHeight: smallHeight,
    smallScale: smallScale,
    background: background,
    outline: outline,
  );

  @override
  void updateRenderObject(BuildContext context, RenderSetNumber renderObject) =>
      renderObject
        ..motion = motion
        ..large = large
        ..openHeight = openHeight
        ..smallHeight = smallHeight
        ..smallScale = smallScale
        ..background = background
        ..outline = outline;
}

class RenderSetNumber extends RenderBox
    with SlottedContainerRenderObjectMixin<SetNumberSlot, RenderBox>, _Moves {
  RenderSetNumber(
    SetMotion motion, {
    required this._large,
    required this._openHeight,
    required this._smallHeight,
    required this._smallScale,
    required this._background,
    required this._outline,
  }) {
    _motion = motion;
  }

  bool _large;
  set large(bool value) {
    if (value == _large) return;
    _large = value;
    markNeedsLayout();
  }

  double _openHeight;
  set openHeight(double value) {
    if (value == _openHeight) return;
    _openHeight = value;
    markNeedsLayout();
  }

  double _smallHeight;
  set smallHeight(double value) {
    if (value == _smallHeight) return;
    _smallHeight = value;
    markNeedsLayout();
  }

  double _smallScale;
  set smallScale(double value) {
    if (value == _smallScale) return;
    _smallScale = value;
    markNeedsLayout();
  }

  Color _background;
  set background(Color value) {
    if (value == _background) return;
    _background = value;
    markNeedsPaint();
  }

  Color _outline;
  set outline(Color value) {
    if (value == _outline) return;
    _outline = value;
    markNeedsPaint();
  }

  /// The room around the number in the open box, its outline included.
  static const _openInset = 4.0;

  double _inset(double t) => 1 + (_openInset - 1) * t;

  /// The box, without the error under it.
  Size _box = Size.zero;

  /// From the field to where and how big it is drawn.
  Matrix4 _drawn = Matrix4.identity();
  double _scale = 1;

  final Map<SetNumberSlot, Rect> _rooms = {};

  RenderBox get _field => childForSlot(SetNumberSlot.field)!;

  /// The folded row's width: its number's, as it is drawn there.
  @override
  double computeMaxIntrinsicWidth(double height) =>
      _field.getMaxIntrinsicWidth(double.infinity) *
          (_large ? _smallScale : 1) +
      2 * _inset(0);

  @override
  void performLayout() {
    final t = motion.open;
    // See [SetLine]: its width now, and once open.
    final width = constraints.minWidth;
    final openWidth = math.max(width, constraints.maxWidth);
    RenderBox? laidOut(SetNumberSlot slot, BoxConstraints own) =>
        childForSlot(slot)?..layout(own, parentUsesSize: true);
    final less = laidOut(SetNumberSlot.less, const BoxConstraints());
    final more = laidOut(SetNumberSlot.more, const BoxConstraints());
    final lessRoom = (less?.size.width ?? 0) * t;
    final moreRoom = (more?.size.width ?? 0) * t;
    final inset = _inset(t);
    final room = math.max(0.0, width - 2 * inset - lessRoom - moreRoom);
    final openRoom = math.max(
      0.0,
      openWidth -
          2 * _openInset -
          (less?.size.width ?? 0) -
          (more?.size.width ?? 0),
    );
    final field = _field
      ..layout(
        _large
            ? BoxConstraints.tightFor(width: openRoom, height: _openHeight)
            : BoxConstraints.tightFor(width: room),
        parentUsesSize: true,
      );
    _scale = _large ? _lerp(_smallScale, 1, t) : 1;
    final numberHeight = _large
        ? _lerp(_smallHeight, _openHeight, t)
        : field.size.height;

    // The words under the number keep the open row's room too.
    final opened = laidOut(
      SetNumberSlot.opened,
      BoxConstraints(maxWidth: math.max(room, openRoom)),
    );
    final captionHeight = (opened?.size.height ?? 0) * t;

    final content = numberHeight + captionHeight;
    final height = [
      40.0,
      content + 2 * inset,
      if (less != null) less.size.height + 2 * inset,
    ].reduce(math.max);
    _box = Size(width, height);
    final top = (height - content) / 2;
    final middle = inset + lessRoom + room / 2;
    _drawn = Matrix4.identity()
      ..translateByDouble(middle, top + numberHeight / 2, 0, 1)
      ..scaleByDouble(_scale, _scale, 1, 1)
      ..translateByDouble(-field.size.width / 2, -field.size.height / 2, 0, 1);
    final captionTop = top + numberHeight;
    if (opened != null) {
      (opened.parentData! as BoxParentData).offset = Offset(
        middle - opened.size.width / 2,
        captionTop,
      );
    }
    _captionRoom = Rect.fromLTWH(0, captionTop, width, captionHeight);
    // Each one comes out from behind the number.
    if (less != null) {
      final at = (height - less.size.height) / 2;
      (less.parentData! as BoxParentData).offset = Offset(
        inset + lessRoom - less.size.width,
        at,
      );
      _rooms[SetNumberSlot.less] = Rect.fromLTWH(
        inset,
        at,
        lessRoom,
        less.size.height,
      );
    }
    if (more != null) {
      final at = (height - more.size.height) / 2;
      final left = width - inset - moreRoom;
      (more.parentData! as BoxParentData).offset = Offset(left, at);
      _rooms[SetNumberSlot.more] = Rect.fromLTWH(
        left,
        at,
        moreRoom,
        more.size.height,
      );
    }
    final error = laidOut(
      SetNumberSlot.error,
      BoxConstraints.tightFor(width: width),
    );
    if (error != null) {
      (error.parentData! as BoxParentData).offset = Offset(0, height);
    }
    size = Size(width, height + (error?.size.height ?? 0));
  }

  Rect _captionRoom = Rect.zero;

  /// Where a tap reaches the button in [slot]: from the box's edges to a
  /// finger's width in, over the number's side. It is drawn smaller than that,
  /// or two pairs would not fit on a narrow phone.
  Rect _tapZoneOf(SetNumberSlot slot) {
    final room = _rooms[slot]!;
    final width = math.max(StepButton.minTapSize, room.right - room.left);
    return Rect.fromLTWH(
      slot == SetNumberSlot.less ? 0 : _box.width - width,
      0,
      width,
      _box.height,
    );
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (identical(child, _field)) {
      transform.multiply(_drawn);
    } else {
      super.applyPaintTransform(child, transform);
    }
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final slot in const [SetNumberSlot.less, SetNumberSlot.more]) {
      final child = childForSlot(slot);
      if (child == null || !_tapZoneOf(slot).contains(position)) continue;
      // Beside the button counts as on it.
      final center = child.size.center(Offset.zero);
      final hit = result.addWithRawTransform(
        transform: MatrixUtils.forceToPoint(center),
        position: center,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    if (childForSlot(SetNumberSlot.error) case final error?) {
      final hit = result.addWithPaintOffset(
        offset: _offsetOf(error),
        position: position,
        hitTest: (result, position) =>
            error.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return result.addWithPaintTransform(
      transform: _drawn,
      position: position,
      hitTest: (result, position) => _field.hitTest(result, position: position),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = motion.open;
    if (t > 0) {
      final rect = offset & _box;
      final outer = RRect.fromRectAndRadius(rect, const Radius.circular(10));
      context.canvas
        ..drawRRect(
          outer,
          Paint()..color = _background.withValues(alpha: _background.a * t),
        )
        ..drawDRRect(
          outer,
          outer.deflate(1),
          Paint()..color = _outline.withValues(alpha: _outline.a * t),
        );
    }
    if (_scale == 1) {
      final at = MatrixUtils.getAsTranslation(_drawn)!;
      _handle<TransformLayer>((SetNumberSlot.field, TransformLayer)).layer =
          null;
      context.paintChild(_field, offset + at);
    } else {
      final handle = _handle<TransformLayer>((
        SetNumberSlot.field,
        TransformLayer,
      ));
      handle.layer = context.pushTransform(
        needsCompositing,
        offset,
        _drawn,
        (context, offset) => context.paintChild(_field, offset),
        oldLayer: handle.layer,
      );
    }
    if (childForSlot(SetNumberSlot.opened) case final opened?) {
      _paintPart(
        context,
        opened,
        offset + _offsetOf(opened),
        SetNumberSlot.opened,
        opacity: t,
        clip: opened.size.height <= _captionRoom.height
            ? null
            : _captionRoom.shift(offset),
      );
    }
    for (final slot in const [SetNumberSlot.less, SetNumberSlot.more]) {
      final child = childForSlot(slot);
      if (child == null) continue;
      _paintPart(
        context,
        child,
        offset + _offsetOf(child),
        slot,
        opacity: t,
        clip: t == 1 ? null : _rooms[slot]!.shift(offset),
      );
    }
    if (childForSlot(SetNumberSlot.error) case final error?) {
      context.paintChild(error, offset + _offsetOf(error));
    }
  }
}
