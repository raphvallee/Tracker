import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';

/// What the effort sheet hands back: the rating picked, as RPE, or null to
/// clear it.
class EffortChoice {
  const EffortChoice(this.rpe);

  final double? rpe;
}

/// Asks how hard a set was on [scale], RPE 0 to 10 or RIR 0 to 5+: one tap
/// picks and closes, one on the marked value clears it. [rpe] is the set's rating so far, marked in the live accent, or
/// in ink when not [live] (a past workout's set). Null when dismissed.
Future<EffortChoice?> showEffortSheet(
  BuildContext context, {
  required String title,
  required EffortScale scale,
  double? rpe,
  bool live = true,
}) {
  return showFSheet<EffortChoice>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (sheetContext) =>
        _EffortSheet(title: title, scale: scale, rpe: rpe, live: live),
  );
}

class _EffortSheet extends StatelessWidget {
  const _EffortSheet({
    required this.title,
    required this.scale,
    this.rpe,
    required this.live,
  });

  final String title;
  final EffortScale scale;
  final double? rpe;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final current = rpe == null ? null : formatEffort(scale, rpe!);
    final selectedFill = live ? accents.live : theme.colors.foreground;
    final selectedText = live
        ? accents.liveForeground
        : theme.colors.background;

    Widget value(double n) {
      final stored = scale.toRpe(n);
      final label = formatEffort(scale, stored);
      final selected = current == label;
      return FTappable(
        semanticsLabel: '${scale.label} $label',
        selected: selected,
        // Picking the marked value again clears it, as on the strip. The open
        // one keeps the rating as stored: an older RIR 7 reads 5+ and stays 7.
        onPress: () => Navigator.of(context).pop(
          EffortChoice(
            !selected
                ? stored
                : isOpenRir(scale, stored)
                ? rpe
                : null,
          ),
        ),
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? selectedFill : theme.colors.muted,
            borderRadius: BorderRadius.circular(10),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: theme.typography.body.md.copyWith(
                fontWeight: FontWeight.w700,
                color: selected ? selectedText : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      );
    }

    // A half step (imported or sample data) gets a button of its own, in
    // order, so it shows as marked and can be cleared.
    final rated = rpe == null ? null : scale.fromRpe(rpe!);
    final last = scale == EffortScale.rpe ? 10 : EffortScale.openRir;
    final values = <double>[
      for (var n = 0; n <= last; n++) n.toDouble(),
      if (rated != null && !isOpenRir(scale, rpe!) && rated % 1 != 0) rated,
    ]..sort();
    // RIR stays on one row. RPE takes two of six, the high end nearer the
    // thumb.
    final columns = scale == EffortScale.rpe ? 6 : values.length;

    Widget row(int from) => Row(
      children: <Widget>[
        for (var i = from; i < from + columns; i++) ...[
          if (i > from) const SizedBox(width: 6),
          Expanded(
            child: i < values.length
                ? value(values[i])
                : const SizedBox.shrink(),
          ),
        ],
      ],
    );

    return SheetSurface(
      scrollable: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            scale == EffortScale.rpe
                ? '${scale.title}, from 0 to 10'
                : '${scale.title}, from 0 to ${EffortScale.openRir}+',
            style: muted,
          ),
          const SizedBox(height: 14),
          for (var from = 0; from < values.length; from += columns) ...[
            if (from > 0) const SizedBox(height: 6),
            row(from),
          ],
          const SizedBox(height: 12),
          Text(
            scale == EffortScale.rpe
                ? '10 is a set taken to failure. 8 leaves about 2 reps in '
                      'the tank.'
                : 'How many more reps you had in you. 0 is a set taken to '
                      'failure.',
            style: muted,
          ),
          if (rpe != null) ...[
            const SizedBox(height: 10),
            FButton(
              variant: .ghost,
              onPress: () =>
                  Navigator.of(context).pop(const EffortChoice(null)),
              child: const Text('Clear rating'),
            ),
          ],
        ],
      ),
    );
  }
}
