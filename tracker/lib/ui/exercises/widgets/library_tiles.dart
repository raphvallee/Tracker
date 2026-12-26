import 'package:flutter/foundation.dart';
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

class LibraryTilesState extends State<LibraryTiles> {
  _View _view = _View.muscle;

  /// Whether the view shown came in with a swap, or its tab is hidden: nobody
  /// sees its first frames then, so its tiles are built over them.
  late bool _arriving = OpeningFrames.isFirst(context);

  /// Another number starts over, at the first view, with nothing moving.
  int _run = 0;

  /// Back to the first view, for tiles nobody sees: a search always leaves
  /// to it.
  void startOver() {
    if (_view == _View.muscle) return;
    setState(() {
      _view = _View.muscle;
      _arriving = true;
      _run++;
    });
  }

  void _show(_View view) => setState(() {
    _view = view;
    _arriving = !Motion.reduced(context);
  });

  /// How fast a swipe across the content has to be flung to pick a view.
  static const double _swipeSpeed = 300;

  /// How far the finger has dragged across the content.
  double _swipe = 0;

  /// A swipe to the left picks the next view, to the right the one before;
  /// in RTL the other way round. The ends stop. A slow drag picks one once it
  /// has crossed a quarter of the width; a quick flick on its speed alone.
  void _onSwipeEnd(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond.dx;
    final width = context.size?.width ?? 0;
    final travel = speed.abs() >= _swipeSpeed
        ? speed
        : _swipe.abs() >= width / 4
        ? _swipe
        : 0.0;
    _swipe = 0;
    if (travel == 0) return;
    final leftward = Directionality.of(context) == TextDirection.ltr
        ? travel < 0
        : travel > 0;
    final at = _segments.indexWhere((s) => s.value == _view);
    final next = at + (leftward ? 1 : -1);
    if (next < 0 || next >= _segments.length) return;
    Haptics.tick();
    _show(_segments[next].value);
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
        SegmentedControl<_View>(
          segments: _segments,
          value: _view,
          height: 36,
          onChange: _show,
        ),
        const SizedBox(height: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _swipe = 0,
          onHorizontalDragUpdate: (details) => _swipe += details.delta.dx,
          onHorizontalDragEnd: _onSwipeEnd,
          onHorizontalDragCancel: () => _swipe = 0,
          child: AnimatedSwap(
            child: KeyedSubtree(
              key: ValueKey<_View>(_view),
              child: switch (_view) {
                _View.muscle => _groups(library, ExerciseGrouping.muscle),
                _View.movement => _movements(context, library),
                _View.equipment => _groups(library, ExerciseGrouping.equipment),
                _View.recent => _recent(context, library),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _groups(ExerciseLibrary library, ExerciseGrouping grouping) =>
      TileGrid(
        frameOf: _arriving ? _frameOf : null,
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
  Widget _movements(BuildContext context, ExerciseLibrary library) {
    final theme = context.theme;
    final movements = library.groupsBy(ExerciseGrouping.movement);
    if (movements.isEmpty) {
      return _nothingYet(
        context,
        'No exercise has a movement yet. Edit one to pick the movements it '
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
            frameOf: _arriving ? (_) => _frameOf(i ~/ 2) : null,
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

  Widget _recent(BuildContext context, ExerciseLibrary library) {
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
      arriving: _arriving,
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
              Text(
                group.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.md.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.3,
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
                        child: Text(
                          part.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted,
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
