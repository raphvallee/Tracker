import 'dart:ui' show PointMode;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_split_templates.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/option_chip.dart';
import 'package:tracker/ui/core/ui/radio_dot.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/step_button.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

// What the steps of the welcome guide are made of. These only draw: what they
// show and do is passed in.

/// What is drawn but is not to be read first: the floor, a stand, a line that
/// has not been lifted yet.
Color faintOf(BuildContext context) {
  final colors = context.theme.colors;
  return Color.alphaBlend(
    colors.tint(colors.mutedForeground, 0.35),
    colors.background,
  );
}

/// As wide as the page lets it be, so the largest text size does not push the
/// rest off the screen.
class WelcomeHeadline extends StatelessWidget {
  const WelcomeHeadline(this.text, {super.key, this.large = false});

  /// Breaks where the lines do.
  final String text;
  final bool large;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    liveRegion: true,
    label: text.replaceAll('\n', ' '),
    excludeSemantics: true,
    child: SizedBox(
      width: double.infinity,
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          textScaler: TextScaler.noScaling,
          style: context.theme.typography.body.md.copyWith(
            fontSize: large ? 50 : 38,
            height: large ? 0.98 : 1.02,
            letterSpacing: large ? -2 : -1.3,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );
}

/// The two plates everybody knows, to choose the unit by.
class PlateChoice extends StatelessWidget {
  const PlateChoice({super.key, required this.chosen, required this.onChoose});

  /// Null until one is.
  final WeightUnit? chosen;
  final ValueChanged<WeightUnit> onChoose;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 20,
    children: <Widget>[
      for (final (unit, weight, name) in const [
        (WeightUnit.kilograms, 20, 'kilograms'),
        (WeightUnit.pounds, 45, 'pounds'),
      ])
        Flexible(
          child: FTappable(
            selected: unit == chosen,
            semanticsInMutuallyExclusiveGroup: true,
            semanticsLabel: '$weight $name',
            onPress: () => onChoose(unit),
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 124),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: FittedBox(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: unit == chosen ? 1 : 0),
                      duration: Motion.of(context, Motion.state),
                      curve: Motion.enter,
                      builder: (context, on, _) =>
                          _PlateFace('$weight', unit.symbol, on: on),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _PlateFace extends StatelessWidget {
  const _PlateFace(this.weight, this.unit, {required this.on});

  final String weight;
  final String unit;

  /// How far it is chosen, from 0 to 1.
  final double on;

  static const double _size = 124;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final faint = faintOf(context);
    Color mix(Color off, Color chosen) => Color.lerp(off, chosen, on)!;
    final words = mix(colors.mutedForeground, colors.background);
    final lip = mix(faint, colors.background.withValues(alpha: 0.3));
    Widget ring(double size, {Color? fill, required Color line, double? by}) =>
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(color: line, width: by ?? 2.5),
          ),
        );
    Widget word(String text, double size) => SizedBox(
      height: 32,
      child: Center(
        child: Text(
          text,
          textScaler: TextScaler.noScaling,
          style: context.theme.typography.body.md.copyWith(
            fontSize: size,
            height: 1,
            fontWeight: FontWeight.w800,
            color: words,
          ),
        ),
      ),
    );
    return SizedBox.square(
      dimension: _size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          ring(
            _size,
            fill: mix(colors.muted, colors.foreground),
            line: mix(colors.border, colors.foreground),
            by: 1.5,
          ),
          ring(98, line: lip),
          ring(34, line: lip),
          ring(15, fill: colors.background, line: lip, by: 1),
          Positioned(top: 15, child: word(weight, 23)),
          Positioned(bottom: 15, child: word(unit, 19)),
        ],
      ),
    );
  }
}

/// A set as a workout draws the one being done, to practice on.
class PracticeSet extends StatelessWidget {
  const PracticeSet({
    super.key,
    required this.weight,
    required this.unit,
    required this.reps,
    required this.onWeight,
    required this.onReps,
  });

  /// In [unit].
  final double weight;
  final WeightUnit unit;
  final int reps;

  /// Called with 1 for more and -1 for less.
  final ValueChanged<int> onWeight;
  final ValueChanged<int> onReps;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final accents = TrackerAccents.of(context);
    final muted = colors.mutedForeground;

    Widget value(
      String shown,
      String under,
      String what,
      ValueChanged<int> onStep,
    ) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border),
        ),
        child: StepRow(
          what: what,
          onStep: onStep,
          child: Semantics(
            label: '$shown $under',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: <Widget>[
                  Text(
                    shown,
                    style: theme.typography.body.xl.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    under,
                    style: theme.typography.body.xs3.copyWith(
                      color: muted,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Widget legend(String text, {Color? color, FontWeight? weight}) =>
        ColoredBox(
          color: colors.background,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              text,
              style: theme.typography.body.xs.copyWith(
                height: 1.2,
                color: color ?? muted,
                fontWeight: weight,
              ),
            ),
          ),
        );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxRowTextScale,
      child: Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accents.live, width: 2),
            ),
            child: Row(
              children: <Widget>[
                value(formatDecimal(weight), unit.symbol, 'weight', onWeight),
                SizedBox(
                  width: 18,
                  child: Center(
                    child: Text(
                      '×',
                      style: theme.typography.body.xs.copyWith(color: muted),
                    ),
                  ),
                ),
                value('$reps', reps == 1 ? 'rep' : 'reps', 'reps', onReps),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                legend('Set 1', color: accents.live, weight: FontWeight.w700),
                legend('Aim for 8-12 reps'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the first plan comes from.
enum WelcomePlan { own, template, none }

/// The three answers to "Got a plan?". The templates unfold under theirs.
class PlanChoice extends StatelessWidget {
  const PlanChoice({
    super.key,
    required this.chosen,
    required this.template,
    required this.onChoose,
    required this.onTemplate,
  });

  /// Null until one is.
  final WelcomePlan? chosen;
  final MovementSplitTemplate template;
  final ValueChanged<WelcomePlan> onChoose;
  final ValueChanged<MovementSplitTemplate> onTemplate;

  @override
  Widget build(BuildContext context) {
    final borrows = chosen == WelcomePlan.template;
    final [first, second, ...] = movementSplitTemplates;
    return FCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _row(
            context,
            WelcomePlan.own,
            'Yes, my own',
            'Name the days, then add exercises',
          ),
          _row(
            context,
            WelcomePlan.template,
            'Lend me one',
            borrows
                ? 'Make it yours later, in Splits'
                : '${first.title}, ${second.title} and more',
          ),
          AnimatedReveal(child: borrows ? _templates(context) : null),
          _row(
            context,
            WelcomePlan.none,
            'No, I just train',
            'Add exercises as you go',
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    WelcomePlan plan,
    String title,
    String detail,
  ) {
    final theme = context.theme;
    final colors = theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: plan == WelcomePlan.values.first
            ? null
            : Border(top: BorderSide(color: colors.border)),
      ),
      child: FTappable(
        selected: plan == chosen,
        semanticsInMutuallyExclusiveGroup: true,
        semanticsLabel: '$title. $detail',
        onPress: () => onChoose(plan),
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                spacing: 12,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.typography.body.sm.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          detail,
                          style: theme.typography.body.xs.copyWith(
                            color: colors.mutedForeground,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  RadioDot(on: plan == chosen),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _templates(BuildContext context) {
    Widget chip(MovementSplitTemplate option) => Expanded(
      child: OptionChip(
        center: true,
        label: option.title,
        selected: option == template,
        onPress: () => onTemplate(option),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
        child: Column(
          spacing: 6,
          children: <Widget>[
            for (var i = 0; i < movementSplitTemplates.length; i += 2)
              Row(
                spacing: 6,
                children: <Widget>[
                  for (final option in movementSplitTemplates.skip(i).take(2))
                    chip(option),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The way from today to [goal], in steps: a few up, now and then one down.
class LongWay extends StatelessWidget {
  const LongWay({super.key, required this.goal});

  /// "180 kg".
  final String goal;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final text = theme.typography.body.xs;
    return Semantics(
      image: true,
      label: 'A line that starts today and climbs to $goal, one day',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AspectRatio(
            aspectRatio: _WayPainter.size.aspectRatio,
            child: CustomPaint(
              painter: _WayPainter(
                ink: theme.colors.foreground,
                faint: faintOf(context),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Text('Today', style: text.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$goal, one day',
                  textAlign: TextAlign.end,
                  style: text.copyWith(color: theme.colors.mutedForeground),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WayPainter extends CustomPainter {
  const _WayPainter({required this.ink, required this.faint});

  final Color ink;
  final Color faint;

  static const Size size = Size(327, 72);

  static const _start = [
    Offset(8, 64),
    Offset(26, 64),
    Offset(26, 60),
    Offset(44, 60),
  ];

  /// How far along each step is, and the height it goes to.
  static const _steps = [
    (66.0, 54.0),
    (100.0, 46.0),
    (122.0, 49.0),
    (146.0, 40.0),
    (176.0, 32.0),
    (214.0, 24.0),
    (236.0, 28.0),
    (254.0, 16.0),
    (284.0, 6.0),
    (319.0, 6.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _WayPainter.size.width);
    final line = Paint()
      ..color = faint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4;
    final way = Path()..moveTo(_start.last.dx, _start.last.dy);
    var height = _start.last.dy;
    for (final (x, to) in _steps) {
      way
        ..lineTo(x, height)
        ..lineTo(x, to);
      height = to;
    }
    final metric = way.computeMetrics().single;
    canvas
      ..drawPoints(PointMode.points, [
        for (var at = 10.0; at <= metric.length; at += 10)
          metric.getTangentForOffset(at)!.position,
      ], line)
      ..drawPath(Path()..addPolygon(_start, false), line..color = ink)
      ..drawCircle(_start.first, 6, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_WayPainter old) => old.ink != ink || old.faint != faint;
}
