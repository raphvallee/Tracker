import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/haptics.dart';

import 'kept_parts.dart';
import 'motion.dart';

/// A column of rows reordered by a [DragGrip] or a [HoldToReorder], inside a
/// page that scrolls around it. A finger holding a row near the top or the
/// bottom of the page scrolls it, faster toward the edge, until the list's
/// first or last row is in view.
///
/// Flutter's own edge scroll only moves the list it belongs to, never the
/// page around it, and starts as soon as the row pokes past the edge, which a
/// tall row does long before the finger is there.
///
/// With [canJoin], a row can also be dropped on another one: held for a
/// moment over its middle, it marks it ([joinMark]) and [onJoin] hears about
/// the drop. Dropped anywhere else, or without the pause, it only moves.
class ReorderList extends StatefulWidget {
  const ReorderList({
    super.key,
    required this.onReorderItem,
    required this.children,
    this.footer,
    this.bottomCover = 0,
    this.topRoom = 0,
    this.canJoin,
    this.onJoin,
    this.joinMark,
    this.onLift,
  });

  /// As [ReorderableListView.onReorderItem].
  final ReorderCallback onReorderItem;

  /// The rows, each with a key.
  final List<Widget> children;
  final Widget? footer;

  /// How much of the page's bottom a bar docked over it hides.
  final double bottomCover;

  /// Room over the first row, inside what the list clips.
  final double topRoom;

  /// Whether the row at [from] can be dropped on the one at [onto].
  final bool Function(int from, int onto)? canJoin;

  /// The row at [from] was dropped on the one at [onto], its corner [at]
  /// that point of the screen. The list lets go of it at once: the new rows
  /// take it from there.
  final void Function(int from, int onto, Offset at)? onJoin;

  /// Drawn over the row at [index] while another one would be dropped on it.
  final Widget Function(int index)? joinMark;

  /// The row lifted; null once it is let go.
  final ValueChanged<int?>? onLift;

  @override
  State<ReorderList> createState() => _ReorderListState();
}

class _ReorderListState extends State<ReorderList>
    with SingleTickerProviderStateMixin {
  /// How far from an edge of the page the finger scrolls it.
  static const _zone = 72.0;

  /// Pixels a second, at the start of the zone and at the edge.
  static const _minSpeed = 50.0;
  static const _maxSpeed = 900.0;

  /// The page stops this far past the list's first and last row.
  static const _rest = 16.0;

  /// The room a row keeps from the page's edges where it lands.
  static const _landingGap = 12.0;

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  /// The row in the hand, as the list tracks it.
  Drag? _drag;
  int _from = 0;

  /// Where the list puts the row, counted with the row still in its old
  /// place.
  int _insertAt = 0;

  Offset _finger = Offset.zero;
  Offset _liftedAt = Offset.zero;

  /// A row lifted inside a zone waits for the finger to move toward the edge,
  /// or out of the zone, before the page scrolls.
  bool _armed = false;

  double _velocity = 0;

  /// The page scrolled since the list last worked out where the row goes.
  bool _stale = false;

  /// Where the page was scrolled to when the row was let go, while it lands.
  double? _landingFrom;

  /// How far from another row's middle, as a share of its height, the middle
  /// of the row in the hand joins it.
  static const _joinShare = 0.3;

  /// How long it stays there first, so a row on its way past joins nothing.
  static const _joinDelay = Duration(milliseconds: 150);

  /// The row in the hand can join another one. Flutter's list moves a row
  /// aside as soon as the one in the hand reaches its middle, where it would
  /// be dropped on it, so this list then decides where the row goes and only
  /// tells Flutter's (see [_steer]).
  bool _steers = false;

  /// The top of the row in the hand on the screen: when it was lifted, and
  /// where Flutter's list believes it is.
  double _topAtLift = 0;
  double _toldTop = 0;

  /// The row the one in the hand is over, and the one it would join.
  int? _over;
  Timer? _joinTimer;
  final _joining = ValueNotifier<int?>(null);

  double get _top => _topAtLift + _finger.dy - _liftedAt.dy;

  ScrollPosition? get _page =>
      Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void dispose() {
    _joinTimer?.cancel();
    _joining.dispose();
    _ticker.dispose();
    super.dispose();
  }

  /// The part of the page nothing covers, on the screen: under a pinned title
  /// bar, above a docked bar and the keyboard.
  ({double top, double bottom})? _visible() {
    final page = Scrollable.maybeOf(
      context,
      axis: Axis.vertical,
    )?.context.findRenderObject();
    if (page is! RenderBox || !page.hasSize) return null;
    final origin = page.localToGlobal(Offset.zero).dy;
    var child = context.findRenderObject()!;
    var parent = child.parent;
    while (parent != null && parent is! RenderAbstractViewport) {
      child = parent;
      parent = parent.parent;
    }
    var pinned = 0.0;
    if (parent is RenderViewport && child is RenderSliver) {
      var before = parent.childBefore(child);
      while (before != null) {
        pinned += before.geometry?.maxScrollObstructionExtent ?? 0;
        before = parent.childBefore(before);
      }
    }
    final view = View.of(context);
    final keyboardTop =
        (view.physicalSize.height - view.viewInsets.bottom) /
        view.devicePixelRatio;
    return (
      top: origin + pinned,
      bottom: math.min(
        origin + page.size.height - widget.bottomCover,
        keyboardTop,
      ),
    );
  }

  void _lift(Drag drag, Offset finger) {
    _drag = drag;
    _finger = _liftedAt = finger;
    _velocity = 0;
    _stale = false;
    _landingFrom = null;
    final visible = _visible();
    _armed =
        visible != null &&
        finger.dy >= visible.top + _zone &&
        finger.dy <= visible.bottom - _zone;
    final canJoin = widget.canJoin;
    _steers =
        canJoin != null &&
        [
          for (var i = 0; i < widget.children.length; i++)
            i != _from && canJoin(_from, i),
        ].contains(true);
    _topAtLift = _toldTop = _rowAt(_from)?.localToGlobal(Offset.zero).dy ?? 0;
  }

  void _update(DragUpdateDetails details) {
    if (_steers) {
      _move(details.globalPosition);
      _steer();
    } else {
      _drag?.update(details);
      _move(details.globalPosition);
    }
  }

  /// Works out what the row in the hand is over and where it goes, by its
  /// middle, and has Flutter's list make room there.
  void _steer({bool dropping = false}) {
    final rows = [
      for (var i = 0; i < widget.children.length; i++)
        if (_rowAt(i) case final row?)
          (top: row.localToGlobal(Offset.zero).dy, height: row.size.height),
    ];
    if (rows.length != widget.children.length) return;
    final middle = _top + rows[_from].height / 2;
    var to = _from;
    int? over;
    for (final (i, row) in rows.indexed) {
      if (i == _from) continue;
      final zone = !dropping && widget.canJoin!(_from, i)
          ? row.height * _joinShare
          : 0.0;
      final past = middle - (row.top + row.height / 2);
      if (past.abs() < zone) over = i;
      if (i > _from && past > zone) to = i + 1;
      if (i < _from && past < -zone) to = math.min(to, i);
    }
    if (!dropping) _hover(over);
    if (to != _insertAt) {
      _tell(rows, to);
      _insertAt = to;
    }
    _tell(rows, to);
  }

  /// Puts the row in the hand, for Flutter's list, right at the start of the
  /// one that follows place [to]: that is where it makes room, whatever the
  /// rows' heights, and where it leaves it.
  void _tell(List<({double top, double height})> rows, int to) {
    double top(int i) =>
        rows[i].top +
        (i >= _insertAt && i < _from
            ? rows[_from].height
            : i > _from && i < _insertAt
            ? -rows[_from].height
            : 0);
    final next = to == _from ? _from + 1 : to;
    final last = _from == rows.length - 1 ? _from - 1 : rows.length - 1;
    final told =
        0.1 + (next < rows.length ? top(next) : top(last) + rows[last].height);
    _drag?.update(
      DragUpdateDetails(
        globalPosition: _finger,
        delta: Offset(0, told - _toldTop),
      ),
    );
    _toldTop = told;
  }

  void _hover(int? over) {
    if (over == _over) return;
    _over = over;
    _joinTimer?.cancel();
    _joinTimer = null;
    _joining.value = null;
    if (over == null) return;
    _joinTimer = Timer(_joinDelay, () {
      Haptics.tick();
      _joining.value = over;
    });
  }

  void _move(Offset finger) {
    _finger = finger;
    final visible = _visible();
    if (visible == null) return;
    if (!_armed) {
      final top = visible.top + _zone;
      final bottom = visible.bottom - _zone;
      final moved = finger.dy - _liftedAt.dy;
      _armed =
          finger.dy >= top && finger.dy <= bottom ||
          _liftedAt.dy < top && moved < -kTouchSlop / 2 ||
          _liftedAt.dy > bottom && moved > kTouchSlop / 2;
    }
    if (!_ticker.isActive && _pull(visible) != null) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  /// The speed the finger asks for and how far the page may still go that
  /// way, or null where it does not scroll.
  ({double velocity, double room})? _pull(
    ({double top, double bottom}) visible,
  ) {
    final page = _page;
    final list = context.findRenderObject();
    if (!_armed || page == null || list is! RenderBox) return null;
    double speed(double depth) => lerpDouble(
      _minSpeed,
      _maxSpeed,
      math.pow((depth / _zone).clamp(0, 1), 1.6).toDouble(),
    )!;
    final up = visible.top + _zone - _finger.dy;
    final down = _finger.dy - (visible.bottom - _zone);
    final top = list.localToGlobal(Offset.zero).dy;
    if (up > 0) {
      final room = math.min(
        visible.top + _rest - top,
        page.pixels - page.minScrollExtent,
      );
      return room > 0 ? (velocity: -speed(up), room: room) : null;
    }
    if (down > 0) {
      final room = math.min(
        top + list.size.height + _rest - visible.bottom,
        page.maxScrollExtent - page.pixels,
      );
      return room > 0 ? (velocity: speed(down), room: room) : null;
    }
    return null;
  }

  void _tick(Duration elapsed) {
    final seconds = math.min(
      (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond,
      0.032,
    );
    _lastTick = elapsed;
    _refresh();
    final page = _page;
    final visible = _visible();
    if (page == null || visible == null) return _stop();
    final pull = _pull(visible);
    // Eases toward the speed asked for, and off it once the finger leaves.
    _velocity +=
        ((pull?.velocity ?? 0) - _velocity) * (1 - math.exp(-seconds / 0.09));
    var target = page.pixels + _velocity * seconds;
    if (pull != null) {
      // Slows down ahead of the list's end, and stops there.
      final brake = pull.room * 9 + 12;
      _velocity = _velocity.clamp(-brake, brake);
      final step = _velocity * seconds;
      target = page.pixels + step.clamp(-pull.room, pull.room);
    } else if (_velocity.abs() < 4 || !_mayCoast(visible)) {
      return _stop();
    }
    target = target.clamp(page.minScrollExtent, page.maxScrollExtent);
    if (target == page.pixels) return;
    page.jumpTo(target);
    _stale = true;
  }

  /// Whether the list still has rows out of view the way the page is moving,
  /// so easing off does not run past its end.
  bool _mayCoast(({double top, double bottom}) visible) {
    final list = context.findRenderObject()! as RenderBox;
    final top = list.localToGlobal(Offset.zero).dy;
    return _velocity < 0
        ? top < visible.top + _rest
        : top + list.size.height > visible.bottom - _rest;
  }

  void _stop() {
    _velocity = 0;
    if (_ticker.isActive) _ticker.stop();
  }

  /// The rows moved under a finger that may keep still: has the list work out
  /// again where the row goes.
  void _refresh() {
    if (!_stale) return;
    _stale = false;
    if (_steers) return _steer();
    _drag?.update(DragUpdateDetails(globalPosition: _finger));
  }

  void _drop(DragEndDetails details) {
    Haptics.drop();
    _stop();
    _refresh();
    if (_steers) {
      if (_joining.value case final onto?) return _join(onto);
      _steer(dropping: true);
    }
    final page = _page;
    _landingFrom = page?.pixels;
    _drag?.end(details);
    _drag = null;
    final visible = _visible();
    final slot = _slot();
    if (page == null || visible == null || slot == null) return;
    // Let go with its place half under a bar: the page brings it clear while
    // the row lands.
    final above = slot.top - _landingGap - visible.top;
    final below = slot.bottom + _landingGap - visible.bottom;
    final by = above < 0 ? above : math.min(math.max(below, 0), above);
    final target = (page.pixels + by).clamp(
      page.minScrollExtent,
      page.maxScrollExtent,
    );
    if (target == page.pixels) return;
    if (Motion.reduced(context)) {
      page.jumpTo(target);
    } else {
      page.animateTo(target, duration: Motion.state, curve: Motion.enter);
    }
  }

  /// Drops the row in the hand on the one at [onto].
  void _join(int onto) {
    final from = _from;
    final left = _rowAt(from)?.localToGlobal(Offset.zero).dx ?? 0;
    final at = Offset(left, _top);
    _drag?.cancel();
    widget.onJoin?.call(from, onto, at);
  }

  /// The row at [index], where it is without the room made for the one in
  /// the hand.
  RenderBox? _rowAt(int index) {
    RenderSliverMultiBoxAdaptor? rows;
    void find(RenderObject node) {
      if (rows != null) return;
      node is RenderSliverMultiBoxAdaptor
          ? rows = node
          : node.visitChildren(find);
    }

    context.findRenderObject()?.visitChildren(find);
    var child = rows?.firstChild;
    while (child != null && rows!.indexOf(child) != index) {
      child = rows!.childAfter(child);
    }
    return child;
  }

  /// The place the row lands in, on the screen.
  ({double top, double bottom})? _slot() {
    final row = _rowAt(_from);
    final over = _rowAt(_insertAt > _from ? _insertAt - 1 : _insertAt);
    if (row == null || over == null) return null;
    final height = row.size.height;
    final top = over.localToGlobal(Offset.zero).dy;
    // Moving down, the rows it passed close up into its old place.
    final start = _insertAt > _from ? top + over.size.height - height : top;
    return (top: start, bottom: start + height);
  }

  /// The list let go of the row: landed, or the drag was called off.
  void _release() {
    _stop();
    _drag = null;
    _stale = false;
    _landingFrom = null;
    _steers = false;
    _joinTimer?.cancel();
    _joinTimer = null;
    _over = null;
    if (!mounted) return;
    void tell() {
      if (!mounted || _drag != null) return;
      _joining.value = null;
      widget.onLift?.call(null);
    }

    // Called off by its rows changing, this is the middle of a build.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => tell());
    } else {
      tell();
    }
  }

  /// The row in the hand. Flutter lands it on the place its slot had when it
  /// was let go, so it takes along what the page scrolls while it lands.
  Widget _proxy(Widget child, int index, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        builder: (_, child) {
          final from = _landingFrom;
          final scrolled = from == null || !mounted
              ? 0.0
              : (_page?.pixels ?? from) - from;
          final held = Curves.easeOut.transform(animation.value);
          // Under the finger, wherever Flutter's list was told it is.
          final steered = _steers ? _top - _toldTop : 0.0;
          return Transform.translate(
            offset: Offset(
              0,
              -scrolled * (1 - held) + steered * (from == null ? 1 : held),
            ),
            child: Material(
              elevation: 6 * Curves.easeInOut.transform(animation.value),
              child: child,
            ),
          );
        },
        child: child,
      );

  final _marked = KeptParts();

  @override
  Widget build(BuildContext context) => ReorderableListView(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.only(top: widget.topRoom),
    buildDefaultDragHandles: false,
    proxyDecorator: _proxy,
    onReorderStart: (index) {
      _from = _insertAt = index;
      Haptics.grab();
      widget.onLift?.call(index);
    },
    onReorderEnd: (index) => _insertAt = index,
    onReorderItem: widget.onReorderItem,
    footer: widget.footer,
    children: widget.joinMark == null
        ? widget.children
        : <Widget>[
            for (final (i, child) in widget.children.indexed)
              if (widget.joinMark!(i) case final mark)
                // The rows an edit left alone are not built again.
                _marked.part(i, [
                  child,
                  mark,
                ], () => _withJoinMark(i, child, mark)),
          ],
  );

  Widget _withJoinMark(int index, Widget child, Widget mark) => Stack(
    key: ValueKey(child.key),
    clipBehavior: Clip.none,
    children: <Widget>[
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: ValueListenableBuilder<int?>(
            valueListenable: _joining,
            builder: (context, joining, mark) => AnimatedOpacity(
              opacity: joining == index ? 1 : 0,
              duration: Motion.of(context, Motion.press),
              curve: Motion.enter,
              child: mark,
            ),
            child: ExcludeSemantics(child: mark),
          ),
        ),
      ),
    ],
  );
}

/// The drag of a row, told to the list that reorders it and to the
/// [ReorderList] that scrolls the page under it.
class _RowDrag implements Drag {
  _RowDrag(this._list, this._drag);

  final _ReorderListState _list;
  final Drag _drag;

  /// The list has not called the drag off (its rows changed, its page closed)
  /// while the finger was still down.
  bool get _held => _list._drag == _drag;

  @override
  void update(DragUpdateDetails details) {
    if (_held) _list._update(details);
  }

  @override
  void end(DragEndDetails details) {
    if (_held) _list._drop(details);
  }

  @override
  void cancel() {
    if (!_held) return;
    _list._release();
    _drag.cancel();
  }
}

/// Hands the rows' drags to their [ReorderList].
mixin _DrivesPage on MultiDragGestureRecognizer {
  _ReorderListState? get list;

  @override
  set onStart(GestureMultiDragStartCallback? start) {
    final list = this.list;
    super.onStart = start == null || list == null
        ? start
        : (position) {
            final drag = start(position);
            if (drag == null) return null;
            list._lift(drag, position);
            return _RowDrag(list, drag);
          };
  }

  /// The list disposes it once the row has landed, or when it calls the drag
  /// off itself, which nothing else tells.
  @override
  void dispose() {
    list?._release();
    super.dispose();
  }
}

class _GripRecognizer extends ImmediateMultiDragGestureRecognizer
    with _DrivesPage {
  _GripRecognizer(this.list, {super.debugOwner});

  @override
  final _ReorderListState? list;
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer
    with _DrivesPage {
  _HoldRecognizer(this.list, {super.delay, super.debugOwner});

  @override
  final _ReorderListState? list;
}

class _RowDragListener extends ReorderableDragStartListener {
  const _RowDragListener({
    required super.index,
    required super.child,
    required this.list,
    this.delay,
    super.enabled,
  });

  final _ReorderListState? list;

  /// How long a hold lifts the row; null lifts it as the finger moves.
  final Duration? delay;

  @override
  MultiDragGestureRecognizer createRecognizer() => switch (delay) {
    null => _GripRecognizer(list, debugOwner: this),
    final delay => _HoldRecognizer(list, delay: delay, debugOwner: this),
  };
}

/// The grip that reorders a row of a [ReorderList]. The whole box takes the
/// touch, not the icon alone, so a thumb that lands beside the icon still
/// lifts the row.
class DragGrip extends StatelessWidget {
  const DragGrip({super.key, required this.index});

  /// The row's place in the list.
  final int index;

  /// Its width and least height: past the 44 pt Apple asks of a touch target
  /// and the 48 dp Android does.
  static const size = 48.0;

  @override
  Widget build(BuildContext context) => _RowDragListener(
    index: index,
    list: context.findAncestorStateOfType<_ReorderListState>(),
    // The listener only hears touches its child takes: the fill takes them
    // all, an icon in an empty box would leave the room around it dead.
    child: ColoredBox(
      color: Colors.transparent,
      child: SizedBox(
        width: size,
        height: size,
        child: Icon(
          FLucideIcons.gripVertical,
          size: 22,
          color: context.theme.colors.mutedForeground,
        ),
      ),
    ),
  );
}

/// Lifts a row of a [ReorderList] when it is held anywhere, sooner than the
/// 500 ms of Flutter's own listener.
class HoldToReorder extends StatelessWidget {
  const HoldToReorder({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  /// The row's place in the list.
  final int index;
  final Widget child;

  /// Whether a hold lifts it.
  final bool enabled;

  /// Longer than the hold that lifts a set of a split's day, so a hold on a
  /// set moves the set and not the exercise around it.
  static const delay = Duration(milliseconds: 350);

  @override
  Widget build(BuildContext context) => _RowDragListener(
    index: index,
    enabled: enabled,
    delay: delay,
    list: context.findAncestorStateOfType<_ReorderListState>(),
    child: child,
  );
}
