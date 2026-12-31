import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/haptics.dart';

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
/// The row goes to the place its own middle is nearest to, wherever on it the
/// finger is.
class ReorderList extends StatefulWidget {
  const ReorderList({
    super.key,
    required this.onReorderItem,
    required this.children,
    this.footer,
    this.bottomCover = 0,
    this.topRoom = 0,
    this.cardRoom,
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

  /// The room the row at an index keeps around its card, which is not lifted
  /// with it. What stands in the room over the card (a superset's name) is.
  /// Without it, the card is the whole row.
  final EdgeInsets Function(int index)? cardRoom;

  /// The list whose row lands: its [onReorderItem] is still to come.
  static _ReorderListState? _landing;

  /// Puts a row that lands in its place at once, for what reads the rows now
  /// (Save).
  static void settle() => _landing?._land(0);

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

  /// Flutter's list, which draws the rows.
  SliverReorderableListState? _rowsList;

  /// The row in the hand, as the list tracks it.
  Drag? _drag;
  int _from = 0;
  EdgeInsets _room = EdgeInsets.zero;

  /// The index the row would get, let go now.
  int _place = 0;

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

  /// The top of the row in the hand on the screen: when it was lifted, now,
  /// and where Flutter's list was last told it is (see [_makeRoom]).
  double _topAtLift = 0;
  final _top = ValueNotifier<double>(0);
  double _toldTop = 0;

  ScrollPosition? get _page =>
      Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void dispose() {
    _top.dispose();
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
    _topAtLift = _toldTop = _top.value = _rows()?[_from].top ?? 0;
  }

  void _update(DragUpdateDetails details) {
    _move(details.globalPosition);
    _top.value = _topAtLift + _finger.dy - _liftedAt.dy;
    _steer();
  }

  /// The rows on the screen, without the room made for the one in the hand.
  List<({double top, double height})>? _rows() {
    RenderSliverMultiBoxAdaptor? list;
    void find(RenderObject node) {
      if (list != null) return;
      node is RenderSliverMultiBoxAdaptor
          ? list = node
          : node.visitChildren(find);
    }

    context.findRenderObject()?.visitChildren(find);
    final rows = <({double top, double height})>[];
    var child = list?.firstChild;
    while (child != null && rows.length < widget.children.length) {
      rows.add((
        top: child.localToGlobal(Offset.zero).dy,
        height: child.size.height,
      ));
      child = list!.childAfter(child);
    }
    return rows.length == widget.children.length ? rows : null;
  }

  /// The top of the room for the row in the hand at [place].
  double _roomAt(List<({double top, double height})> rows, int place) =>
      place > _from
      ? rows[place].top + rows[place].height - rows[_from].height
      : rows[place].top;

  /// The row above or below the room at [place].
  int _above(int place) => place > _from ? place : place - 1;
  int _below(int place) => place < _from ? place : place + 1;

  /// Works out where the row in the hand goes: past each row it covers more
  /// than half of, which is where the next place becomes the nearest.
  void _steer() {
    final rows = _rows();
    if (rows == null) return;
    var place = _place;
    while (true) {
      final moved = _top.value - _roomAt(rows, place);
      final next = moved > 0 ? _below(place) : _above(place);
      if (next < 0 || next >= rows.length) break;
      if (moved.abs() <= rows[next].height / 2) break;
      place += moved > 0 ? 1 : -1;
    }
    _makeRoom(rows, place);
  }

  /// Has Flutter's list make room at [place]. It goes by where the row in the
  /// hand starts and ends, and takes the first row either one matches, in no
  /// fixed order: with rows of different heights that can be a wrong one. So
  /// it is told of one step at a time, each where only one row matches.
  void _makeRoom(List<({double top, double height})> rows, int place) {
    final height = rows[_from].height;
    while (_place < place) {
      final room = _roomAt(rows, _place);
      final next = rows[_below(_place)].height;
      if (next < height * 2) {
        // Ends in the lower half of the next row, starts in its own room.
        _tell(room + (next / 2 + math.min(next, height)) / 2);
        _place++;
      } else {
        // It would start in that tall row too: past every row, then back up.
        _tell(rows.last.top + rows.last.height + height);
        _place = rows.length - 1;
      }
    }
    while (_place > place) {
      // Starts in the upper half of the row above, and ends no lower than its
      // own room.
      _tell(_roomAt(rows, _place) - rows[_above(_place)].height * 0.75);
      _place--;
    }
  }

  void _tell(double top) {
    _drag?.update(
      DragUpdateDetails(
        globalPosition: _finger,
        delta: Offset(0, top - _toldTop),
      ),
    );
    _toldTop = top;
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
    _steer();
  }

  void _drop(DragEndDetails details) {
    Haptics.drop();
    _stop();
    _refresh();
    final page = _page;
    _landingFrom = page?.pixels;
    ReorderList._landing = this;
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

  /// Puts the row that lands in its place at once, and says where that leaves
  /// the row at [index].
  int _land(int index) {
    final (from, to) = (_from, _place);
    if (_landingFrom == null || from == to) return index;
    widget.onReorderItem(from, to);
    _rowsList?.cancelReorder();
    if (index == from) return to;
    if (from < index && index <= to) return index - 1;
    if (to <= index && index < from) return index + 1;
    return index;
  }

  /// The place the row lands in, on the screen.
  ({double top, double bottom})? _slot() {
    final rows = _rows();
    if (rows == null) return null;
    final top = _roomAt(rows, _place);
    return (top: top, bottom: top + rows[_from].height);
  }

  /// The list let go of the row: landed, or the drag was called off.
  void _release() {
    if (ReorderList._landing == this) ReorderList._landing = null;
    _stop();
    _drag = null;
    _stale = false;
    _landingFrom = null;
  }

  /// The row in the hand. Flutter lands it on the place its slot had when it
  /// was let go, so it takes along what the page scrolls while it lands.
  Widget _proxy(Widget child, int index, Animation<double> animation) =>
      AnimatedBuilder(
        animation: Listenable.merge([animation, _top]),
        builder: (_, child) {
          final from = _landingFrom;
          final scrolled = from == null || !mounted
              ? 0.0
              : (_page?.pixels ?? from) - from;
          final held = Curves.easeOut.transform(animation.value);
          // Under the finger, wherever Flutter's list was told it is.
          final steered = _top.value - _toldTop;
          return Transform.translate(
            offset: Offset(
              0,
              -scrolled * (1 - held) + steered * (from == null ? 1 : held),
            ),
            child: Stack(
              fit: StackFit.passthrough,
              children: <Widget>[
                // The fill and the shadow, under what stands over the card.
                Positioned.fill(
                  child: Padding(
                    padding: _room,
                    child: Material(
                      color: context.theme.colors.background,
                      borderRadius: _LiftedCard.corners,
                      elevation:
                          6 * Curves.easeInOut.transform(animation.value),
                    ),
                  ),
                ),
                child!,
              ],
            ),
          );
        },
        // Rows paint square backgrounds, unseen on the page behind them.
        child: ClipPath(
          clipper: _LiftedCard(_room),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      );

  @override
  Widget build(BuildContext context) => ReorderableListView(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.only(top: widget.topRoom),
    buildDefaultDragHandles: false,
    proxyDecorator: _proxy,
    onReorderStart: (index) {
      _from = _place = index;
      _room = widget.cardRoom?.call(index) ?? EdgeInsets.zero;
      Haptics.grab();
    },
    onReorderItem: widget.onReorderItem,
    footer: widget.footer,
    children: widget.children,
  );
}

/// A lifted row's rounded card, and the room over it.
class _LiftedCard extends CustomClipper<Path> {
  const _LiftedCard(this.room);

  final EdgeInsets room;

  static const corners = BorderRadius.all(Radius.circular(12));

  @override
  Path getClip(Size size) => Path()
    ..addRect(Rect.fromLTWH(0, 0, size.width, room.top))
    ..addRRect(corners.toRRect(room.deflateRect(Offset.zero & size)));

  @override
  bool shouldReclip(_LiftedCard oldClipper) => oldClipper.room != room;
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

  /// The row's place when the finger went down on it.
  int get index;

  @override
  set onStart(GestureMultiDragStartCallback? start) {
    final list = this.list;
    super.onStart = start == null || list == null
        ? start
        : (position) {
            // Another row left meanwhile, and this was the last place.
            if (index >= list.widget.children.length) return null;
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
  _GripRecognizer(this.list, this.index, {super.debugOwner});

  @override
  final _ReorderListState? list;

  @override
  final int index;
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer
    with _DrivesPage {
  _HoldRecognizer(this.list, this.index, {super.delay, super.debugOwner});

  @override
  final _ReorderListState? list;

  @override
  final int index;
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

  /// Flutter's list calls its drag off for a touch on another row, also one let
  /// go that has not landed: that row would be back where it came from.
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: !enabled
        ? null
        : (event) {
            // One row in the hand at a time.
            if (list?._drag != null) return;
            final rows = SliverReorderableList.maybeOf(context);
            list?._rowsList = rows;
            final index = list?._land(this.index) ?? this.index;
            rows?.startItemDragReorder(
              index: index,
              event: event,
              recognizer: _recognizer(index)
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
            );
          },
    child: child,
  );

  MultiDragGestureRecognizer _recognizer(int index) => switch (delay) {
    null => _GripRecognizer(list, index, debugOwner: this),
    final delay => _HoldRecognizer(list, index, delay: delay, debugOwner: this),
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
        child: AppIcon(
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
