import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/exercises/widgets/exercise_list_page.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';

/// What the tab sorts the library by.
enum _View { muscle, movement, equipment, recent }

const _segments = <Segment<_View>>[
  Segment(_View.muscle, 'Muscle'),
  Segment(_View.movement, 'Movement'),
  Segment(_View.equipment, 'Equipment'),
  Segment(_View.recent, 'Recent'),
];

/// The library as tiles: a switch between muscle, movement, equipment and
/// recent, then a tile per group. Muscle and equipment tiles are broken down
/// by muscle (by muscle group for equipment), each line with how many
/// exercises it has; a movement's tile is its
/// figure, under its muscle group. A tile opens its group on a page of its
/// own; Recent lists the exercises trained, latest first.
class LibraryTiles extends StatefulWidget {
  const LibraryTiles({super.key, required this.source});

  final ValueListenable<ExerciseLibrary> source;

  @override
  State<LibraryTiles> createState() => LibraryTilesState();
}

class LibraryTilesState extends State<LibraryTiles>
    with SingleTickerProviderStateMixin {
  _View _view = _View.muscle;

  /// Whether the view shown came in with a swap, or its tab is hidden: nobody
  /// sees its first frames then, so its tiles are built over them.
  late bool _arriving = OpeningFrames.isFirst(context);

  /// Another number starts over, at the first view, with nothing moving.
  int _run = 0;

  /// How far the finger has dragged the content in logical pixels: positive
  /// to the right, whatever the reading direction. The content follows it
  /// 1:1 (`docs/internals/11_motion.md`, M14).
  late final AnimationController _dragged = AnimationController.unbounded(
    vsync: this,
  );

  /// The grouping a drag is bringing in from the side, by segment index:
  /// null at rest and while a drag settles back.
  int? _revealed;

  /// The grouping a committed drag is settling into, to move the segmented
  /// control with it; null otherwise.
  int? _animatingTo;

  /// The content's width, measured as a drag starts.
  double _dragWidth = 0;

  /// Names a settle, so a grab or a tap that overtakes it drops its ending.
  int _settleRun = 0;

  bool _halfTicked = false;

  /// The stack of views, and the revealed view in it, measured for how much
  /// room a drag between them takes.
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _revealedKey = GlobalKey();

  /// How tall the current view is, measured as a drag starts.
  double _currentHeight = 0;

  /// How tall the revealed view is, measured between its frames: a size may
  /// not be read while building.
  double _revealedHeight = 0;

  /// Rebuilt fresh when a drag lands, so the landed view is simply there,
  /// with no swap left to play.
  int _swapRun = 0;

  @override
  void dispose() {
    _dragged.dispose();
    super.dispose();
  }

  /// Back to the first view, for tiles nobody sees: a search always leaves
  /// to it.
  void startOver() {
    if (_view == _View.muscle) return;
    _settleRun++;
    _dragged.stop();
    _dragged.value = 0;
    setState(() {
      _view = _View.muscle;
      _revealed = null;
      _animatingTo = null;
      _arriving = true;
      _run++;
    });
  }

  void _show(_View view) {
    _settleRun++;
    _dragged.stop();
    _dragged.value = 0;
    setState(() {
      _view = view;
      _revealed = null;
      _animatingTo = null;
      _arriving = !Motion.reduced(context);
    });
  }

  /// How fast a drag across the content has to be flung to pick a view.
  static const double _flickSpeed = 450;

  /// How far the finger goes before a neighbor starts coming in.
  static const double _slop = 18;

  /// The padding between two views in the strip.
  static const double _gap = 24;

  /// How far apart two neighboring views sit: a width and the gap.
  double get _stride => _dragWidth + _gap;

  /// The grouping a drag of [raw] pixels brings in, by segment index, or
  /// null past either end. A drag left brings in the next grouping, to the
  /// right the one before; in RTL the other way round.
  int? _neighborFor(double raw) {
    final step = raw < 0
        ? (Directionality.of(context) == TextDirection.rtl ? -1 : 1)
        : (Directionality.of(context) == TextDirection.rtl ? 1 : -1);
    final at = _segments.indexWhere((s) => s.value == _view);
    final next = at + step;
    return next < 0 || next >= _segments.length ? null : next;
  }

  /// Where the segmented control's raised segment sits while a drag moves
  /// the content: from the current grouping toward the revealed one, as far
  /// as the drag has got. Null at rest.
  double? _dragPosition() {
    final revealed = _revealed;
    if (revealed == null || _dragWidth <= 0) return null;
    final at = _segments.indexWhere((s) => s.value == _view);
    final along = (_dragged.value.abs() / _stride).clamp(0.0, 1.0);
    return at + (revealed - at) * along;
  }

  /// Where [raw] puts the content: with the finger 1:1, but giving way less
  /// and less past an end where nothing waits.
  double _effective(double raw) {
    if (_revealed != null || raw.abs() <= _slop) return raw;
    final width = _dragWidth;
    if (width <= 0) return raw;
    return raw * width / (width + raw.abs());
  }

  void _onDragStart(DragStartDetails details) {
    // Caught while it settles: it stays where the finger finds it.
    _settleRun++;
    _dragged.stop();
    _halfTicked = false;
    if (_animatingTo != null) setState(() => _animatingTo = null);
    _dragWidth = context.size?.width ?? 0;
    _currentHeight = _stackKey.currentContext?.size?.height ?? 0;
  }

  /// How much room a drag of [raw] pixels takes: the current view's height
  /// becoming the revealed one's as it comes in, so the room below moves
  /// with the finger. Null before both heights are measured.
  double? _roomHeight(double raw) {
    if (_revealed == null || _dragWidth <= 0 || _currentHeight <= 0) {
      return null;
    }
    if (_revealedHeight <= 0) return _currentHeight;
    final along = (raw.abs() / _stride).clamp(0.0, 1.0);
    return _currentHeight + (_revealedHeight - _currentHeight) * along;
  }

  void _measureRevealed() {
    final height = _revealedKey.currentContext?.size?.height;
    if (height != null) _revealedHeight = height;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dragged.value += details.delta.dx;
    final raw = _dragged.value;
    final width = _dragWidth;
    _measureRevealed();
    final neighbor = raw.abs() <= _slop ? _revealed : _neighborFor(raw);
    if (neighbor != _revealed) {
      _revealedHeight = 0;
      setState(() => _revealed = neighbor);
    }
    final pastHalf = neighbor != null && width > 0 && raw.abs() >= _stride / 2;
    if (pastHalf && !_halfTicked) Haptics.tick();
    _halfTicked = pastHalf;
  }

  /// Let go past halfway, or flicked toward the grouping it reveals, that
  /// grouping lands; anything less settles back. A committed drag keeps the
  /// finger's speed, never slower than six widths a second.
  Future<void> _onDragEnd(DragEndDetails details) async {
    _measureRevealed();
    final raw = _dragged.value;
    final speed = details.velocity.pixelsPerSecond.dx;
    final width = _dragWidth;
    final revealed = _revealed;
    final flicked =
        revealed != null &&
        speed.sign == raw.sign &&
        speed.abs() >= _flickSpeed;
    final commit =
        revealed != null && width > 0 && (raw.abs() > _stride / 2 || flicked);
    if (commit && !Motion.reduced(context)) {
      final run = ++_settleRun;
      setState(() => _animatingTo = revealed);
      final target = raw.sign * _stride;
      final left = (target - raw).abs();
      final pace = math.max(speed.abs(), _stride * 6);
      await _dragged.animateTo(
        target,
        duration: Duration(milliseconds: (left / pace * 1000).round()),
        curve: Curves.linear,
      );
      if (!mounted || run != _settleRun) return;
      _adopt(revealed);
      return;
    }
    if (Motion.reduced(context) || width <= 0) {
      _dragged.value = 0;
      if (commit) {
        _adopt(revealed);
      } else if (_revealed != null) {
        setState(() => _revealed = null);
      }
      return;
    }
    final run = ++_settleRun;
    await _dragged.animateWith(
      SpringSimulation(
        SpringDescription.withDurationAndBounce(duration: Motion.state),
        raw,
        0,
        speed,
        snapToEnd: true,
      ),
    );
    if (!mounted || run != _settleRun) return;
    if (_revealed != null) setState(() => _revealed = null);
  }

  void _onDragCancel() {
    _dragged.stop();
    if (Motion.reduced(context)) {
      _dragged.value = 0;
      if (_revealed != null) setState(() => _revealed = null);
      return;
    }
    final run = ++_settleRun;
    final raw = _dragged.value;
    _dragged
        .animateWith(
          SpringSimulation(
            SpringDescription.withDurationAndBounce(duration: Motion.state),
            raw,
            0,
            0,
            snapToEnd: true,
          ),
        )
        .then((_) {
          if (!mounted || run != _settleRun) return;
          if (_revealed != null) setState(() => _revealed = null);
        });
  }

  /// A swiped-in grouping is simply there, at rest, in its own height's room.
  void _adopt(int index) {
    _dragged.value = 0;
    setState(() {
      _view = _segments[index].value;
      _revealed = null;
      _animatingTo = null;
      _swapRun++;
      _arriving = !Motion.reduced(context);
    });
  }

  /// The frame of an arriving view its [row] is built in: all of them before
  /// it starts to show, 88 ms into the swap.
  static int _frameOf(int row) => row < 4 ? row : 3;

  @override
  Widget build(BuildContext context) {
    final library = widget.source.value;
    return Column(
      key: ValueKey<int>(_run),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        // Low in the tree: only the control follows the drag's ticks, the
        // content below is moved by its own builder and not rebuilt.
        AnimatedBuilder(
          animation: _dragged,
          builder: (context, _) => SegmentedControl<_View>(
            segments: _segments,
            value: _animatingTo != null
                ? _segments[_animatingTo!].value
                : _view,
            position: _dragPosition(),
            height: 36,
            onChange: _show,
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          onHorizontalDragCancel: _onDragCancel,
          child: AnimatedBuilder(
            animation: _dragged,
            // Built once per view change; a drag only moves it.
            child: Stack(
              key: _stackKey,
              alignment: Alignment.topLeft,
              // The revealed view waits outside these bounds and is clipped
              // by the fixed room around the moving strip, not here.
              clipBehavior: Clip.none,
              children: <Widget>[
                AnimatedSwap(
                  key: ValueKey<int>(_swapRun),
                  child: _contentAt(_view.index, library, arriving: _arriving),
                ),
                if (_revealed != null)
                  Positioned(
                    left: _neighborSide * _stride,
                    top: 0,
                    bottom: 0,
                    width: _dragWidth,
                    // Its own height, however tall: the stack clips it to
                    // the current view's room while it comes in.
                    child: OverflowBox(
                      maxHeight: double.infinity,
                      alignment: Alignment.topLeft,
                      child: IgnorePointer(
                        child: KeyedSubtree(
                          key: _revealedKey,
                          child: ExcludeSemantics(
                            child: ExcludeFocus(
                              child: _contentAt(
                                _revealed!,
                                library,
                                arriving: !Motion.reduced(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            builder: (context, child) {
              final room = _roomHeight(_dragged.value);
              final move = Transform.translate(
                offset: Offset(_effective(_dragged.value), 0),
                child: child,
              );
              if (room == null) return move;
              // The room stays put and the strip moves inside it, like a
              // carousel: the incoming view is clipped at the edge it
              // enters from, not carried along outside the room.
              return SizedBox(
                height: room,
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: OverflowBox(
                      maxHeight: double.infinity,
                      alignment: Alignment.topLeft,
                      child: move,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Which side of the current view the revealed one waits on: 1 to the
  /// right, -1 to the left, in the direction of reading order.
  double get _neighborSide {
    final revealed = _revealed;
    if (revealed == null) return 1;
    final at = _segments.indexWhere((s) => s.value == _view);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return (revealed > at) != rtl ? 1 : -1;
  }

  Widget _contentAt(
    int index,
    ExerciseLibrary library, {
    required bool arriving,
  }) {
    final view = _segments[index].value;
    return KeyedSubtree(
      key: ValueKey<_View>(view),
      child: switch (view) {
        _View.muscle => _groups(
          library,
          ExerciseGrouping.muscle,
          arriving: arriving,
        ),
        _View.movement => _movements(context, library, arriving: arriving),
        _View.equipment => _groups(
          library,
          ExerciseGrouping.equipment,
          arriving: arriving,
        ),
        _View.recent => _recent(context, library, arriving: arriving),
      },
    );
  }

  Widget _groups(
    ExerciseLibrary library,
    ExerciseGrouping grouping, {
    required bool arriving,
  }) => TileGrid(
    oneAcrossWhenTight: true,
    frameOf: arriving ? _frameOf : null,
    rowHeight: 150,
    cells: [
      for (final group in library.groupsBy(grouping))
        _GroupTile(
          key: ValueKey<String>('exercise-group-${group.key}'),
          group: group,
          onPress: () => openGroup(context, widget.source, grouping, group),
        ),
      const NewExerciseTile(minHeight: 118),
    ],
  );

  /// A tile per movement the library has exercises for, by muscle group.
  Widget _movements(
    BuildContext context,
    ExerciseLibrary library, {
    required bool arriving,
  }) {
    final theme = context.theme;
    final movements = library.groupsBy(ExerciseGrouping.movement);
    if (movements.isEmpty) {
      return _nothingYet(
        context,
        'No exercise has a movement yet. Edit one to choose the movements it '
        'fits.',
      );
    }
    final byMuscle = [
      for (final muscle in muscleGroupOrder)
        (
          muscle,
          [
            for (final group in movements)
              if (group.movement?.group == muscle) group,
          ],
        ),
    ].where((part) => part.$2.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (i, (muscle, groups)) in byMuscle.indexed) ...[
          SizedBox(height: i == 0 ? 4 : 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              muscleGroupLabel(muscle),
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TileGrid(
            minCellWidth: 100,
            // Two muscle groups a frame.
            frameOf: arriving ? (_) => _frameOf(i ~/ 2) : null,
            cells: [
              for (final group in groups)
                _MovementTile(
                  key: ValueKey<String>('exercise-group-${group.key}'),
                  group: group,
                  movement: group.movement!,
                  onPress: () => openGroup(
                    context,
                    widget.source,
                    ExerciseGrouping.movement,
                    group,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _nothingYet(BuildContext context, String text) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.typography.body.sm.copyWith(
          color: theme.colors.mutedForeground,
        ),
      ),
    );
  }

  Widget _recent(
    BuildContext context,
    ExerciseLibrary library, {
    required bool arriving,
  }) {
    final recent = library.recentlyTrained;
    if (recent.isEmpty) {
      return _nothingYet(
        context,
        'Nothing trained yet. The exercises you log show up here, the '
        'latest first.',
      );
    }
    return ExerciseRows(
      library: library,
      exercises: recent,
      arriving: arriving,
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({super.key, required this.group, required this.onPress});

  final LibraryGroup group;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final total = group.exercises.length;
    return PressFade(
      onPress: onPress,
      semanticsLabel: '${group.title}, ${exerciseCount(total)}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: tileDecoration(context),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Large text shrinks a long name to the tile, not to half a
              // word. Nothing here may need its width to build: the grid
              // asks the tile's height before it is laid out.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  group.title,
                  maxLines: 1,
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              Text(exerciseCount(total), style: muted),
              const SizedBox(height: 10),
              for (final part in group.parts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(part.label, maxLines: 1, style: muted),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${part.total}',
                        style: muted.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A movement: its figure, its name and how many exercises do it.
class _MovementTile extends StatelessWidget {
  const _MovementTile({
    super.key,
    required this.group,
    required this.movement,
    required this.onPress,
  });

  final LibraryGroup group;
  final MovementPattern movement;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final count = exerciseCount(group.exercises.length);
    return PressFade(
      onPress: onPress,
      semanticsLabel: '${group.title}, $count',
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
        decoration: tileDecoration(context),
        child: ExcludeSemantics(
          child: Column(
            children: <Widget>[
              MovementFigure(movement, size: 48),
              const SizedBox(height: 5),
              // Names of one and two lines sit centered over the counts,
              // which line up along the row.
              Expanded(
                child: Center(
                  child: Text(
                    group.title,
                    textAlign: TextAlign.center,
                    style: theme.typography.body.xs.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                count,
                textAlign: TextAlign.center,
                style: theme.typography.body.xs.copyWith(
                  fontSize: 11,
                  color: theme.colors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
