import 'package:flutter/widgets.dart';

/// The bar of a `FullDevicePage`, with no room left on it: the plates slide on
/// and bend it, and the last one falls off. It runs with [motion].
class FullDeviceFigure extends StatelessWidget {
  const FullDeviceFigure({
    super.key,
    required this.motion,
    required this.height,
    required this.ink,
    required this.faint,
    required this.lost,
  });

  /// The last plate starts to fall, and has landed.
  static const double falls = 0.45;
  static const double lands = 0.86;

  final Animation<double> motion;
  final double height;
  final Color ink;
  final Color faint;

  /// The plate that found no room.
  final Color lost;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ClipRect(
        child: CustomPaint(
          size: Size(double.infinity, height),
          painter: _FigurePainter(motion, ink, faint, lost),
        ),
      ),
    ),
  );
}

/// Draws in a space 196 tall around the middle of the bar, scaled to the
/// height it is given. On a phone the bar runs off both sides.
class _FigurePainter extends CustomPainter {
  _FigurePainter(this.motion, this.ink, this.faint, this.lost)
    : super(repaint: motion);

  final Animation<double> motion;
  final Color ink;
  final Color faint;
  final Color lost;

  static const double _barY = 58;
  static const double _floor = 192;
  static const List<double> _plates = [104, 104, 96, 88, 78, 66];

  double _part(double begin, double end, Curve curve) =>
      Interval(begin, end, curve: curve).transform(motion.value);

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  static void _plate(Canvas canvas, double width, double height, Color color) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          const Radius.circular(4.5),
        ),
        Paint()..color = color,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 196;
    final half = size.width / 2 / scale;
    canvas
      ..translate(size.width / 2, 0)
      ..scale(scale);

    final rack = _line(faint, 9);
    final hook = _line(faint, 7);
    for (final side in const [-1.0, 1.0]) {
      canvas
        ..drawLine(Offset(44 * side, 72), Offset(44 * side, _floor), rack)
        ..drawPath(
          Path()
            ..moveTo(52 * side, 60)
            ..lineTo(52 * side, 74)
            ..lineTo(36 * side, 74),
          hook,
        );
    }
    canvas.drawLine(
      Offset(-half, _floor + 2),
      Offset(half, _floor + 2),
      _line(faint, 4),
    );

    final bend = 0.0021 * _part(0, 0.42, Curves.easeOutCubic);
    double barAt(double x) => _barY + bend * x * x;
    final bar = Path()..moveTo(-190, barAt(-190));
    for (var x = -180.0; x <= 190; x += 10) {
      bar.lineTo(x, barAt(x));
    }
    canvas.drawPath(bar, _line(ink, 7));

    for (final (i, height) in _plates.indexed) {
      final on = _part(i * 0.04, i * 0.04 + 0.2, Curves.easeOutCubic);
      if (on == 0) continue;
      for (final side in const [-1.0, 1.0]) {
        // The place of the one that falls.
        if (side > 0 && i == _plates.length - 1) continue;
        final x = side * (72 + i * 16 + 70 * (1 - on));
        canvas
          ..save()
          ..translate(x, barAt(x))
          // Half the turn of the bar is close enough, and never overlaps.
          ..rotate(1.72 * bend * x);
        _plate(canvas, 13, height, ink.withValues(alpha: on));
        canvas.restore();
      }
    }

    final fall = _part(
      FullDeviceFigure.falls,
      FullDeviceFigure.lands,
      Curves.easeInCubic,
    );
    if (fall == 0) return;
    // It rocks once as it lands.
    final settle = _part(FullDeviceFigure.lands, 1, Curves.easeOutCubic);
    final rock = 4 * settle * (1 - settle);
    canvas
      ..translate(
        98 + 70 * (1 - fall),
        _floor - 6.5 - 180 * (1 - fall) - 5 * rock,
      )
      ..rotate(1.4 * (1 - fall) - 0.08 * rock);
    _plate(canvas, 66, 13, lost);
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.motion != motion ||
      old.ink != ink ||
      old.faint != faint ||
      old.lost != lost;
}
