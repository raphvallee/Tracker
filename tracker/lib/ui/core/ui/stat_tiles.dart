import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Figures side by side, each over what it counts. Large text puts fewer on
/// a line rather than breaking a figure or a word in two.
class StatTiles extends StatelessWidget {
  const StatTiles({super.key, required this.stats});

  final List<({String label, String value})> stats;

  static const double _gap = 8;

  /// The least width a tile takes, at normal text: three fit the narrowest
  /// phone.
  static const double _least = 88;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final least = MediaQuery.textScalerOf(context).scale(_least);
      final across = ((constraints.maxWidth + _gap) / (least + _gap))
          .floor()
          .clamp(1, stats.length);
      // One to a line, a tile is mostly empty and three fill the screen:
      // they become the lines of one card, each figure beside its label.
      if (constraints.maxWidth < 2 * least + _gap) return _Lines(stats: stats);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var from = 0; from < stats.length; from += across) ...[
            if (from > 0) const SizedBox(height: _gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final (i, stat)
                      in stats.skip(from).take(across).indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: _Tile(label: stat.label, value: stat.value),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: <Widget>[
            // A figure is never broken in two. Nothing here may need its
            // width to build: the row asks the tile's height before it is
            // laid out.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: theme.typography.body.md.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({required this.stats});

  final List<({String label, String value})> stats;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final (i, stat) in stats.indexed)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: theme.colors.border)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          stat.label,
                          style: theme.typography.body.xs.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        stat.value,
                        maxLines: 1,
                        style: theme.typography.body.md.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
