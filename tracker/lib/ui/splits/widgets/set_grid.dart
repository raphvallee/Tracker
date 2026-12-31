import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';

/// An exercise's planned sets as equal tiles in even columns that fill the
/// width, then a tile that adds one. A tap on a set edits it. A hold lifts
/// it off the grid: the add tile turns into a bin for as long as it is held,
/// and letting go there deletes the set, anywhere else moves it to that
/// place. The last set cannot be lifted: an exercise keeps at least one.
class SetGrid extends StatefulWidget {
  const SetGrid({
    super.key,
    required this.sets,
    required this.changed,
    required this.onSet,
    required this.onAdd,
    required this.onRemove,
    required this.onMove,
    this.timed = false,
  });

  final List<SetTarget> sets;

  /// Whether a set differs from the saved one.
  final bool Function(int set) changed;
  final void Function(int set) onSet;
  final VoidCallback onAdd;
  final void Function(int set) onRemove;

  /// `to` is the set's place once it has left `from`.
  final void Function(int from, int to) onMove;

  /// The exercise is held for a time: each target is seconds.
  final bool timed;

  /// From the exercise block's padding to its menu icon's right edge.
  static const endInset = 16.0;

  /// A tile's height: it grows with the text, as far as a row's does.
  static double tileHeightOf(BuildContext context) =>
      rowTextScalerOf(context).scale(42);

  static const _gap = 6.0;

  @override
  State<SetGrid> createState() => _SetGridState();
}

class _SetGridState extends State<SetGrid> with TickerProviderStateMixin {
  /// Shorter than [HoldToReorder.delay], the hold that lifts the exercise.
  static const _hold = Duration(milliseconds: 300);

  /// How far above or below the grid the held set stays where it was.
  static const _leave = 48.0;

  /// What the page may dock over its bottom edge (the save bar).
  static const _dock = 84.0;

  /// A name per tile, so tiles slide to their new places.
  final List<int> _ids = [];
  int _nextId = 0;

  /// The grid has been on screen: tiles from now on fade in.
  bool _shown = false;

  int _columns = 1;
  double _tileHeight = 42;
  double _minTile = 48;
  late double _tileWidth = _minTile;

  /// The set off the grid, from its lift until it has landed.
  int? _held;
  SetTarget _heldSet = const SetTarget(1);
  bool _heldChanged = false;

  /// Held by a finger, not landing.
  bool _dragging = false;
  bool _overBin = false;

  /// Landing in the bin, not on the grid.
  bool _binned = false;

  /// Where the held set would land.
  int _to = 0;

  /// The finger on the screen, and inside the tile. The tile in the hand
  /// alone follows it: the grid builds when a set changes places.
  final _finger = ValueNotifier<Offset>(Offset.zero);
  Offset _grip = Offset.zero;

  /// Where the finger lifted the set, on the screen, until it has moved away
  /// from there: the page may scroll under a finger that keeps still
  /// ([_showBin]), and that moves no set.
  Offset? _liftedAt;

  /// Where the held set lands, on the screen.
  Offset _landing = Offset.zero;

  final _overlay = OverlayPortalController();

  /// The tiles as last built.
  final _kept = KeptParts();

  /// 0 on the grid, 1 up in the hand.
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: Motion.press,
  );

  /// 1 over the bin: the tile shrinks and tips into it.
  late final AnimationController _tip = AnimationController(
    vsync: this,
    duration: Motion.press,
  );

  /// From where it was let go to where it lands.
  late final AnimationController _land = AnimationController(
    vsync: this,
    duration: Motion.state,
  );

  @override
  void initState() {
    super.initState();
    _land.addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(_letGo);
    });
    _syncIds();
    WidgetsBinding.instance.addPostFrameCallback((_) => _shown = true);
  }

  @override
  void didUpdateWidget(covariant SetGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sets added, or removed elsewhere (the set's sheet, an undo): the grid
    // grows or shrinks at its end. What was dropped here is already in
    // [_ids].
    if (_ids.length == widget.sets.length) return;
    if (_held != null) _letGo();
    _syncIds();
  }

  void _syncIds() {
    while (_ids.length < widget.sets.length) {
      _ids.add(_nextId++);
    }
    _ids.length = widget.sets.length;
  }

  @override
  void dispose() {
    _lift.dispose();
    _tip.dispose();
    _land.dispose();
    _finger.dispose();
    super.dispose();
  }

  RenderBox get _box => context.findRenderObject()! as RenderBox;

  Offset _placeOf(int index) => Offset(
    (index % _columns) * (_tileWidth + SetGrid._gap),
    (index ~/ _columns) * (_tileHeight + SetGrid._gap),
  );

  void _run(AnimationController controller, {required bool forward}) {
    if (Motion.reduced(context)) {
      controller.value = forward ? 1 : 0;
    } else {
      forward ? controller.forward() : controller.reverse();
    }
  }

  void _start(int id, LongPressStartDetails details) {
    // One set at a time: a second finger waits.
    if (_held != null) return;
    final index = _ids.indexOf(id);
    Haptics.grab();
    setState(() {
      _held = id;
      _heldSet = widget.sets[index];
      _heldChanged = widget.changed(index);
      _dragging = true;
      _overBin = false;
      _binned = false;
      _to = index;
      _finger.value = details.globalPosition;
      _liftedAt = details.globalPosition;
      _grip = _box.globalToLocal(details.globalPosition) - _placeOf(index);
    });
    _land.value = 0;
    _tip.value = 0;
    _lift.value = 0;
    _run(_lift, forward: true);
    _overlay.show();
    _showBin();
  }

  /// Scrolls the page so the bin is in view, when the set was lifted at the
  /// bottom of the screen.
  void _showBin() {
    // The page's own scroll view: the list of exercises inside it does not
    // scroll.
    ScrollableState? page;
    context.visitAncestorElements((element) {
      if (element is! StatefulElement) return true;
      final state = element.state;
      if (state is! ScrollableState) return true;
      if (!state.position.physics.shouldAcceptUserOffset(state.position)) {
        return true;
      }
      page = state;
      return false;
    });
    final position = page?.position;
    final view = page?.context.findRenderObject();
    if (position == null || view is! RenderBox) return;
    final bottom = _box
        .localToGlobal(_placeOf(_ids.length) + Offset(0, _tileHeight))
        .dy;
    final edge = view.localToGlobal(Offset(0, view.size.height)).dy - _dock;
    final target = math.min(
      position.pixels + bottom - edge,
      position.maxScrollExtent,
    );
    if (target <= position.pixels) return;
    if (Motion.reduced(context)) {
      position.jumpTo(target);
    } else {
      position.animateTo(target, duration: Motion.state, curve: Motion.enter);
    }
  }

  void _move(int id, LongPressMoveUpdateDetails details) {
    if (_held != id || !_dragging) return;
    _finger.value = details.globalPosition;
    if (_liftedAt case final start?) {
      if ((details.globalPosition - start).distance < kTouchSlop) return;
      _liftedAt = null;
    }
    // The middle of the tile, wherever on it the finger is.
    final at =
        _box.globalToLocal(details.globalPosition) -
        _grip +
        Offset(_tileWidth / 2, _tileHeight / 2);
    final bin = _placeOf(_ids.length);
    final overBin = Rect.fromLTRB(
      bin.dx - SetGrid._gap / 2,
      bin.dy - SetGrid._gap / 2,
      bin.dx + _tileWidth + 16,
      bin.dy + _tileHeight + 24,
    ).contains(at);
    final to = overBin ? _to : _placeUnder(at, from: _ids.indexOf(id));
    if (overBin && !_overBin) {
      Haptics.grab();
    } else if (to != _to) {
      Haptics.tick();
    }
    if (overBin == _overBin && to == _to) return;
    if (overBin != _overBin) _run(_tip, forward: overBin);
    setState(() {
      _overBin = overBin;
      _to = to;
    });
  }

  /// The place among the sets under [at], or [from] well away from the grid.
  int _placeUnder(Offset at, {required int from}) {
    final height = _placeOf(_ids.length).dy + _tileHeight;
    if (at.dy < -_leave || at.dy > height + _leave) return from;
    final row = math.max(0, (at.dy / (_tileHeight + SetGrid._gap)).floor());
    final column = (at.dx / (_tileWidth + SetGrid._gap)).floor().clamp(
      0,
      _columns - 1,
    );
    return math.min(row * _columns + column, _ids.length - 1);
  }

  void _end(int id, {bool cancelled = false}) {
    if (_held != id || !_dragging) return;
    final from = _ids.indexOf(id);
    if (!cancelled) Haptics.drop();
    final delete = _overBin && !cancelled;
    final to = cancelled ? from : _to;
    setState(() {
      _dragging = false;
      _overBin = false;
      _binned = delete;
      _landing = _box.localToGlobal(_placeOf(delete ? _ids.length : to));
      _ids.removeAt(from);
      if (!delete) _ids.insert(to, id);
    });
    if (delete) {
      widget.onRemove(from);
    } else if (to != from) {
      widget.onMove(from, to);
    }
    _run(_land, forward: true);
  }

  void _letGo() {
    _held = null;
    _dragging = false;
    _overBin = false;
    // After the frame that shows the set on the grid again, and never while
    // the page builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _held == null && _overlay.isShowing) _overlay.hide();
    });
  }

  /// Where the tile at [index] stands while the held one is over another
  /// place.
  int _standsAt(int index) {
    if (!_dragging) return index;
    final from = _ids.indexOf(_held!);
    if (index == from) return _to;
    final without = index > from ? index - 1 : index;
    return without >= _to ? without + 1 : without;
  }

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.state);
    final colors = context.theme.colors;
    // Large text gets fewer, larger tiles, not smaller figures.
    _tileHeight = SetGrid.tileHeightOf(context);
    _minTile = rowTextScalerOf(context).scale(48);
    return LayoutBuilder(
      builder: (context, constraints) {
        _columns = math.max(
          1,
          ((constraints.maxWidth + SetGrid._gap) / (_minTile + SetGrid._gap))
              .floor(),
        );
        _tileWidth =
            (constraints.maxWidth - SetGrid._gap * (_columns - 1)) / _columns;

        Widget place(Key key, int index, Widget child) {
          final at = _placeOf(index);
          return AnimatedPositioned(
            key: key,
            duration: duration,
            curve: Motion.enter,
            left: at.dx,
            top: at.dy,
            width: _tileWidth,
            height: _tileHeight,
            child: child,
          );
        }

        return OverlayPortal(
          controller: _overlay,
          overlayChildBuilder: _heldTile,
          child: AnimatedContainer(
            duration: duration,
            curve: Motion.enter,
            height: _placeOf(_ids.length).dy + _tileHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                for (final (index, id) in _ids.indexed)
                  place(
                    ValueKey(id),
                    _standsAt(index),
                    _kept.part(id, [
                      index,
                      id == _held,
                      widget.sets[index],
                      widget.sets.length,
                      widget.changed(index),
                      widget.timed,
                      colors,
                    ], () => _tile(index, id)),
                  ),
                place(
                  const ValueKey('end'),
                  _ids.length,
                  _EndTile(
                    bin: _dragging,
                    over: _overBin,
                    onPress: widget.onAdd,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tile(int index, int id) {
    final held = id == _held;
    final movable = widget.sets.length > 1;
    final last = widget.sets.length - 1;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _shown ? 0 : 1, end: 1),
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      builder: (_, shown, child) => Opacity(opacity: shown, child: child),
      // A finger on a set is the set's: it never swipes the exercise.
      child: KeepsSwipes(
        child: Semantics(
          customSemanticsActions: movable
              ? {
                  const CustomSemanticsAction(label: 'Delete'): () =>
                      widget.onRemove(index),
                  if (index > 0)
                    const CustomSemanticsAction(label: 'Move earlier'): () =>
                        widget.onMove(index, index - 1),
                  if (index < last)
                    const CustomSemanticsAction(label: 'Move later'): () =>
                        widget.onMove(index, index + 1),
                }
              : null,
          child: RawGestureDetector(
            gestures: {
              if (movable)
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      LongPressGestureRecognizer
                    >(
                      () => LongPressGestureRecognizer(duration: _hold),
                      (recognizer) => recognizer
                        ..onLongPressStart = ((details) => _start(id, details))
                        ..onLongPressMoveUpdate = ((details) =>
                            _move(id, details))
                        ..onLongPressEnd = ((_) => _end(id))
                        ..onLongPressCancel = (() => _end(id, cancelled: true)),
                    ),
            },
            child: DecoratedBox(
              // Held, the place it would land in.
              decoration: BoxDecoration(
                color: held
                    ? context.theme.colors.tint(context.theme.colors.muted, 0.5)
                    : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Opacity(
                opacity: held ? 0 : 1,
                child: _SetTile(
                  target: widget.sets[index],
                  name: setNameAt(widget.sets, index),
                  timed: widget.timed,
                  changed: widget.changed(index),
                  onPress: () => widget.onSet(index),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The held set, over everything on the page.
  Widget _heldTile(BuildContext context) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final colors = context.theme.colors;
    final landing = overlay.globalToLocal(_landing);
    return Positioned(
      left: 0,
      top: 0,
      width: _tileWidth,
      height: _tileHeight,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: Listenable.merge([_finger, _lift, _tip, _land]),
            builder: (context, child) {
              final hand = overlay.globalToLocal(_finger.value - _grip);
              final landed = Motion.enter.transform(_land.value);
              final up = Motion.enter.transform(_lift.value) * (1 - landed);
              final tip = Motion.enter.transform(_tip.value);
              final inBin = _binned ? tip : tip * (1 - landed);
              final scale = _binned
                  ? 0.8 * (1 - landed)
                  : 1 + 0.08 * up - 0.28 * inBin;
              return Transform.translate(
                offset: Offset.lerp(hand, landing, landed)!,
                child: Opacity(
                  opacity: _binned ? 1 - landed : 1,
                  child: Transform.rotate(
                    angle: -0.14 * inBin,
                    child: Transform.scale(
                      scale: scale,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Color.fromRGBO(0, 0, 0, 0.28 * up),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: colors.foreground.withValues(alpha: up),
                              width: 1.5,
                            ),
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
            child: _SetTile(
              target: _heldSet,
              timed: widget.timed,
              changed: _heldChanged,
            ),
          ),
        ),
      ),
    );
  }
}

/// One planned set: its reps over "reps" or "warmup", with a clipboard
/// beside that when it has instructions.
class _SetTile extends StatelessWidget {
  const _SetTile({
    required this.target,
    this.name = '',
    required this.changed,
    this.timed = false,
    this.onPress,
  });

  final SetTarget target;

  /// "set 2", or "warm-up" (see [setNameAt]). The held tile is drawn
  /// outside the semantics and has none.
  final String name;

  /// [target] is seconds held: "0:45" over "hold".
  final bool timed;
  final bool changed;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final warmup = target.warmup;
    final quiet = changed ? accents.draftInk : theme.colors.mutedForeground;
    // A warm-up is a lighter chip with a dashed edge, in either theme; an
    // edited set's edge is amber, dashed or solid by type.
    final Widget chip = Container(
      height: SetGrid.tileHeightOf(context),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: changed
            ? accents.draftSoft
            : warmup
            ? theme.colors.tint(theme.colors.muted, 0.4)
            : theme.colors.muted,
        borderRadius: BorderRadius.circular(8),
      ),
      // Over the chip and inside its edge: an outline never changes the
      // chip's size.
      foregroundDecoration: changed && !warmup
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: accents.draft, width: 1.5),
            )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        // Large text shrinks to the tile's height.
        children: <Widget>[
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                timed ? target.timeLabel : target.label,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                  color: changed ? accents.draftInk : theme.colors.foreground,
                ),
              ),
            ),
          ),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    warmup ? 'warmup' : (timed ? 'hold' : target.unit),
                    style: theme.typography.body.xs3.copyWith(
                      height: 1.1,
                      color: quiet,
                    ),
                  ),
                  if (target.instructions.isNotEmpty) ...[
                    const SizedBox(width: 3),
                    AppIcon(FLucideIcons.clipboardList, size: 11, color: quiet),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return FTappable(
      semanticsLabel:
          '${_sentence(name)}, '
          '${target.withWarmup(false).describe(timed: timed)}'
          '${target.instructions.isEmpty ? '' : ', has instructions'}',
      onPress: onPress,
      child: warmup
          ? CustomPaint(
              foregroundPainter: DashedOutline(
                color: changed ? accents.draft : theme.colors.mutedForeground,
                width: changed ? 1.5 : 1.2,
              ),
              child: chip,
            )
          : chip,
    );
  }
}

String _sentence(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// The tile after the sets: adds one, or the bin while a set is held, red
/// all over once letting go deletes.
class _EndTile extends StatelessWidget {
  const _EndTile({
    required this.bin,
    required this.over,
    required this.onPress,
  });

  final bool bin;
  final bool over;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final red = over
        ? 1.0
        : bin
        ? 0.12
        : 0.0;
    // The tile a held set is dropped on to delete it.
    // ignore: tracker_lints/raw_destructive_style
    final binColor = colors.destructive;
    return FTappable(
      semanticsLabel: 'Add set',
      onPress: bin ? null : onPress,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        height: SetGrid.tileHeightOf(context),
        decoration: BoxDecoration(
          color: binColor.withValues(alpha: red),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: bin ? binColor : colors.border),
        ),
        child: AnimatedSwitcher(
          duration: Motion.of(context, Motion.label),
          child: AppIcon(
            bin ? FLucideIcons.trash2 : FLucideIcons.plus,
            key: ValueKey((bin, over)),
            size: 16,
            color: over
                ? colors.destructiveForeground
                : bin
                ? binColor
                : colors.mutedForeground,
          ),
        ),
      ),
    );
  }
}
