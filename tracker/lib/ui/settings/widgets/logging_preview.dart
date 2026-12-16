import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/effort_strip.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// The weight the settings previews log: a round one in either unit.
double _previewWeight(WeightUnit unit) =>
    unit == WeightUnit.kilograms ? 80 : 175;

/// "80 kg × 10", the set the settings previews log.
String previewSetLabel(WeightUnit unit) =>
    '${formatDecimal(_previewWeight(unit))} ${unit.symbol} × 10';

/// The exercise page in small, as it looks with the logging settings: a set
/// being done over the real keypad, or over the phone keyboard with the
/// app's bar on it. A picture only: nothing in it answers a tap.
class LoggingPreview extends StatelessWidget {
  const LoggingPreview({
    super.key,
    required this.entry,
    required this.scale,
    required this.prefill,
    required this.unit,
  });

  final NumberEntry entry;
  final EffortScale scale;
  final bool prefill;
  final WeightUnit unit;

  /// How much smaller than on the exercise page everything is drawn.
  static const double _zoom = 0.66;

  /// The room inside, at the exercise page's size.
  static const double _height = 494;

  /// How much of the entry's panel shows: its keys, not the Log button
  /// under them.
  double get _shown => switch (entry) {
    NumberEntry.keypadSteppers => 261,
    NumberEntry.keypadRuler => 333,
    NumberEntry.phoneKeyboard => 276,
  };

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'A set in a workout with these settings',
    excludeSemantics: true,
    child: IgnorePointer(
      child: ExcludeFocus(
        child: Container(
          height: _height * _zoom,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: context.theme.colors.muted,
            borderRadius: BorderRadius.circular(14),
          ),
          // Over the panel, whose surface is the page's.
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: context.theme.colors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              child: SizedBox(
                width: constraints.maxWidth / _zoom,
                height: _height,
                // Drawn to a fixed size, like a picture.
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.noScaling,
                    padding: EdgeInsets.zero,
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        top: 18,
                        left: 14,
                        right: 14,
                        child: _OpenSet(
                          scale: scale,
                          prefill: prefill,
                          unit: unit,
                        ),
                      ),
                      Positioned.fill(child: _panel(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The entry's panel along the bottom; another entry's crossfades in.
  Widget _panel(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.state),
    switchInCurve: const Interval(0.3, 1, curve: Curves.easeOut),
    switchOutCurve: const Interval(0.7, 1),
    child: Stack(
      key: ValueKey(entry),
      children: <Widget>[
        Positioned(
          top: _height - _shown,
          left: 0,
          right: 0,
          child: entry == NumberEntry.phoneKeyboard
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    KeyboardToolbar(
                      onSign: () {},
                      onNext: () {},
                      logLabel: 'Log ${previewSetLabel(unit)}',
                      onLog: () {},
                    ),
                    const _PhoneKeys(),
                  ],
                )
              : NumberKeypad(
                  caption: 'Set 3 weight, in ${unit.symbol}',
                  onKey: (_, _) {},
                  logLabel: 'Log ${previewSetLabel(unit)}',
                  onLog: () {},
                  steps: KeypadSteps.weight(
                    ruler: entry == NumberEntry.keypadRuler,
                    value: _previewWeight(unit),
                    unit: unit,
                    onStep: (_) {},
                  ),
                ),
        ),
      ],
    ),
  );
}

/// The set being done, as the exercise page opens it: its numbers (grey
/// until typed) over the rating strip, its name and target on the outline.
class _OpenSet extends StatelessWidget {
  const _OpenSet({
    required this.scale,
    required this.prefill,
    required this.unit,
  });

  final EffortScale scale;
  final bool prefill;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);

    Widget number(String shown, String last, {required Color outline}) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: outline),
            ),
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 32,
                  child: Center(
                    child: Text(
                      shown,
                      style: theme.typography.body.xl.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        color: colors.mutedForeground,
                      ),
                    ),
                  ),
                ),
                Text(
                  'last $last',
                  style: theme.typography.body.xs3.copyWith(
                    color: colors.mutedForeground,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        );

    Widget legend(String text, {Color? color, FontWeight? weight}) => Container(
      height: 16,
      color: colors.background,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      child: Text(
        text,
        style: theme.typography.body.xs.copyWith(
          color: color ?? colors.mutedForeground,
          fontWeight: weight,
        ),
      ),
    );

    final weight = formatDecimal(_previewWeight(unit));
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accents.live, width: 2),
          ),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  number(
                    prefill ? weight : unit.symbol,
                    weight,
                    outline: accents.live,
                  ),
                  SizedBox(
                    width: 18,
                    child: Center(
                      child: Text(
                        '×',
                        style: theme.typography.body.xs.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                  number(prefill ? '10' : 'Reps', '10', outline: colors.border),
                ],
              ),
              const SizedBox(height: 8),
              EffortStrip(
                scale: scale,
                rpe: null,
                who: 'set 3',
                onRate: (_) {},
                onMore: () {},
              ),
            ],
          ),
        ),
        Positioned(
          top: -8,
          left: 12,
          child: legend('Set 3', color: accents.live, weight: FontWeight.w700),
        ),
        Positioned(top: -8, right: 12, child: legend('Aim for 8-12 reps')),
      ],
    );
  }
}

/// The phone's own number keyboard, drawn.
class _PhoneKeys extends StatelessWidget {
  const _PhoneKeys();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final dark = colors.brightness == Brightness.dark;
    Color shade(double alpha) => Color.alphaBlend(
      colors.foreground.withValues(alpha: alpha),
      colors.background,
    );
    Widget key(Widget child, {bool plain = false}) => Expanded(
      child: Container(
        height: 44,
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: plain
            ? null
            : BoxDecoration(
                color: dark ? shade(0.3) : colors.background,
                borderRadius: BorderRadius.circular(6),
              ),
        child: child,
      ),
    );
    Widget digit(String text, {bool plain = false}) => key(
      Text(text, style: theme.typography.body.xl.copyWith(height: 1)),
      plain: plain,
    );
    return Container(
      color: shade(dark ? 0.16 : 0.14),
      padding: const EdgeInsets.fromLTRB(4, 5, 4, 12),
      child: Column(
        children: <Widget>[
          for (final row in const ['123', '456', '789'])
            Row(children: [for (final d in row.split('')) digit(d)]),
          Row(
            children: <Widget>[
              digit('.', plain: true),
              digit('0'),
              key(
                Icon(FLucideIcons.delete, size: 20, color: colors.foreground),
                plain: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
