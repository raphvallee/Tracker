import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/effort_format.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// An open set row's rating in one tap: every RIR value, 0 to 5+, or the
/// usual RPE values with the rest behind the first chip ([onMore], the full
/// sheet). Tapping the picked
/// value again clears it. It stays quiet: the numbers are what the row is
/// about.
class EffortStrip extends StatelessWidget {
  const EffortStrip({
    super.key,
    required this.scale,
    required this.rpe,
    required this.who,
    required this.onRate,
    required this.onMore,
    this.live = true,
  });

  final EffortScale scale;

  /// The set's rating so far, as RPE.
  final double? rpe;

  /// Whose rating it is, for screen readers: "set 2", "warm-up".
  final String who;

  /// A value picked (as RPE), or null to clear the rating.
  final ValueChanged<double?> onRate;
  final VoidCallback onMore;

  /// The picked value in the live accent, on a running workout; false
  /// marks it in ink.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final picked = rpe == null ? null : scale.fromRpe(rpe!);
    // RPE 6 to 10 cover nearly every set worth rating.
    final common = scale == EffortScale.rpe
        ? const [6, 7, 8, 9, 10]
        : const [0, 1, 2, 3, 4];
    final rarePicked = picked != null && !common.any((v) => v == picked);
    final openPicked = rpe != null && isOpenRir(scale, rpe!);
    // A half step (imported or sample data) sits between its neighbors. What
    // is under RPE 6 shows on the first chip instead.
    final between =
        rarePicked &&
        !openPicked &&
        (scale == EffortScale.rir || picked > common.first);
    final selectedFill = live ? accents.liveSoft : theme.colors.foreground;
    final selectedText = live ? accents.live : theme.colors.background;

    Widget chip(
      String label, {
      required bool selected,
      required String semantics,
      required VoidCallback onTap,
    }) => Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: semantics,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          // The pick tints in as the Log button takes up its rating.
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.label),
            curve: Motion.enter,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? selectedFill : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? selectedFill : theme.colors.border,
              ),
            ),
            child: AnimatedDefaultTextStyle(
              duration: Motion.of(context, Motion.label),
              curve: Motion.enter,
              style: theme.typography.body.xs.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? selectedText : theme.colors.mutedForeground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          ),
        ),
      ),
    );

    // The way to the sheet: a [marked] value no other chip holds, or RPE's
    // "<6". RIR has no such chip: its last one is a value.
    Widget more({required bool marked}) => chip(
      marked ? formatEffort(scale, rpe!) : '<6',
      selected: marked,
      semantics: marked
          ? 'Rate $who, ${scale.label} ${formatEffort(scale, rpe!)}, other values'
          : 'Rate $who, other ${scale.label} values',
      onTap: onMore,
    );
    Widget open() => chip(
      '${EffortScale.openRir}+',
      selected: openPicked,
      semantics: 'Rate $who ${scale.label} ${EffortScale.openRir}+',
      onTap: () => onRate(
        openPicked ? null : scale.toRpe(EffortScale.openRir.toDouble()),
      ),
    );
    final chips = <Widget>[
      for (final value in common) ...[
        if (between && picked < value && picked > value - 1) more(marked: true),
        chip(
          '$value',
          selected: picked == value,
          semantics: 'Rate $who ${scale.label} $value',
          onTap: () =>
              onRate(picked == value ? null : scale.toRpe(value.toDouble())),
        ),
      ],
      if (between && picked > common.last) more(marked: true),
    ];
    return Row(
      children: <Widget>[
        SizedBox(
          // Grows with the text, which stays on one line.
          width: math.max(34, MediaQuery.textScalerOf(context).scale(24)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              scale.label,
              maxLines: 1,
              style: theme.typography.body.xs3.copyWith(
                color: theme.colors.mutedForeground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        for (final (i, item) in [
          if (scale == EffortScale.rpe) more(marked: rarePicked && !between),
          ...chips,
          if (scale == EffortScale.rir) open(),
        ].indexed) ...[if (i > 0) const SizedBox(width: 5), item],
      ],
    );
  }
}
