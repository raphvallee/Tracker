import 'package:flutter/widgets.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/ui/analytics/widgets/graph_readout.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';

/// The range every graph shows: 1M, 3M, 1Y, All.
class GraphRangeControl extends StatelessWidget {
  const GraphRangeControl({
    super.key,
    required this.value,
    required this.onChange,
  });

  static const double height = 36;

  final GraphTimeframe value;
  final ValueChanged<GraphTimeframe> onChange;

  @override
  Widget build(BuildContext context) => SegmentedControl<GraphTimeframe>(
    height: height,
    value: value,
    onChange: (range) {
      if (range != value) onChange(range);
    },
    segments: [
      for (final range in graphRanges)
        Segment(
          range,
          graphRangeLabel(range),
          semantics: switch (range) {
            GraphTimeframe.last30Days => 'Last month',
            GraphTimeframe.last90Days => 'Last 3 months',
            GraphTimeframe.lastYear => 'Last year',
            GraphTimeframe.all => 'All time',
          },
        ),
    ],
  );
}
