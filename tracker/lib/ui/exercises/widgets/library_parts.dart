import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/domain/services/exercise_name.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/stepped_rows.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/exercise_detail_page.dart';
import 'package:tracker/ui/exercises/widgets/new_exercise_page.dart';

/// The pieces of the Exercises tab: rows and the tile that adds an exercise.

/// A set in one line: "80 kg × 8", or "12 reps" for a set without weight;
/// for a [timed] exercise "1:30".
String topSetLabel(
  BuildContext context,
  WorkoutSet set, {
  bool timed = false,
}) => setLabel(context, set.weight, set.reps, timed: timed);

/// When an exercise was last trained, as a sentence start: "Yesterday",
/// "3 days ago".
String lastTrainedLabel(DateTime date, DateTime now) {
  final label = agoLabel(date, now: now);
  return label[0].toUpperCase() + label.substring(1);
}

/// [items] as a sentence list: "a", "a and b", "a, b and c".
String andList(List<String> items) => switch (items.length) {
  0 => '',
  1 => items.first,
  _ =>
    '${items.sublist(0, items.length - 1).join(', ')} and '
        '${items.last}',
};

/// What an exercise needs and works, in one line: "Barbell, lats and
/// traps".
String exerciseSubtitle(Exercise exercise) {
  final worked = andList([
    for (final muscle in exercise.primaryMuscle)
      muscleLabel(muscle).toLowerCase(),
  ]);
  return [
    if (exercise.variants.length > 1)
      '${exercise.variants.length} variants'
    else if (exercise.variants.isEmpty && exercise.machines.length > 1)
      '${exercise.machines.length} machines'
    else if (exercise.equipment.isNotEmpty)
      exercise.equipment.map((e) => e.displayName).join(', '),
    if (worked.isNotEmpty) worked,
  ].join(', ');
}

/// "7 exercises", "1 exercise".
String exerciseCount(int n) => n == 1 ? '1 exercise' : '$n exercises';

void openExercise(BuildContext context, Exercise exercise) =>
    pushTo(context, ExerciseDetailPage(exercise: exercise));

/// Completes with the exercise once it is saved, or null when it was left. A
/// [search] that did not find it starts its name.
Future<Exercise?> openNewExercise(BuildContext context, {String? search}) =>
    pushTo(
      context,
      NewExercisePage(
        name: search == null
            ? ''
            : clipText(nameFromSearch(search), maxNameLength),
      ),
    );

/// The way every press in the library answers: a short dim while held.
class PressFade extends StatelessWidget {
  const PressFade({
    super.key,
    required this.onPress,
    required this.child,
    this.semanticsLabel,
    this.selected = false,
  });

  final VoidCallback onPress;
  final Widget child;
  final String? semanticsLabel;
  final bool selected;

  @override
  Widget build(BuildContext context) => FTappable(
    onPress: onPress,
    semanticsLabel: semanticsLabel,
    selected: selected,
    builder: (context, states, child) => AnimatedOpacity(
      duration: Motion.of(context, Motion.press),
      curve: Motion.enter,
      opacity: states.contains(FTappableVariant.pressed) ? 0.7 : 1,
      child: child,
    ),
    child: child,
  );
}

/// The outlined box tiles and strip cards sit in.
BoxDecoration tileDecoration(BuildContext context, {bool selected = false}) {
  final colors = context.theme.colors;
  return BoxDecoration(
    color: colors.card,
    border: Border.all(
      color: selected ? colors.foreground : colors.border,
      width: selected ? 1.5 : 1,
    ),
    borderRadius: BorderRadius.circular(12),
  );
}

/// One exercise in a card of rows: its name, tagged when it is in the
/// current split, what it needs and works, then last time's top set and when.
FItem exerciseItem(
  BuildContext context,
  ExerciseLibrary library,
  Exercise exercise, {
  String search = '',
}) {
  final theme = context.theme;
  final activity = library.activityOf(exercise);
  final foundBy = ExerciseLibrary.machineFoundBy(search, exercise);
  final quiet = theme.typography.body.xs.copyWith(
    color: theme.colors.mutedForeground,
  );
  final tagged = library.inSplit(exercise);
  // Large text gives the name the row's width, and what it did goes under.
  final tight = isTightOf(context);
  final about = Text(
    foundBy == null ? exerciseSubtitle(exercise) : 'Has $foundBy',
    maxLines: tight ? 2 : 1,
    overflow: TextOverflow.ellipsis,
  );
  final did = activity == null
      ? <Widget>[Text('Not trained yet', style: quiet)]
      : <Widget>[
          Text(
            topSetLabel(context, activity.topSet, timed: exercise.timed),
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.foreground,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            lastTrainedLabel(activity.lastTrained, library.now),
            style: quiet,
          ),
        ];
  return FItem(
    key: ValueKey<String>('exercise-${exercise.id}'),
    title: Row(
      children: <Widget>[
        Flexible(child: NameText(exercise.title)),
        if (tagged) ...[const SizedBox(width: 6), const InSplitTag()],
      ],
    ),
    subtitle: !tight
        ? about
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[about, ...did],
          ),
    suffix: tight
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: did,
          ),
    onPress: () => openExercise(context, exercise),
  );
}

/// [exercises] in a card, a row each. A screen full of them is too much for
/// one frame, and most lists are longer: the rows in view come first, the
/// others under the bottom of the screen in the frames after.
class ExerciseRows extends StatefulWidget {
  const ExerciseRows({
    super.key,
    required this.library,
    required this.exercises,
    this.run,
    this.search = '',
    this.arriving = false,
  });

  final ExerciseLibrary library;
  final List<Exercise> exercises;

  /// Names the list, for one that changes in place: see [SteppedRows.run].
  final Object? run;

  /// What was searched for: a row found by one of its machines names it.
  final String search;

  /// Whether the card fades in: nobody sees its first frames.
  final bool arriving;

  @override
  State<ExerciseRows> createState() => _ExerciseRowsState();
}

class _ExerciseRowsState extends State<ExerciseRows> {
  /// The least room a row takes, and what is over the first one.
  static const double _rowHeight = 56;
  static const double _overRows = 150;
  static const int _perStep = 6;

  final KeptParts _kept = KeptParts();
  late List<int> _steps;

  @override
  void initState() {
    super.initState();
    _steps = _stepsOf(
      unseen: widget.arriving || OpeningFrames.isFirst(context),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The rows were built with this page's theme and weight unit.
    _kept.clear();
  }

  @override
  void didUpdateWidget(ExerciseRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.library, oldWidget.library)) _kept.clear();
    if (widget.run != oldWidget.run) _steps = _stepsOf(unseen: false);
  }

  List<int> _stepsOf({required bool unseen}) {
    final media = mediaNow(context);
    final room = media.size.height - media.viewInsets.bottom - _overRows;
    final inView = math.max(1, (room / _rowHeight).ceil());
    return [
      if (unseen) inView ~/ 3,
      for (var rows = inView; rows < widget.exercises.length; rows += _perStep)
        rows,
    ];
  }

  @override
  Widget build(BuildContext context) => SteppedRows(
    run: widget.run,
    steps: _steps,
    count: widget.exercises.length,
    builder: (_, count) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ItemCard(
          divider: .full,
          children: [
            for (final exercise in widget.exercises.take(count))
              _kept.part(exercise.id, [
                ExerciseLibrary.machineFoundBy(widget.search, exercise),
              ], () => _row(exercise)) as FItem,
          ],
        ),
        // About the room of the rows still to come.
        SizedBox(height: (widget.exercises.length - count) * _rowHeight),
      ],
    ),
  );

  FItem _row(Exercise exercise) =>
      exerciseItem(context, widget.library, exercise, search: widget.search);
}

/// The small outlined "In split" mark beside an exercise the current split
/// plans.
class InSplitTag extends StatelessWidget {
  const InSplitTag({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final scaler = tagTextScalerOf(context);
    return Container(
      height: scaler.scale(18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: theme.colors.mutedForeground),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'In split',
        maxLines: 1,
        textScaler: scaler,
        style: theme.typography.body.xs.copyWith(
          fontSize: 10.5,
          height: 1,
          fontWeight: FontWeight.w600,
          color: theme.colors.mutedForeground,
        ),
      ),
    );
  }
}

/// The dashed tile that adds an exercise, last in a grid of groups.
class NewExerciseTile extends StatelessWidget {
  const NewExerciseTile({super.key, this.minHeight = 84});

  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return PressFade(
      onPress: () => openNewExercise(context),
      child: CustomPaint(
        painter: DashedOutline(
          color: theme.colors.border,
          radius: 12,
          width: 1.5,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const AppIcon(FLucideIcons.plus, size: 20),
                const SizedBox(height: 6),
                Text(
                  'New exercise',
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [cells] two to a row (more on a wide window), each row as tall as its
/// tallest cell.
class TileGrid extends StatelessWidget {
  const TileGrid({
    super.key,
    required this.cells,
    this.minCellWidth = 160,
    this.oneAcrossWhenTight = false,
    this.frameOf,
    this.rowHeight = 112,
  });

  final List<Widget> cells;
  final double minCellWidth;

  /// Whether the cells hold lines of text, which large text ([isTightOf])
  /// reads one cell a row: half the page is not room for a label and its
  /// number.
  final bool oneAcrossWhenTight;

  /// The frame each row is built in, for tiles that fade in: nobody sees
  /// their first frames. Null for all of them at once.
  final int Function(int row)? frameOf;

  /// About how tall a row is, until it is built.
  final double rowHeight;

  static const double gap = 8;

  static int columnsFor(double width, {double minCellWidth = 160}) =>
      (width / minCellWidth).floor().clamp(2, 4);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Large text gets fewer cells across, not words broken in two.
      final columns = oneAcrossWhenTight && isTightOf(context)
          ? 1
          : columnsFor(
              constraints.maxWidth,
              minCellWidth: MediaQuery.textScalerOf(context)
                  .scale(minCellWidth),
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var row = 0; row < cells.length; row += columns) ...[
            if (row > 0) const SizedBox(height: gap),
            LaterFrame(
              arriving: true,
              frames: frameOf?.call(row ~/ columns) ?? 0,
              height: rowHeight,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = row; i < row + columns; i++) ...[
                      if (i > row) const SizedBox(width: gap),
                      Expanded(
                        child: i < cells.length
                            ? cells[i]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}
