import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/graph_series.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// The ranges in the order the range control offers them.
const graphRanges = [
  GraphTimeframe.lastMonth,
  GraphTimeframe.last3Months,
  GraphTimeframe.lastYear,
  GraphTimeframe.all,
];

/// The measures in the order the graph sheet offers them.
const graphMetrics = [
  GraphMetric.best1rm,
  GraphMetric.record1rm,
  GraphMetric.peakWeight,
  GraphMetric.volume,
  GraphMetric.longestHold,
];

String graphRangeLabel(GraphTimeframe range) => switch (range) {
  GraphTimeframe.lastMonth => '1M',
  GraphTimeframe.last3Months => '3M',
  GraphTimeframe.lastYear => '1Y',
  GraphTimeframe.all => 'All',
};

/// [assisted] words it for an exercise only ever done with help.
String graphMetricLabel(GraphMetric metric, {bool assisted = false}) =>
    switch (metric) {
      GraphMetric.best1rm => 'Estimated 1RM',
      GraphMetric.record1rm => '1RM PR',
      GraphMetric.peakWeight => assisted ? 'Least help' : 'Heaviest weight',
      GraphMetric.volume => 'Volume',
      GraphMetric.longestHold => 'Longest hold',
    };

String graphMetricShortLabel(GraphMetric metric, {bool assisted = false}) =>
    switch (metric) {
      GraphMetric.best1rm => 'Est. 1RM',
      GraphMetric.record1rm => '1RM PR',
      GraphMetric.peakWeight => assisted ? 'Least help' : 'Heaviest',
      GraphMetric.volume => 'Volume',
      GraphMetric.longestHold => 'Longest',
    };

String graphMetricDescription(
  GraphMetric metric, {
  bool assisted = false,
}) => switch (metric) {
  GraphMetric.best1rm => 'Your best set each workout, worked out to one rep',
  GraphMetric.record1rm => 'Your best 1RM ever. It only climbs on a new PR',
  GraphMetric.peakWeight =>
    assisted
        ? 'The least help from the machine each workout, any reps'
        : 'The most weight on the bar each workout, any reps',
  GraphMetric.volume => 'Weight × reps by week or month, in home gym weight',
  GraphMetric.longestHold => 'Your longest working set each workout',
};

/// How machine weights count, under numbers that other gyms feed.
const homeWeightsNote =
    'Machine and cable weights count as on the one you use most at your home '
    'gym, and are left out where a machine is not measured.';

/// In place of a graph whose every set was left out.
const allLeftOutNote = 'These workouts cannot be compared with your home gym.';

/// In place of a graph with sets but no number to plot; null when nothing was
/// refused. A set with no estimate counts first: not every workout is then
/// short of comparing with the home gym.
String? emptyGraphNote(GraphSeries series) {
  if (!series.noEstimate) return series.leftOut ? allLeftOutNote : null;
  final why = series.metric == GraphMetric.volume
      ? 'Assisted sets have no volume, as what you lifted depends on your '
            'body weight.'
      : 'An estimate takes a weight and 15 reps or fewer, counting reps in '
            'reserve.';
  return series.leftOut ? '$why $someLeftOutNote' : why;
}

/// Under a graph that is missing something for want of a number: for volume
/// any set, for a 1RM a whole workout's point. Null otherwise.
String? noEstimateNote(GraphSeries series) {
  if (series.metric == GraphMetric.volume) {
    return series.noEstimate
        ? 'Assisted sets have no volume and are left out.'
        : null;
  }
  return series.noEstimateWorkout
      ? 'Sets with no weight and very high-rep sets cannot give a 1RM and are '
            'left out.'
      : null;
}

/// Under a graph of an exercise only ever done with help: how to read values
/// below zero, and how far to trust the 1RM. Null for any other.
String? assistedNote(GraphSeries series) => !series.assisted
    ? null
    : switch (series.metric) {
        GraphMetric.best1rm || GraphMetric.record1rm =>
          'Weights below zero are help from the machine: closer to zero is '
              'stronger. The 1RM is a rough estimate, as the app does not '
              'know your body weight.',
        GraphMetric.peakWeight =>
          'Weights below zero are help from the machine: closer to zero is '
              'stronger.',
        GraphMetric.volume || GraphMetric.longestHold => null,
      };

/// Under a graph that left some sets out.
const someLeftOutNote =
    'Some machine sets cannot be compared with your home gym and are left out.';

/// "in 3 months", or "since Oct 2025" for all time.
String graphRangeWords(GraphSeries series) => switch (series.range) {
  GraphTimeframe.lastMonth => 'in 1 month',
  GraphTimeframe.last3Months => 'in 3 months',
  GraphTimeframe.lastYear => 'in 1 year',
  GraphTimeframe.all =>
    'since ${shortMonthName(series.from.month)} ${series.from.year}',
};

/// [graphRangeWords], or "this block" when the range reaches back to the
/// start of the training block the graph leads with.
String graphSpanWords(GraphSeries series) {
  final comparison = series.comparison;
  if (comparison != null && comparison.scope == GraphScope.block) {
    final start = graphRangeStart(series.range, series.to);
    if (start == null || !comparison.blockStart.isBefore(start)) {
      return 'this block';
    }
  }
  return graphRangeWords(series);
}

/// "Best ever, 24 Aug", "Best ever, Aug 2025", or for volume "Average week".
String _overallNote(
  GraphSeries series,
  GraphOverall overall,
  DateTimeFormat format,
) {
  final date = overall.date;
  if (date == null) {
    return series.period == GraphPeriod.month
        ? 'Average month'
        : 'Average week';
  }
  return date.year == series.to.year
      ? 'Best ever, ${dayMonthLabel(date, format)}'
      : 'Best ever, ${shortMonthName(date.month)} ${date.year}';
}

/// "Week of 2 Nov", "October 2025"; the running one "so far".
String graphBucketLabel(
  GraphBucket bucket,
  GraphPeriod period,
  DateTimeFormat format,
) => switch (period) {
  GraphPeriod.week =>
    bucket.isCurrent
        ? 'This week so far'
        : 'Week of ${dayMonthLabel(bucket.start, format)}',
  GraphPeriod.month =>
    bucket.isCurrent
        ? 'This month so far'
        : monthLabel(bucket.start.year, bucket.start.month),
};

/// A graph value in the unit shown: kilograms to one decimal, volume
/// rounded and grouped ("21,216"), a hold as a clock ("1:30").
String graphNumber(BuildContext context, GraphMetric metric, double kilograms) {
  if (metric == GraphMetric.longestHold) return formatDuration(kilograms);
  final shown = displayWeightOf(context, kilograms);
  if (metric == GraphMetric.volume) return groupedNumber(shown);
  return formatDecimal((shown * 10).round() / 10);
}

/// A graph value with its unit: "102.5 kg", "1:30" for a hold.
String graphValueLabel(
  BuildContext context,
  GraphMetric metric,
  double kilograms,
) => metric == GraphMetric.longestHold
    ? graphNumber(context, metric, kilograms)
    : '${graphNumber(context, metric, kilograms)} '
          '${weightUnitOf(context).symbol}';

/// What a graph's headline says: a value, and under it either how far the
/// value moved (with an arrow) or a note.
class GraphHeadline {
  const GraphHeadline({
    this.value,
    this.change,
    required this.note,
    this.record,
    this.hold = false,
    this.empty = 'No workouts',
  });

  /// What stands where the value would when there is none.
  final String empty;

  /// The number, without its unit; null when there is nothing to show.
  final String? value;

  /// How far the value moved in the range, in the unit shown, signed.
  final double? change;

  /// After [change], or alone when there is none.
  final String note;

  /// The PR the value read is, if any.
  final GraphRecord? record;

  /// A hold: [value] and [change] are times, with no weight unit.
  final bool hold;
}

/// The headline of [series]: the point [selected] while one is read, else
/// the newest value and how far it moved, or the best ever (the average for
/// volume) when the graph leads with every workout next to a block. [short] words it for a tile.
GraphHeadline graphHeadline(
  BuildContext context,
  GraphSeries series, {
  int? selected,
  bool short = false,
}) {
  final headline = _graphHeadline(
    context,
    series,
    selected: selected,
    short: short,
  );
  if (series.metric != GraphMetric.longestHold) return headline;
  return GraphHeadline(
    value: headline.value,
    change: headline.change,
    note: headline.note,
    record: headline.record,
    hold: true,
    empty: headline.empty,
  );
}

GraphHeadline _graphHeadline(
  BuildContext context,
  GraphSeries series, {
  int? selected,
  bool short = false,
}) {
  String number(double kilograms) =>
      graphNumber(context, series.metric, kilograms);
  final format = dateFormatOf(context);
  final words = graphSpanWords(series);
  final range = short && words != 'this block'
      ? '· ${graphRangeLabel(series.range)}'
      : words;
  final points = series.metric == GraphMetric.volume
      ? series.buckets.length
      : series.sessions.length;
  // A point read on the series before (another range) may not exist here.
  final read = selected != null && selected < points ? selected : null;
  if (read != null) {
    if (series.metric == GraphMetric.volume) {
      final bucket = series.buckets[read];
      final label = graphBucketLabel(bucket, series.period!, format);
      return GraphHeadline(
        value: number(bucket.value),
        note: short ? label : '$label · ${plural('workout', bucket.sessions)}',
      );
    }
    final session = series.sessions[read];
    final date = shortDateLabel(session.date, format);
    return GraphHeadline(
      value: number(session.value),
      note: short ? date : '$date · ${session.title}',
      record: session.record,
    );
  }
  final comparison = series.comparison;
  final overall = comparison?.overall;
  if (overall != null && comparison!.scope == GraphScope.overall) {
    return GraphHeadline(
      value: number(overall.value),
      note: _overallNote(series, overall, format),
    );
  }
  final latest = series.latest;
  if (latest == null) {
    // There were sessions: saying otherwise would be false.
    if (series.noEstimate) {
      return GraphHeadline(
        empty: series.metric == GraphMetric.volume
            ? 'No volume'
            : 'No estimate',
        note: 'from these sets',
      );
    }
    if (series.leftOut) {
      return const GraphHeadline(empty: 'Not compared', note: 'with home gym');
    }
    // Read after "No workouts".
    return GraphHeadline(
      note: words == 'this block'
          ? 'in this block yet'
          : series.range == GraphTimeframe.all
          ? 'yet'
          : words,
    );
  }
  if (series.metric == GraphMetric.volume) {
    final bucket = series.headlineBucket!;
    final label = graphBucketLabel(bucket, series.period!, format);
    final average = series.average;
    return GraphHeadline(
      value: number(latest),
      note: short || average == null
          ? label
          : '$label · average ${formatVolume(context, Volume(average))}',
    );
  }
  final change = series.change;
  if (change == null) {
    final last = series.sessions.last;
    return GraphHeadline(
      value: number(latest),
      note: shortDateLabel(last.date, format),
      record: series.metric == GraphMetric.record1rm
          ? series.sessions.last.record
          : null,
    );
  }
  if (series.metric == GraphMetric.record1rm && change == 0) {
    return GraphHeadline(value: number(latest), note: 'No new PR $range');
  }
  return GraphHeadline(
    value: number(latest),
    change: series.metric == GraphMetric.longestHold
        ? change
        : displayWeightOf(context, change),
    note: range,
  );
}

/// How big a headline is drawn.
enum GraphHeadlineSize { tile, inline, page }

/// A headline: the value with its unit (and a PR tag), then the change or
/// the note. Its height never depends on what it says.
class GraphHeadlineView extends StatelessWidget {
  const GraphHeadlineView({
    super.key,
    required this.headline,
    this.size = GraphHeadlineSize.page,
    this.step,
  });

  final GraphHeadline headline;
  final GraphHeadlineSize size;

  /// What the headline stands for, such as the range shown: when it
  /// changes, a line whose words change with it crossfades, on the clock the
  /// chart moves on. Reading a point changes the words in place
  /// (`docs/internals/11_motion.md`, M7). Null never animates.
  final Object? step;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final (valueSize, unitSize, noteStyle) = switch (size) {
      GraphHeadlineSize.tile => (20.0, 12.0, theme.typography.body.xs),
      GraphHeadlineSize.inline => (24.0, 14.0, theme.typography.body.sm),
      GraphHeadlineSize.page => (34.0, 17.0, theme.typography.body.sm),
    };
    final valueStyle = theme.typography.body.md.copyWith(
      fontSize: valueSize,
      height: 1.15,
      fontWeight: FontWeight.w600,
      letterSpacing: -valueSize * 0.02,
      color: theme.colors.foreground,
    );
    final value = headline.value;
    final change = headline.change;
    final unit = headline.hold ? '' : ' ${weightUnitOf(context).symbol}';
    // Without a value the note ends the sentence "No workouts" starts. Only
    // a tile is too narrow to hold it on one line.
    final joined = value == null && size != GraphHeadlineSize.tile;
    Widget trend(double change) => AppIcon(
      change > 0
          ? FLucideIcons.trendingUp
          : change < 0
          ? FLucideIcons.trendingDown
          : FLucideIcons.moveRight,
      size: size == GraphHeadlineSize.tile ? 13 : 15,
      color: theme.colors.foreground,
    );
    String changeLabel(double change) => headline.hold
        ? '${formatDuration(change.abs())} '
        : '${formatDecimal((change.abs() * 10).round() / 10)}$unit ';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GraphStepSwap(
          step: step,
          words: (value, headline.record, joined ? headline.note : null),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text.rich(
                  value == null
                      ? TextSpan(
                          text: joined
                              ? '${headline.empty} ${headline.note}'
                              : headline.empty,
                          style: valueStyle.copyWith(
                            fontSize: unitSize + 2,
                            fontWeight: FontWeight.w500,
                            color: muted,
                            letterSpacing: 0,
                          ),
                        )
                      : TextSpan(
                          text: value,
                          children: <InlineSpan>[
                            TextSpan(
                              text: unit,
                              style: TextStyle(
                                fontSize: unitSize,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                  style: valueStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // The line keeps the value's height even when it says
                  // "No workouts" in smaller type.
                  strutStyle: StrutStyle(
                    fontSize: valueSize,
                    height: 1.15,
                    forceStrutHeight: true,
                  ),
                ),
              ),
              if (headline.record case final record?) ...[
                const SizedBox(width: 6),
                RecordTag(record: record),
              ],
            ],
          ),
        ),
        // The page keeps the empty line, so a new range never moves the chart.
        if (!joined || size == GraphHeadlineSize.page) ...[
          const SizedBox(height: 2),
          GraphStepSwap(
            step: step,
            words: (change, joined ? '' : headline.note),
            child: isTightOf(context)
                // Large text: the line wraps as one sentence, and the page
                // keeps room for both lines.
                ? Stack(
                    children: <Widget>[
                      if (size == GraphHeadlineSize.page)
                        ExcludeSemantics(child: Text('\n', style: noteStyle)),
                      Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            if (change != null) ...[
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: trend(change),
                                ),
                              ),
                              TextSpan(
                                text: changeLabel(change),
                                style: TextStyle(
                                  color: theme.colors.foreground,
                                ),
                              ),
                            ],
                            TextSpan(text: joined ? '' : headline.note),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: noteStyle.copyWith(color: muted),
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      if (change != null) ...[
                        trend(change),
                        const SizedBox(width: 4),
                        Text(
                          changeLabel(change),
                          style: noteStyle.copyWith(
                            color: theme.colors.foreground,
                          ),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          joined ? '' : headline.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: noteStyle.copyWith(color: muted),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

/// [child] crossfading to its next words when [step] changes with them:
/// the old words fade out early, the new ones in late (M5). New words under
/// the same step, or the same words for a new one, change in place.
class GraphStepSwap extends StatefulWidget {
  const GraphStepSwap({
    super.key,
    required this.step,
    required this.words,
    required this.child,
  });

  final Object? step;
  final Object? words;
  final Widget child;

  @override
  State<GraphStepSwap> createState() => _GraphStepSwapState();
}

class _GraphStepSwapState extends State<GraphStepSwap> {
  /// Counts the crossfades: the shown words' key.
  int _generation = 0;

  @override
  void didUpdateWidget(GraphStepSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step != oldWidget.step && widget.words != oldWidget.words) {
      _generation++;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.step == null) return widget.child;
    final current = ValueKey<int>(_generation);
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.roomIn),
      switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
      switchOutCurve: const Interval(0.7, 1),
      // The lines keep one height, so the arriving one sizes the room and
      // the leaving one lies over it.
      layoutBuilder: (shown, leaving) => Stack(
        alignment: Alignment.topLeft,
        children: <Widget>[
          for (final child in leaving)
            Positioned(top: 0, left: 0, right: 0, child: child),
          ?shown,
        ],
      ),
      transitionBuilder: (shown, animation) {
        final leaving = shown.key != current;
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: FadeTransition(opacity: animation, child: shown),
          ),
        );
      },
      child: KeyedSubtree(key: current, child: widget.child),
    );
  }
}

/// "PR", outlined in ink: the value read is the best ever at the time.
/// "Block PR" when it is the best of the training block only.
class RecordTag extends StatelessWidget {
  const RecordTag({super.key, this.record = GraphRecord.overall});

  final GraphRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final scaler = tagTextScalerOf(context);
    return Container(
      height: scaler.scale(18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: theme.colors.foreground),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        record == GraphRecord.block ? 'Block PR' : 'PR',
        textScaler: scaler,
        style: theme.typography.body.xs.copyWith(
          fontSize: 10.5,
          height: 1,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: theme.colors.foreground,
        ),
      ),
    );
  }
}
