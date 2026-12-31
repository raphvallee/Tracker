import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Where an arm bends and where it ends.
typedef LifterArm = ({Offset elbow, Offset hand});

/// How the lifter stands: one side of the body, the other mirrors it. Only the
/// arms can differ. Offsets are from between the feet, along the floor, and
/// from the top of the drawing.
@immutable
class LifterPose {
  const LifterPose({
    required this.head,
    required this.shoulder,
    required this.hip,
    required this.knee,
    required this.foot,
    required this.arm,
    LifterArm? otherArm,
  }) : otherArm = otherArm ?? arm;

  final Offset head;
  final Offset shoulder;
  final Offset hip;
  final Offset knee;
  final Offset foot;

  /// The arm on the right of the drawing.
  final LifterArm arm;
  final LifterArm otherArm;

  /// This pose with its [head] moved by [by], and its shoulders and elbows by
  /// [chest]: a breath, or a pull that shows in the neck.
  LifterPose nudged(Offset by, {Offset chest = Offset.zero}) => LifterPose(
    head: head + by,
    shoulder: shoulder + chest,
    hip: hip,
    knee: knee,
    foot: foot,
    arm: (elbow: arm.elbow + chest / 2, hand: arm.hand),
    otherArm: (elbow: otherArm.elbow + chest / 2, hand: otherArm.hand),
  );

  static LifterPose lerp(LifterPose a, LifterPose b, double t) {
    Offset mix(Offset from, Offset to) => Offset.lerp(from, to, t)!;
    LifterArm arm(LifterArm from, LifterArm to) =>
        (elbow: mix(from.elbow, to.elbow), hand: mix(from.hand, to.hand));
    return LifterPose(
      head: mix(a.head, b.head),
      shoulder: mix(a.shoulder, b.shoulder),
      hip: mix(a.hip, b.hip),
      knee: mix(a.knee, b.knee),
      foot: mix(a.foot, b.foot),
      arm: arm(a.arm, b.arm),
      otherArm: arm(a.otherArm, b.otherArm),
    );
  }
}

/// The lifter and the bar at one moment. Any two blend into each other, so a
/// move can start from wherever the last one was cut short.
@immutable
class LifterScene {
  const LifterScene(
    this.pose, {
    this.shift = Offset.zero,
    this.bar = onFloor,
    this.plates = 0,
    this.strain = 0,
  });

  /// The height of a bar that lies on its plates.
  static const double onFloor = 196;

  final LifterPose pose;

  /// How far the lifter is from the middle of the bar.
  final Offset shift;

  /// The height of the bar.
  final double bar;

  /// The plates on each side. A part of one is still sliding on.
  final double plates;

  /// How hard the lifter pulls at a bar that stays down, from 0 to 1.
  final double strain;

  LifterScene copyWith({LifterPose? pose, Offset? shift, double? plates}) =>
      LifterScene(
        pose ?? this.pose,
        shift: shift ?? this.shift,
        bar: bar,
        plates: plates ?? this.plates,
        strain: strain,
      );

  static LifterScene lerp(LifterScene a, LifterScene b, double t) {
    double mix(double from, double to) => from + (to - from) * t;
    return LifterScene(
      LifterPose.lerp(a.pose, b.pose, t),
      shift: Offset.lerp(a.shift, b.shift, t)!,
      bar: mix(a.bar, b.bar),
      plates: mix(a.plates, b.plates),
      strain: mix(a.strain, b.strain),
    );
  }
}

/// One move of the lifter: from wherever they are to [to].
class LifterMove {
  const LifterMove(
    this.to,
    int milliseconds, {
    this.curve = Curves.easeOutCubic,
    this.sway,
    this.onStart,
  }) : _milliseconds = milliseconds;

  final LifterScene to;
  final int _milliseconds;
  final Curve curve;

  /// What the body does on the way there, on top of the move itself, as far as
  /// it is through its time.
  final LifterScene Function(LifterScene scene, double at)? sway;
  final VoidCallback? onStart;

  Duration get duration => Duration(milliseconds: _milliseconds);
}

/// Plays the moves of a lifter one after the other. It runs only while there
/// are some, and new ones take over at once.
class LifterMotion extends ChangeNotifier {
  LifterMotion(TickerProvider vsync, this._scene) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;

  LifterScene get scene => _scene;
  LifterScene _scene;

  /// What the lifter says, and whether it asks for a tap.
  ({String text, bool asks}) get word => _word;
  ({String text, bool asks}) _word = (text: '', asks: false);

  void say(String text, {bool asks = false}) {
    _word = (text: text, asks: asks);
    notifyListeners();
  }

  List<LifterMove> _moves = const [];
  int _at = 0;
  late LifterScene _from;
  Duration _began = Duration.zero;
  Duration _now = Duration.zero;

  void play(List<LifterMove> moves) {
    _moves = moves;
    _at = 0;
    _from = _scene;
    if (!_ticker.isActive) {
      _now = Duration.zero;
      _ticker.start();
    }
    _began = _now;
    if (moves.isNotEmpty) moves.first.onStart?.call();
  }

  /// Is at [scene] without a move.
  void jumpTo(LifterScene scene) {
    _moves = const [];
    _ticker.stop();
    _scene = scene;
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    _now = elapsed;
    while (_at < _moves.length) {
      final moves = _moves;
      final move = moves[_at];
      final past = elapsed - _began;
      if (past < move.duration) {
        final at = past.inMicroseconds / move.duration.inMicroseconds;
        final scene = LifterScene.lerp(
          _from,
          move.to,
          move.curve.transform(at),
        );
        _scene = move.sway?.call(scene, at) ?? scene;
        break;
      }
      _scene = _from = move.to;
      _began += move.duration;
      _at++;
      if (_at < moves.length) moves[_at].onStart?.call();
      // It started other moves.
      if (!identical(moves, _moves)) return;
    }
    if (_at >= _moves.length) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// What is written beside the lifter.
@immutable
class LifterNumbers {
  const LifterNumbers({
    required this.bar,
    required this.plate,
    required this.unit,
    this.reps,
    this.low = false,
  });

  /// What an empty bar and one plate weigh, in [unit].
  final int bar;
  final int plate;
  final String unit;

  /// The reps done, shown while the bar is up. Null without any to count.
  final int? reps;

  /// Whether the lifter's words stand at the feet: the bar is at the head.
  final bool low;

  /// What the bar weighs with every plate on it.
  int get full => bar + 2 * plate * LifterFigure.plates;

  @override
  bool operator ==(Object other) =>
      other is LifterNumbers &&
      other.bar == bar &&
      other.plate == plate &&
      other.unit == unit &&
      other.reps == reps &&
      other.low == low;

  @override
  int get hashCode => Object.hash(bar, plate, unit, reps, low);
}

/// A lifter, a bar and what is on it, drawn as [motion] has them.
class LifterFigure extends StatelessWidget {
  const LifterFigure({
    super.key,
    required this.motion,
    required this.numbers,
    required this.ink,
    required this.background,
    required this.faint,
    required this.muted,
    required this.accent,
    required this.text,
  });

  /// The size it is drawn in. The floor goes on to both sides.
  static const double width = 376;
  static const double height = 262;

  /// The most plates on a side.
  static const int plates = 4;

  final LifterMotion motion;
  final LifterNumbers numbers;
  final Color ink;
  final Color background;
  final Color faint;
  final Color muted;
  final Color accent;
  final TextStyle text;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ClipRect(
      child: CustomPaint(
        size: Size.infinite,
        painter: _LifterPainter(this, bold: MediaQuery.boldTextOf(context)),
      ),
    ),
  );
}

class _LifterPainter extends CustomPainter {
  _LifterPainter(this.figure, {required this.bold})
    : super(repaint: figure.motion);

  final LifterFigure figure;

  /// The phone asks for bold text.
  final bool bold;

  static const double _floor = 238;
  static const double _barHalf = 165;
  static const double _collar = 70;
  static const double _stand = 56;
  static const Size _plate = Size(14, 82);

  static double _plateAt(num place) => 82 + 17.0 * place;

  static double _part(double value) => value.clamp(0.0, 1.0);

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  @override
  void paint(Canvas canvas, Size size) {
    final scene = figure.motion.scene;
    final scale = size.height / LifterFigure.height;
    final half = size.width / 2 / scale;
    canvas
      ..translate(size.width / 2, 0)
      ..scale(scale)
      ..drawLine(
        Offset(-half, _floor),
        Offset(half, _floor),
        _line(figure.faint, 4),
      );
    _paintStands(canvas, scene);
    canvas
      ..save()
      ..translate(scene.shift.dx, scene.shift.dy);
    _paintLifter(canvas, scene.pose);
    canvas.restore();
    _paintBar(canvas, scene);
    _paintStrain(canvas, scene);
    _paintWords(canvas, scene, scale);
  }

  /// They hold the bar at the knees, and are gone while it is at the chest.
  void _paintStands(Canvas canvas, LifterScene scene) {
    final paint = _line(_faded(figure.faint, (scene.bar - 112) / 30), 6);
    for (final x in const [-_stand, _stand]) {
      canvas.drawLine(Offset(x, 204), Offset(x, 236), paint);
    }
  }

  void _paintLifter(Canvas canvas, LifterPose pose) {
    final limb = _line(figure.ink, 12);
    final fill = Paint()..color = figure.ink;
    Offset side(Offset at, double x) => at.scale(x, 1);
    void line(double x, List<Offset> points) => canvas.drawPath(
      Path()..addPolygon([for (final at in points) side(at, x)], false),
      limb,
    );
    for (final (x, arm) in [(-1.0, pose.otherArm), (1.0, pose.arm)]) {
      line(x, [pose.hip, pose.knee, pose.foot]);
      line(x, [pose.shoulder, arm.elbow, arm.hand]);
    }
    final torso = Path()
      ..addPolygon([
        side(pose.shoulder, 0.82),
        side(pose.hip, 0.8),
        side(pose.hip, -0.8),
        side(pose.shoulder, -0.82),
      ], true);
    canvas
      ..drawPath(torso, fill)
      ..drawPath(torso, _line(figure.ink, 11))
      ..drawCircle(pose.head, 15.5, fill);
  }

  /// The bar bends more with every plate and with how high it is. Pulled at
  /// without coming off the floor, it bends until its ends are down.
  void _paintBar(Canvas canvas, LifterScene scene) {
    final lift = (LifterScene.onFloor - scene.bar) / 36;
    final hanging = 0.00012 * lift.clamp(0.0, 1.2) * (1 + scene.plates * 2.2);
    final stuck =
        (LifterScene.onFloor - scene.bar) / math.pow(_plateAt(2.4), 2);
    final bend = hanging + (stuck - hanging) * scene.strain;
    double barAt(double x) => scene.bar + bend * x * x;

    final bar = Path()..moveTo(-_barHalf, barAt(-_barHalf));
    for (var x = -_barHalf + 15; x <= _barHalf; x += 15) {
      bar.lineTo(x, barAt(x));
    }
    final fill = Paint()..color = figure.ink;
    canvas
      // Keeps the bar apart from the body behind it.
      ..drawPath(bar, _line(figure.background, 14))
      ..drawPath(bar, _line(figure.ink, 7));

    void onBar(double x, Size size, double radius, Paint paint) => canvas
      ..save()
      ..translate(x, barAt(x))
      ..rotate(math.atan(2 * bend * x))
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: size.width,
            height: size.height,
          ),
          Radius.circular(radius),
        ),
        paint,
      )
      ..restore();

    for (final side in const [-1, 1]) {
      onBar(side * _collar, const Size(6, 18), 2, fill);
      for (var i = 0; i < LifterFigure.plates; i++) {
        final on = _part(scene.plates - i);
        if (on == 0) continue;
        onBar(
          side * (_plateAt(i) + 60 * (1 - on)),
          _plate,
          4,
          Paint()..color = _faded(figure.ink, on),
        );
      }
    }

    for (final (x, arm) in [
      (-1.0, scene.pose.otherArm),
      (1.0, scene.pose.arm),
    ]) {
      final hand = arm.hand.scale(x, 1) + scene.shift;
      final grip = Offset(hand.dx, barAt(hand.dx));
      final holds = _part(1.4 - (hand.dy - grip.dy).abs() / 6);
      if (holds == 0) continue;
      canvas
        ..drawCircle(grip, 8, Paint()..color = _faded(figure.ink, holds))
        ..drawCircle(grip, 8, _line(_faded(figure.background, holds), 2.5));
    }
  }

  void _paintStrain(Canvas canvas, LifterScene scene) {
    final shown = _part(scene.strain * 2 - 1);
    if (shown == 0) return;
    final paint = _line(_faded(figure.ink, shown), 4);
    final head = scene.pose.head + scene.shift;
    for (final (from, to) in const [
      (Offset(-24, 1), Offset(-37, -6)),
      (Offset(24, 1), Offset(37, -6)),
      (Offset(-17, -16), Offset(-25, -28)),
      (Offset(17, -16), Offset(25, -28)),
      (Offset(0, -23), Offset(0, -36)),
    ]) {
      canvas.drawLine(head + from, head + to, paint);
    }
  }

  void _paintWords(Canvas canvas, LifterScene scene, double scale) {
    final numbers = figure.numbers;
    final number = figure.text.copyWith(
      fontSize: 50,
      fontWeight: FontWeight.w800,
      letterSpacing: -2.4,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unit = figure.text.copyWith(
      // A small drawing keeps its words large enough to read.
      fontSize: math.max(13, 11 / scale),
      fontWeight: FontWeight.w500,
    );

    // Both stand on the left: the weight over a bar that is down, the reps
    // under one that is up. The weight waits for a lifter who still has to
    // walk past it.
    final down =
        _part((scene.bar - 120) / 30) * _part((50 - scene.shift.dx.abs()) / 40);
    final up = _part((132 - scene.bar) / 18);
    final weight = numbers.bar + 2 * numbers.plate * scene.plates;
    _write(canvas, '${weight.round()}', const Offset(-148, 104), number, down);
    _write(
      canvas,
      numbers.unit,
      const Offset(-146, 124),
      unit,
      down,
      color: figure.muted,
    );
    if (numbers.reps case final reps?) {
      _write(canvas, '$reps', const Offset(-148, 208), number, up);
      _write(
        canvas,
        reps == 1 ? 'rep' : 'reps',
        const Offset(-146, 227),
        unit,
        up,
        color: figure.muted,
      );
    }

    final (:text, :asks) = figure.motion.word;
    _write(
      canvas,
      text,
      numbers.low ? const Offset(46, 204) : const Offset(57, 92),
      figure.text.copyWith(
        fontSize: math.max(15, 13 / scale),
        fontWeight: FontWeight.w600,
      ),
      numbers.low ? up : 1,
      color: asks ? figure.accent : figure.ink,
    );
  }

  /// Writes [text] with its first letter standing on [at].
  void _write(
    Canvas canvas,
    String text,
    Offset at,
    TextStyle style,
    double opacity, {
    Color? color,
  }) {
    if (text.isEmpty || opacity == 0) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          height: 1,
          fontWeight: bold ? FontWeight.bold : null,
          color: _faded(color ?? figure.ink, opacity),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    painter
      ..paint(canvas, at - Offset(0, baseline))
      ..dispose();
  }

  static Color _faded(Color color, double opacity) =>
      color.withValues(alpha: color.a * _part(opacity));

  @override
  bool shouldRepaint(_LifterPainter old) =>
      old.figure.motion != figure.motion ||
      old.figure.numbers != figure.numbers ||
      old.figure.ink != figure.ink ||
      old.figure.accent != figure.accent ||
      old.figure.text != figure.text ||
      old.bold != bold;
}
