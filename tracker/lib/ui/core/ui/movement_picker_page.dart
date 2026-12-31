import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_tile.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

/// Every movement as a tile to tick, by muscle group. Pops with the ticked
/// ones in the order they were ticked, or null when left.
class MovementPickerPage extends StatefulWidget {
  const MovementPickerPage({
    super.key,
    required this.title,
    required this.actionLabel,
    this.initial = const [],
    this.note,
    this.allowNone = false,
  });

  final String title;

  /// The button's words for the ticked movements.
  final String Function(int count) actionLabel;
  final List<MovementPattern> initial;

  /// What each ticked movement gets, beside the button's label.
  final String? note;

  /// The button works with nothing ticked.
  final bool allowNone;

  @override
  State<MovementPickerPage> createState() => _MovementPickerPageState();
}

class _MovementPickerPageState extends State<MovementPickerPage> {
  late final List<MovementPattern> _ticked = [...widget.initial];

  void _toggle(MovementPattern pattern) => setState(() {
    if (!_ticked.remove(pattern)) _ticked.add(pattern);
  });

  Widget _group(MuscleGroup group, {required bool isFirst}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (!isFirst) const SizedBox(height: 18),
      Text(
        muscleGroupLabel(group),
        style: context.theme.typography.body.sm.copyWith(
          fontWeight: FontWeight.w600,
          color: context.theme.colors.mutedForeground,
        ),
      ),
      const SizedBox(height: 8),
      _Tiles(
        patterns: [
          for (final pattern in MovementPattern.values)
            if (pattern.group == group) pattern,
        ],
        ticked: _ticked,
        onPress: _toggle,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final note = widget.note;
    return Column(
      children: <Widget>[
        Expanded(
          child: CustomScrollView(
            slivers: <Widget>[
              CustomAppBar(context, title: widget.title),
              // A group at a time, as there is room for it: the page opens
              // without building all of its tiles in one frame.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                sliver: SliverList.builder(
                  itemCount: muscleGroupOrder.length,
                  itemBuilder: (_, i) => MaxWidth(
                    max: MaxWidth.defaultMaxWidth - 32,
                    child: _group(muscleGroupOrder[i], isFirst: i == 0),
                  ),
                ),
              ),
            ],
          ),
        ),
        PinnedTextScale(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.background,
              border: Border(top: BorderSide(color: theme.colors.border)),
            ),
            child: MaxWidth(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (note != null) ...[
                      Text(
                        note,
                        textAlign: TextAlign.center,
                        style: theme.typography.body.xs.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FButton(
                      size: .lg,
                      onPress: _ticked.isEmpty && !widget.allowNone
                          ? null
                          : () => closeOwnRoute(context, [..._ticked]),
                      child: Text(widget.actionLabel(_ticked.length)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Tiles in rows of equal height, as many across as there is room for.
class _Tiles extends StatelessWidget {
  const _Tiles({
    required this.patterns,
    required this.ticked,
    required this.onPress,
  });

  final List<MovementPattern> patterns;
  final List<MovementPattern> ticked;
  final ValueChanged<MovementPattern> onPress;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Large text gets fewer tiles across, not words broken in two.
      final least = MediaQuery.textScalerOf(context).scale(100);
      final columns = ((constraints.maxWidth + _gap) / (least + _gap))
          .floor()
          .clamp(2, 5);
      return Column(
        children: <Widget>[
          for (var from = 0; from < patterns.length; from += columns)
            Padding(
              padding: EdgeInsets.only(top: from == 0 ? 0 : _gap),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = from; i < from + columns; i++) ...[
                      if (i > from) const SizedBox(width: _gap),
                      Expanded(
                        child: i < patterns.length
                            ? MovementTile(
                                pattern: patterns[i],
                                ticked: ticked.contains(patterns[i]),
                                onPress: () => onPress(patterns[i]),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
