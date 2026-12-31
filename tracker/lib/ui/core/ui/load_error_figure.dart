import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';

/// The barbell of a `LoadError`: it goes up and slows while [attempt] runs,
/// then is dropped as [failure] does, and a plate comes off. Two thirds as
/// tall as it is wide.
///
/// It is one pose of [attempt], blended into the failed one by [failure], so
/// a try can end, or start over, at any point without a jump.
class LoadErrorFigure extends StatelessWidget {
  const LoadErrorFigure({
    super.key,
    required this.attempt,
    required this.failure,
    required this.width,
  });

  final Animation<double> attempt;
  final Animation<double> failure;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(width, width * 2 / 3),
        painter: _FigurePainter(
          attempt: attempt,
          failure: failure,
          ink: colors.foreground,
          faint: Color.alphaBlend(
            colors.tint(colors.mutedForeground, 0.35),
            colors.card,
          ),
        ),
      ),
    );
  }
}

/// Draws in a space of 96 by 64, scaled to the size it is given.
class _FigurePainter extends CustomPainter {
  _FigurePainter({
    required this.attempt,
    required this.failure,
    required this.ink,
    required this.faint,
  }) : super(repaint: Listenable.merge([attempt, failure]));

  final Animation<double> attempt;
  final Animation<double> failure;
  final Color ink;
  final Color faint;

  /// How far [failure] is through the part of it from [begin] to [end].
  double _part(double begin, double end, Curve curve) =>
      Interval(begin, end, curve: curve).transform(failure.value);

  static double _mix(double from, double to, double at) =>
      from + (to - from) * at;

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 96);
    const floor = 58.0;
    const onFloor = floor - 17;
    final up = Curves.easeOutCubic.transform(attempt.value);
    final drop = _part(0, 0.55, Curves.easeInCubic);
    final off = _part(0.5, 1, Curves.easeOutCubic);
    canvas.drawLine(
      const Offset(6, floor + 2),
      const Offset(90, floor + 2),
      _line(faint, 3),
    );
    final fill = Paint()..color = ink;
    void plate(double x, double width, double height) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, 0), width: width, height: height),
        const Radius.circular(2.5),
      ),
      fill,
    );
    canvas
      ..save()
      ..translate(48, _mix(_mix(onFloor, 19, up), onFloor, drop))
      // One side falls behind as it slows.
      ..rotate(0.12 * attempt.value * attempt.value * (1 - drop))
      ..drawLine(const Offset(-38, 0), const Offset(38, 0), _line(ink, 3.5));
    plate(-22, 7, 32);
    plate(22, 7, 32);
    plate(-30, 5, 22);
    canvas
      ..translate(30 + 10 * off, 7 * off)
      ..rotate(0.35 * off);
    plate(0, 5, 22);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.attempt != attempt ||
      old.failure != failure ||
      old.ink != ink ||
      old.faint != faint;
}
