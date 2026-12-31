import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/graph_chart.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

String graphScopeLabel(GraphScope scope) => switch (scope) {
  GraphScope.block => 'This block',
  GraphScope.overall => 'Overall',
};

/// Picks what every graph leads with while a training block runs: the block
/// or every workout.
class GraphScopeMenu extends StatelessWidget {
  const GraphScopeMenu({
    super.key,
    required this.value,
    required this.block,
    required this.firstWorkout,
    required this.onChange,
  });

  final GraphScope value;
  final TrainingBlock block;

  /// When the oldest workout started; null without any.
  final DateTime? firstWorkout;
  final ValueChanged<GraphScope> onChange;

  String _about(GraphScope scope, DateTimeFormat format) {
    final now = DateTime.now();
    String day(DateTime date) => dayMonthYearLabel(date, format, now: now);
    switch (scope) {
      case GraphScope.block:
        final week = weeksIntoBlock(block.start, now);
        final name = block.name;
        return '${name == null ? 'Week' : '$name, week'} $week, '
            'since ${day(block.start)}';
      case GraphScope.overall:
        final first = firstWorkout;
        return first == null
            ? 'All workouts'
            : 'All workouts since ${day(first)}';
    }
  }

  @override
  // A selector with its choice ticked, not a menu of actions.
  // ignore: tracker_lints/raw_popover_menu
  Widget build(BuildContext context) => FPopoverMenu.tiles(
    menuAnchor: .topRight,
    childAnchor: .bottomRight,
    menuBuilder: (menuContext, controller, _) => [
      .group(
        children: [
          for (final scope in GraphScope.values)
            .tile(
              selected: scope == value,
              title: NameText(graphScopeLabel(scope)),
              subtitle: Text(_about(scope, dateFormatOf(menuContext))),
              suffix: scope == value ? const AppIcon(FLucideIcons.check) : null,
              onPress: () {
                controller.hide();
                if (scope != value) onChange(scope);
              },
            ),
        ],
      ),
    ],
    builder: (_, controller, _) => Semantics(
      label: 'Workouts shown',
      child: AppButton.secondary(
        small: true,
        suffix: FLucideIcons.chevronDown,
        label: graphScopeLabel(value),
        onPress: controller.toggle,
      ),
    ),
  );
}

/// The reading a graph does not lead with, beside the mark it has in the
/// chart: the dashed line of the best ever (or the average), or the shaded
/// block.
class GraphComparisonRow extends StatelessWidget {
  const GraphComparisonRow({super.key, required this.series});

  final GraphSeries series;

  @override
  Widget build(BuildContext context) {
    final comparison = series.comparison;
    if (comparison == null) return const SizedBox.shrink();
    final theme = context.theme;
    final leadsWithBlock = comparison.scope == GraphScope.block;
    final value = leadsWithBlock ? comparison.overall?.value : comparison.block;
    final style = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    return GraphStepSwap(
      step: (series.range, comparison.scope),
      words: (comparison.scope, value),
      child: Row(
        children: <Widget>[
          CustomPaint(
            size: const Size(12, 12),
            painter: _KeyPainter(
              dashed: leadsWithBlock,
              color: leadsWithBlock
                  ? theme.colors.mutedForeground
                  : graphBlockShade(theme.colors.foreground),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            // Beside a long volume the label shrinks rather than being cut.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                !leadsWithBlock
                    ? 'This block'
                    : series.metric == GraphMetric.volume
                    ? 'Average'
                    : 'Best ever',
                maxLines: 1,
                style: style,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value == null
                ? 'None yet'
                : graphNumber(context, series.metric, value),
            semanticsLabel: value == null
                ? null
                : graphValueLabel(context, series.metric, value),
            style: value == null
                ? style
                : style.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colors.foreground,
                  ),
          ),
        ],
      ),
    );
  }
}

class _KeyPainter extends CustomPainter {
  const _KeyPainter({required this.dashed, required this.color});

  final bool dashed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (dashed) {
      paintDashedLine(canvas, 0, size.width, size.height / 2, color);
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_KeyPainter old) =>
      old.dashed != dashed || old.color != color;
}
