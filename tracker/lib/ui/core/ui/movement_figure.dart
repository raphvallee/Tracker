import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';

/// A movement drawn as a figure: where it starts in grey, where it ends in
/// ink ([color]), what it is done on as a thin line. Decoration beside the
/// movement's name, so screen readers skip it.
class MovementFigure extends StatelessWidget {
  const MovementFigure(this.pattern, {super.key, this.size = 44, this.color});

  final MovementPattern pattern;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    Color grey(double strength) => Color.alphaBlend(
      colors.mutedForeground.withValues(alpha: strength),
      colors.background,
    );
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _FigurePainter(
          pose: _poses[pattern]!,
          ink: color ?? colors.foreground,
          start: grey(0.4),
          gear: grey(0.75),
        ),
      ),
    );
  }
}

/// A movement's lines on a 48 by 48 grid, each "x,y x,y ...".
class _Pose {
  _Pose(
    (double, double) head,
    List<String> end, {
    (double, double)? startHead,
    List<String> start = const [],
    List<String> gear = const [],
  }) : head = Offset(head.$1, head.$2),
       startHead = startHead == null
           ? null
           : Offset(startHead.$1, startHead.$2),
       end = _pathOf(end),
       start = _pathOf(start),
       gear = _pathOf(gear);

  final Offset head;
  final Offset? startHead;
  final Path end;
  final Path start;
  final Path gear;

  static Path _pathOf(List<String> lines) {
    final path = Path();
    for (final line in lines) {
      path.addPolygon([
        for (final point in line.split(' '))
          switch (point.split(',')) {
            [final x, final y] => Offset(double.parse(x), double.parse(y)),
            _ => throw FormatException('point', point),
          },
      ], false);
    }
    return path;
  }
}

final Map<MovementPattern, _Pose> _poses = {
  MovementPattern.chestPress: _Pose(
    (7, 30),
    ['13,31 29,31 37,27 38,43', '15,31 15,12'],
    start: ['15,31 21,37 15,27'],
    gear: ['5,35 31,35', '9,12 21,12'],
  ),
  MovementPattern.chestFly: _Pose(
    (24, 38),
    ['17,32 31,32', '17,32 14,22 22,13', '31,32 34,22 26,13'],
    start: ['17,32 5,25', '31,32 43,25'],
  ),
  MovementPattern.row: _Pose(
    (38, 17),
    ['32,21 16,26 24,35 23,44 29,44', '32,21 23,16 24,27'],
    start: ['32,21 32,34'],
    gear: ['20,27 28,27'],
  ),
  MovementPattern.verticalPull: _Pose(
    (24, 13),
    ['19,20 29,20 27,34 21,34 19,20', '19,20 11,24 12,12', '29,20 37,24 36,12'],
    start: ['19,20 12,6', '29,20 36,6'],
    gear: ['6,11 42,11'],
  ),
  MovementPattern.straightArmPulldown: _Pose(
    (20, 7),
    ['20,14 20,31 20,45', '20,15 29,31'],
    start: ['20,15 37,13'],
    gear: ['43,4 29,31', '43,4 43,45'],
  ),
  MovementPattern.shrug: _Pose(
    (24, 8),
    [
      '17,16 31,16 28,32 20,32 17,16',
      '17,16 14,32',
      '31,16 34,32',
      '21,32 20,45',
      '27,32 28,45',
    ],
    start: ['14,32 14,38', '34,32 34,38'],
    gear: ['10,33 18,33', '30,33 38,33'],
  ),
  MovementPattern.backExtension: _Pose(
    (6, 15),
    ['10,19 22,27 34,35 42,43'],
    startHead: (17, 42),
    start: ['22,27 18,37'],
    gear: ['20,32 30,38', '25,36 25,45'],
  ),
  MovementPattern.squat: _Pose(
    (29, 13),
    ['25,20 17,33 31,35 24,44 30,44', '25,20 31,24 26,18'],
    startHead: (24, 7),
    start: ['24,13 24,27 24,36 24,44'],
    gear: ['18,19 32,19'],
  ),
  MovementPattern.hipHinge: _Pose(
    (38, 17),
    ['32,21 16,26 24,35 23,44 29,44', '32,21 32,34'],
    startHead: (23, 7),
    start: ['23,13 23,27 23,36 23,44'],
    gear: ['27,35 37,35'],
  ),
  MovementPattern.kneeFlexion: _Pose(
    (15, 8),
    ['15,15 17,30 30,30 26,42'],
    start: ['30,30 43,30'],
    gear: ['8,33 24,33', '9,14 11,33'],
  ),
  MovementPattern.kneeExtension: _Pose(
    (15, 8),
    ['15,15 17,30 30,30 43,29'],
    start: ['30,30 29,42'],
    gear: ['8,33 24,33', '9,14 11,33'],
  ),
  MovementPattern.straightLegCalfRaise: _Pose(
    (24, 6),
    ['24,12 24,24 24,33 24,39 29,42'],
    gear: ['25,45 38,45', '18,44 18,36', '16,38 18,35 20,38'],
  ),
  MovementPattern.bentLegCalfRaise: _Pose(
    (15, 6),
    ['15,12 17,27 31,27 31,38 37,42'],
    gear: [
      '8,30 23,30',
      '27,23 35,23',
      '32,45 43,45',
      '43,40 43,32',
      '41,34 43,31 45,34',
    ],
  ),
  MovementPattern.lunge: _Pose(
    (23, 8),
    ['23,14 23,28 34,30 34,44 39,44', '23,28 18,40 9,41'],
    start: ['23,28 23,44'],
  ),
  MovementPattern.hipThrust: _Pose(
    (7, 22),
    ['13,25 28,25 37,27 37,43 42,43'],
    start: ['13,25 25,38 37,27'],
    gear: ['5,31 16,31', '10,31 10,44'],
  ),
  MovementPattern.hipAbduction: _Pose(
    (24, 7),
    ['24,14 24,28 21,45', '24,28 39,41', '24,16 16,26', '24,16 32,26'],
    start: ['24,28 27,45'],
  ),
  MovementPattern.hipAdduction: _Pose(
    (24, 7),
    ['24,14 24,28 22,45', '24,28 27,45', '24,16 16,26', '24,16 32,26'],
    start: ['24,28 39,41'],
  ),
  MovementPattern.shoulderPress: _Pose(
    (24, 13),
    ['19,20 29,20 27,36 21,36 19,20', '19,20 14,12 15,4', '29,20 34,12 33,4'],
    start: ['19,20 12,25 13,16', '29,20 36,25 35,16'],
    gear: ['9,4 39,4'],
  ),
  MovementPattern.lateralRaise: _Pose(
    (24, 11),
    [
      '19,18 29,18 27,34 21,34 19,18',
      '19,18 5,18',
      '29,18 43,18',
      '21,34 20,45',
      '27,34 28,45',
    ],
    start: ['19,18 15,32', '29,18 33,32'],
  ),
  MovementPattern.rearDeltFly: _Pose(
    (24, 23),
    ['16,20 32,20', '16,20 4,14', '32,20 44,14', '19,28 18,45', '29,28 30,45'],
    start: ['16,20 14,35', '32,20 34,35'],
  ),
  MovementPattern.bicepsCurl: _Pose(
    (22, 7),
    ['22,14 22,31 22,45', '22,14 22,25 31,17'],
    start: ['22,25 31,32'],
    gear: ['28,14 34,20'],
  ),
  MovementPattern.tricepsExtension: _Pose(
    (20, 7),
    ['20,14 20,31 20,45', '20,15 21,25 29,35'],
    start: ['21,25 32,20'],
    gear: ['37,3 29,35'],
  ),
  MovementPattern.coreFlexion: _Pose(
    (13, 22),
    ['16,28 27,38 35,27 42,39'],
    startHead: (7, 37),
    start: ['13,38 27,38'],
    gear: ['4,43 44,43'],
  ),
  MovementPattern.coreRotation: _Pose(
    (24, 7),
    ['24,14 24,30 19,45', '24,30 29,45', '24,17 40,20'],
    start: ['24,17 8,20'],
    gear: ['40,15 40,25'],
  ),
  MovementPattern.coreStability: _Pose(
    (6, 25),
    ['12,28 39,38 42,42', '13,28 13,40 20,40'],
    gear: ['4,45 45,45'],
  ),
};

class _FigurePainter extends CustomPainter {
  const _FigurePainter({
    required this.pose,
    required this.ink,
    required this.start,
    required this.gear,
  });

  final _Pose pose;
  final Color ink;
  final Color start;
  final Color gear;

  @override
  void paint(Canvas canvas, Size size) {
    Paint line(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas
      ..scale(size.width / 48)
      ..drawPath(pose.start, line(start, 2.6));
    if (pose.startHead case final head?) {
      canvas.drawCircle(head, 3.4, Paint()..color = start);
    }
    canvas
      ..drawPath(pose.gear, line(gear, 1.6))
      ..drawPath(pose.end, line(ink, 3))
      ..drawCircle(pose.head, 3.8, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      pose != old.pose ||
      ink != old.ink ||
      start != old.start ||
      gear != old.gear;
}
