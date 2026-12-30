import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// How much a muscle of a [MuscleMap] stands out.
enum MuscleInk {
  full,
  half,

  /// Trained in the running workout.
  live;

  Color of(BuildContext context) => switch (this) {
    full => context.theme.colors.foreground,
    half => MuscleMap._grey(context.theme.colors, 0.75),
    live => TrackerAccents.of(context).live,
  };
}

/// The body from the front and from the back, to press muscles on: those of
/// [inks] stand out, the others are faint. A finger is wider than a front
/// delt, so a tap beside a muscle takes the nearest one.
class MuscleMap extends StatefulWidget {
  const MuscleMap({
    super.key,
    required this.inks,
    required this.selected,
    required this.valueOf,
    required this.onPress,
    this.ringed,
    this.widest = 132,
  });

  final Map<Muscle, MuscleInk> inks;

  /// The ones a screen reader calls selected.
  final Set<Muscle> selected;

  /// What a screen reader says of a muscle after its name.
  final String? Function(Muscle muscle) valueOf;
  final ValueChanged<Muscle> onPress;

  /// The one with a ring around it.
  final Muscle? ringed;

  /// How wide a side of the body gets at most.
  final double widest;

  static Color _grey(FColors colors, double strength) => Color.alphaBlend(
    colors.mutedForeground.withValues(alpha: strength),
    colors.card,
  );

  @override
  State<MuscleMap> createState() => _MuscleMapState();
}

class _MuscleMapState extends State<MuscleMap>
    with SingleTickerProviderStateMixin {
  static const double _gap = 20;

  late final AnimationController _change = AnimationController(
    vsync: this,
    duration: Motion.state,
    value: 1,
  );

  /// Every muscle's color before the last change, and after it.
  Map<Muscle, Color> _from = const {};
  Map<Muscle, Color> _to = const {};

  /// The one the keyboard is on.
  Muscle? _focused;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _from = _to = _colors();
  }

  @override
  void didUpdateWidget(MuscleMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = _colors();
    if (Muscle.values.every((muscle) => now[muscle] == _to[muscle])) return;
    final way = Motion.enter.transform(_change.value);
    _from = {
      for (final muscle in Muscle.values)
        muscle: Color.lerp(_from[muscle], _to[muscle], way)!,
    };
    _to = now;
    Motion.reduced(context) ? _change.value = 1 : _change.forward(from: 0);
  }

  Map<Muscle, Color> _colors() {
    final idle = MuscleMap._grey(context.theme.colors, 0.28);
    return {
      for (final muscle in Muscle.values)
        muscle: widget.inks[muscle]?.of(context) ?? idle,
    };
  }

  @override
  void dispose() {
    _change.dispose();
    super.dispose();
  }

  void _press(Muscle muscle) {
    Haptics.tick();
    widget.onPress(muscle);
  }

  /// A muscle for a screen reader and the keyboard, over where it is drawn.
  Widget _target(_Side side, Muscle muscle, double scale) {
    final right = side.plates[muscle]!.getBounds();
    return Positioned(
      left: (_Side.half - right.right) * scale,
      top: right.top * scale,
      width: right.right * 2 * scale,
      height: right.height * scale,
      child: Semantics(
        button: true,
        selected: widget.selected.contains(muscle),
        label: muscleLabel(muscle),
        value: widget.valueOf(muscle),
        onTap: () => _press(muscle),
        child: FocusableActionDetector(
          onShowFocusHighlight: (shown) {
            if (shown) {
              setState(() => _focused = muscle);
            } else if (_focused == muscle) {
              setState(() => _focused = null);
            }
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => _press(muscle),
            ),
          },
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  Widget _body(_Side side, double width) {
    final colors = context.theme.colors;
    final scale = width / (_Side.half * 2);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapUp: (tap) {
        final at = tap.localPosition / scale - const Offset(_Side.half, 0);
        if (side.nearest(Offset(at.dx.abs(), at.dy)) case final muscle?) {
          _press(muscle);
        }
      },
      child: CustomPaint(
        size: Size(width, _Side.height * scale),
        painter: _BodyPainter(
          side: side,
          skin: MuscleMap._grey(colors, 0.13),
          from: _from,
          to: _to,
          change: _change,
          ringed: _focused ?? widget.ringed,
          ring: colors.foreground,
          gap: colors.background,
        ),
        child: SizedBox(
          width: width,
          height: _Side.height * scale,
          child: Stack(
            children: <Widget>[
              for (final muscle in side.plates.keys)
                // The forearms are on both sides, and named on one.
                if (side == _Side.front ||
                    !_Side.front.plates.containsKey(muscle))
                  _target(side, muscle, scale),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          widget.widest,
          (constraints.maxWidth - _gap) / 2,
        );
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            _body(_Side.front, width),
            const SizedBox(width: _gap),
            _body(_Side.back, width),
          ],
        );
      },
    ),
  );
}

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.side,
    required this.skin,
    required this.from,
    required this.to,
    required this.change,
    required this.ringed,
    required this.ring,
    required this.gap,
  }) : super(repaint: change);

  final _Side side;
  final Color skin;
  final Map<Muscle, Color> from;
  final Map<Muscle, Color> to;
  final Animation<double> change;
  final Muscle? ringed;
  final Color ring;

  /// Between the ring and its muscle, which can be of one color.
  final Color gap;

  @override
  void paint(Canvas canvas, Size size) {
    final way = Motion.enter.transform(change.value);
    canvas
      ..scale(size.width / (_Side.half * 2))
      ..translate(_Side.half, 0)
      ..drawPath(side.skin, Paint()..color = skin);
    for (final mirror in const [1.0, -1.0]) {
      canvas
        ..save()
        ..scale(mirror, 1);
      Paint inkOf(Muscle muscle) =>
          Paint()..color = Color.lerp(from[muscle], to[muscle], way)!;
      for (final MapEntry(key: muscle, value: plate) in side.plates.entries) {
        if (muscle != ringed) canvas.drawPath(plate, inkOf(muscle));
      }
      // Last, over its neighbours.
      if (side.plates[ringed] case final plate?) {
        for (final (color, width) in [(ring, 5.2), (gap, 2.4)]) {
          canvas.drawPath(
            plate,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = width,
          );
        }
        canvas.drawPath(plate, inkOf(ringed!));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BodyPainter oldDelegate) =>
      side != oldDelegate.side ||
      skin != oldDelegate.skin ||
      from != oldDelegate.from ||
      to != oldDelegate.to ||
      ringed != oldDelegate.ringed ||
      ring != oldDelegate.ring ||
      gap != oldDelegate.gap;
}

/// A side of the body. Only its right half is written down, with the spine at
/// x 0: the other half is its mirror. Each path is written as in an SVG, with
/// only absolute M, L, C and Z.
class _Side {
  _Side({required String skin, required Map<Muscle, String> plates})
    : skin = _whole(_pathOf(skin)),
      plates = {
        for (final MapEntry(:key, :value) in plates.entries)
          key: _pathOf(value),
      };

  /// Both halves, as one shape: drawn apart, a line shows between them.
  final Path skin;

  /// The right half of each muscle.
  final Map<Muscle, Path> plates;

  static const double half = 54;
  static const double height = 239;

  /// How far beside a muscle a tap still takes it.
  static const double _reach = 16;

  /// Points along each muscle's outline.
  late final Map<Muscle, List<Offset>> _outlines = {
    for (final MapEntry(key: muscle, value: plate) in plates.entries)
      muscle: [
        for (final line in plate.computeMetrics())
          for (var d = 0.0; d < line.length; d += 2)
            line.getTangentForOffset(d)!.position,
      ],
  };

  Muscle? nearest(Offset point) {
    for (final MapEntry(key: muscle, value: plate) in plates.entries) {
      if (plate.contains(point)) return muscle;
    }
    Muscle? best;
    var closest = _reach;
    for (final MapEntry(key: muscle, value: outline) in _outlines.entries) {
      for (final on in outline) {
        final away = (on - point).distance;
        if (away >= closest) continue;
        closest = away;
        best = muscle;
      }
    }
    return best;
  }

  static Path _whole(Path right) => Path()
    ..addPath(right, Offset.zero)
    ..addPath(
      right,
      Offset.zero,
      matrix4: Matrix4.diagonal3Values(-1, 1, 1).storage,
    );

  static Path _pathOf(String text) {
    final path = Path();
    for (final step in RegExp('([MLCZ])([^MLCZ]*)').allMatches(text)) {
      final at = [
        for (final number in RegExp(r'-?[\d.]+').allMatches(step[2]!))
          double.parse(number[0]!),
      ];
      switch (step[1]) {
        case 'M':
          path.moveTo(at[0], at[1]);
        case 'L':
          path.lineTo(at[0], at[1]);
        case 'C':
          for (var i = 0; i < at.length; i += 6) {
            path.cubicTo(
              at[i],
              at[i + 1],
              at[i + 2],
              at[i + 3],
              at[i + 4],
              at[i + 5],
            );
          }
        case 'Z':
          path.close();
      }
    }
    return path;
  }

  static final front = _Side(
    skin:
        'M0,1 C6,1 10,5.5 10,13 C10,19 8,24 5.6,26.6 L5.8,32 C9,35.5 16,36.4 '
        '22,36.8 C30,37.4 35,43 35.4,52 C35.7,58 36.4,62 38,68 C39.6,74 '
        '39.8,80 39.8,86 C43.4,93 46.4,104 48,115 C50.5,118 52.6,123 52.4,127 '
        'C52.2,132 50,137 47.4,137.4 C44.4,137.6 42.6,131 42,126 C41.6,122 '
        '41.6,119 41.8,117 C37,109 31.6,99 29.6,88 C27,81 25,73 24,64 C23.4,74 '
        '21.6,83 19.6,91 C19.4,98 21,104 22.4,110 C26.4,124 27,146 22.6,166 '
        'C24.4,176 24.4,188 21.4,199 C19.6,208 18.6,216 18.4,222 C19.4,226 '
        '22.6,230 24.4,234 C24.8,237 20,238 15,237.4 C10.6,237 9.2,233 9.6,227 '
        'C9.8,223 9.8,219 9.4,214 C7.4,204 5.8,192 6.4,181 C6.6,175 7,171 '
        '6.6,166 C4.6,152 2.4,138 1,124 L0,123 Z',
    plates: {
      Muscle.upperChest:
          'M1,42.4 C6,40.4 13,39.6 19.4,39.4 C20.4,41 20.6,43 20.2,45 C15,48.4 '
          '8,50.4 1,50.8 Z',
      Muscle.chest:
          'M1,52.8 C8.4,52.4 15.4,50.2 21,46.8 C23.4,50.4 24,55 22.4,59 '
          'C19.6,64.6 9,67 1,63.4 Z',
      Muscle.frontDelts:
          'M21.4,39.2 C24.6,39 27,39.6 28.4,41 C29.6,46 28.6,52.6 26,58 '
          'C25.4,53 23.6,47.4 21.8,44.6 C22.2,42.6 22,40.8 21.4,39.2 Z',
      Muscle.sideDelts:
          'M30.2,41.6 C33.2,44 34.2,48.4 34.2,53 C34.2,57 33.8,60.6 32.6,63.4 '
          'C30.6,62.8 28.4,61.2 27.2,59.4 C30,53.6 31,47.4 30.2,41.6 Z',
      Muscle.biceps:
          'M25.6,60.6 C27.4,63 30.4,65 33.2,65.4 C36,71 37.6,78 37.4,84.4 '
          'C35.4,87 32.4,87 30.8,85.2 C28,78 26,69 25.6,60.6 Z',
      Muscle.forearms:
          'M31.2,88 C33.4,89.4 36.8,89 38.8,87 C42.4,94 45,104.4 46.6,115 '
          'C45.6,117 43.8,117.2 42.6,116.4 C37.6,108.4 33,98.6 31.2,88 Z',
      Muscle.abdominals:
          'M1,67 C4,68 7.4,67.8 10,67 L10,75 C7,76 4,76 1,75.6 Z M1,77.4 '
          'C4,77.8 7,77.6 10,76.8 L10,85 C7,85.8 4,85.8 1,85.6 Z M1,87.4 '
          'C4,87.6 7,87.4 10,86.8 L10.2,97 C7,97.6 4,97.6 1,97.6 Z M1,99.4 '
          'C4,99.6 7,99.4 10.4,98.8 C10.6,106 8.6,113.6 5,118.6 C3.6,120 '
          '2,120.6 1,120.6 Z',
      Muscle.obliques:
          'M12,66.6 C16,65.6 19.6,63.8 22.4,61.4 C22.2,72 20.4,82 17.8,91.4 '
          'C17.6,98 18.8,103.6 20,108.4 C17,109.6 13.6,112 10.6,115.4 '
          'C12.2,110 12.4,104 12.2,97 Z',
      Muscle.adductors:
          'M2.8,122.4 C5.4,121.4 7.8,119 9.4,116.4 C8.8,126 9,138 9.2,150 '
          'C6.6,146 4.2,134 2.8,122.4 Z',
      Muscle.quadriceps:
          'M20.6,110.2 C22.2,116 23.4,123 23.8,130 C20.6,124 16.6,118.6 '
          '13,115.4 C15.4,113 18,111.2 20.6,110.2 Z M11.4,116.8 C16.6,121.4 '
          '21,128.6 23.8,136 C24,146 22.8,156 20.6,164.6 C19.6,166.6 '
          '17.8,166.6 17.4,164.6 C17.4,148 15.4,131.6 11.2,118.4 Z M10.8,124 '
          'C14,136 15.6,150 15.6,165 C13.8,169.6 9.4,169.4 8.4,165.4 C9.6,163 '
          '10.8,158 11,152 C10.8,143 10.6,133 10.8,124 Z',
    },
  );

  static final back = _Side(
    skin:
        'M0,1 C6,1 10,5.5 10,13 C10,19 8,24 5.6,26.6 L5.8,32 C9,35.5 16,36.4 '
        '22,36.8 C30,37.4 35,43 35.4,52 C35.7,58 36.4,62 38,68 C39.6,74 '
        '39.8,80 39.8,86 C43.4,93 46.4,104 48,115 C50.5,118 52.6,123 52.4,127 '
        'C52.2,132 50,137 47.4,137.4 C44.4,137.6 42.6,131 42,126 C41.6,122 '
        '41.6,119 41.8,117 C37,109 31.6,99 29.6,88 C27,81 25,73 24,64 C23.4,74 '
        '21.6,83 19.6,91 C19.4,98 21,104 22.8,110 C26.4,124 26.6,146 22.6,166 '
        'C25,176 24.8,190 21.6,201 C19.8,210 18.8,217 18.6,222 C19.4,226 '
        '21.6,230 22.4,234 C22.6,237 18,238 14.4,237.4 C10.6,237 9.2,233 '
        '9.6,227 C9.8,223 9.8,219 9.4,214 C7.4,204 5.4,192 6,181 C6.4,175 '
        '7,171 6.6,166 C4.6,152 2.4,138 1,126 L0,125 Z',
    plates: {
      Muscle.traps:
          'M.8,28.6 L4.2,29.6 C5.4,34.6 11.6,37.8 19.4,38.8 C17.4,42 14.4,45.4 '
          '11.6,48.4 C8.4,54 6,63 4.6,72 L.8,79 Z',
      Muscle.rearDelts:
          'M21.4,38.8 C28.4,38.6 33.6,43.6 34.2,52 C34.4,56.4 33.8,60.6 '
          '32.6,63.4 C29.6,57.6 23.6,52 14.6,48 C17.4,45.2 19.8,42 21.4,38.8 Z',
      Muscle.lats:
          'M13,50 C18.6,52.4 22.6,55.4 24.8,59 C24.2,70 21.6,81 18.4,89.6 '
          'C13.6,89.2 8.6,83 6,74.6 C7.2,65 9.4,56 13,50 Z',
      Muscle.lowerBack:
          'M4.8,76.6 C7.4,84.6 12.4,90.8 17.8,91.6 C17.6,95 18,98.4 18.8,101.6 '
          'C12,102.6 5.6,106.4 .8,111.4 L.8,82.6 Z',
      Muscle.triceps:
          'M26.4,61 C28.8,62.4 31,64 33,66 C36,71.6 37.6,78 37.4,84.4 C35.4,87 '
          '32.4,87 30.8,85.2 C28.2,78 26.6,69 26.4,61 Z',
      Muscle.forearms:
          'M31.2,88 C33.4,89.4 36.8,89 38.8,87 C42.4,94 45,104.4 46.6,115 '
          'C45.6,117 43.8,117.2 42.6,116.4 C37.6,108.4 33,98.6 31.2,88 Z',
      Muscle.glutes:
          'M.8,114 C5.8,108 12.6,104.2 19.4,103.6 C22.6,110.4 24,118.4 '
          '23.2,125.4 C18.6,131.4 6.4,131.8 .8,126 Z',
      Muscle.hamstrings:
          'M2.6,130 C6,132 9.4,132.8 12.6,132.4 C13,144 13,156 12.4,167.4 '
          'C10.6,170 8.8,168.8 8.2,165.6 C5.8,154 3.8,142 2.6,130 Z '
          'M14.4,132.2 C17.8,131.6 20.8,130 23.2,127.8 C24.4,140 23.4,154 '
          '20.8,166.4 C19.4,169.6 16.8,169.6 14.2,167.4 C14.8,156 14.8,144 '
          '14.4,132.2 Z',
      Muscle.gastroc:
          'M8,171.4 C9.8,172 11.8,171.4 13.4,170 L13.6,196.4 C11.8,200 '
          '9.6,199.4 9,196.4 C7.2,188 6.8,179 8,171.4 Z M15.2,170 C17,171.2 '
          '19.4,171.4 21.4,170.6 C23.6,179 23,189 20.4,197.6 C18.6,200.6 '
          '16.2,199.6 15.4,196.4 Z',
      Muscle.soleus:
          'M9.8,201.4 C11.6,202 13.4,200.8 14.5,198.6 C15.8,201 18,202.2 '
          '19.6,201.4 C18.4,207.6 17.4,213.4 17,219 L11.4,219 C11.2,213 '
          '10.6,207 9.8,201.4 Z',
    },
  );
}
