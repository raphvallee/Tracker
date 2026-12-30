import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:tracker/ui/welcome/widgets/lifter.dart';

const LifterArm _hanging = (elbow: Offset(28, 137), hand: Offset(27, 163));
const LifterArm _onHip = (elbow: Offset(46, 135), hand: Offset(14, 157));

LifterPose _upright(LifterArm arm, [LifterArm? otherArm]) => LifterPose(
  head: const Offset(0, 77),
  shoulder: const Offset(22, 110),
  hip: const Offset(9, 160),
  knee: const Offset(13, 196),
  foot: const Offset(16, 231),
  arm: arm,
  otherArm: otherArm,
);

final _standing = _upright(_hanging);
final _waving = _upright((
  elbow: const Offset(46, 104),
  hand: const Offset(58, 74),
), _hanging);
final _wavingBack = _upright((
  elbow: const Offset(46, 104),
  hand: const Offset(42, 70),
), _hanging);
final _thinking = _upright((
  elbow: const Offset(47, 98),
  hand: const Offset(20, 66),
), _onHip);
final _handsOnHips = _upright(_onHip);
final _shrugging = _upright((
  elbow: const Offset(40, 136),
  hand: const Offset(56, 118),
));

const _bent = LifterPose(
  head: Offset(0, 114),
  shoulder: Offset(23, 147),
  hip: Offset(12, 181),
  knee: Offset(32, 195),
  foot: Offset(19, 231),
  arm: (elbow: Offset(30, 171), hand: Offset(31, 196)),
);
const _pulling = LifterPose(
  head: Offset(0, 101),
  shoulder: Offset(24, 135),
  hip: Offset(14, 176),
  knee: Offset(28, 197),
  foot: Offset(20, 231),
  arm: (elbow: Offset(28, 166), hand: Offset(31, 191)),
);

LifterScene _down(LifterPose pose, double plates) =>
    LifterScene(pose, plates: plates);

LifterScene _grip(double plates) => _down(_bent, plates);

LifterScene _atHips(double plates) => LifterScene(
  _upright((elbow: const Offset(28, 135), hand: const Offset(31, 160))),
  bar: 160,
  plates: plates,
);

LifterScene _atChest(double plates) => LifterScene(
  _upright((elbow: const Offset(47, 132), hand: const Offset(33, 108))),
  bar: 108,
  plates: plates,
);

LifterScene _overhead(double plates) => LifterScene(
  _upright((elbow: const Offset(41, 83), hand: const Offset(33, 52))),
  bar: 52,
  plates: plates,
);

final _inOneHand = LifterScene(
  _upright((elbow: const Offset(39, 83), hand: const Offset(15, 50)), _onHip),
  bar: 50,
);

/// What the lifter does in the welcome guide: where each step leaves them, and
/// the moves that lead there.
abstract final class LifterMoves {
  /// Off to the side, before they walk in.
  static final LifterScene offStage = LifterScene(
    _standing,
    shift: const Offset(-250, 0),
  );

  static final LifterScene hi = _down(_waving, 0);

  /// Wondering, with [plates] on the bar in front of them.
  static LifterScene wondering(int plates) =>
      _down(_thinking, plates.toDouble());

  static final LifterScene ready = _atChest(1);
  static final LifterScene resting = _down(_handsOnHips, 2);
  static final LifterScene gaveUp = _down(_shrugging, 4);

  static List<LifterMove> walkIn() => [
    LifterMove(
      _down(_standing, 0),
      900,
      sway: (scene, at) {
        final bob = 6 * math.sin(at * math.pi * 4).abs() * (1 - at * 0.4);
        return scene.copyWith(shift: scene.shift - Offset(0, bob));
      },
    ),
    ...wave(),
  ];

  static List<LifterMove> wave() => [
    LifterMove(hi, 240),
    for (var i = 0; i < 3; i++) ...[
      LifterMove(_down(_wavingBack, 0), 150, curve: Curves.easeInOutCubic),
      LifterMove(hi, 150, curve: Curves.easeInOutCubic),
    ],
  ];

  /// The empty bar goes up in one hand. [plates] are on it once it is back
  /// down.
  static List<LifterMove> liftEmpty(LifterMotion motion, int plates) => [
    LifterMove(_grip(0), 220),
    LifterMove(_atChest(0), 260),
    LifterMove(_inOneHand, 240),
    LifterMove(_inOneHand, 700, onStart: () => motion.say('Easy.')),
    LifterMove(_atChest(0), 220, onStart: () => motion.say('')),
    LifterMove(_grip(0), 240, curve: Curves.easeInQuad),
    LifterMove(wondering(plates), 280),
  ];

  /// The plate that is on comes off, if there is one, and the other goes on.
  static List<LifterMove> changePlate(LifterScene from) => [
    if (from.plates > 0)
      LifterMove(wondering(0), 170, curve: Curves.easeInCubic),
    LifterMove(wondering(1), 340),
  ];

  static List<LifterMove> toChest() => [
    LifterMove(_grip(1), 240),
    LifterMove(_atHips(1), 220),
    LifterMove(ready, 260),
  ];

  /// One rep. Each one takes a little longer than the last.
  static List<LifterMove> rep(int reps) => [
    LifterMove(_overhead(1), math.min(480, 210 + reps * 20)),
    LifterMove(ready, 260, curve: Curves.easeInQuad),
  ];

  /// Puts the bar down and gets their breath back. Then they stand still:
  /// nothing on this page moves forever.
  static List<LifterMove> rest() {
    final breath = resting.copyWith(
      pose: resting.pose.nudged(
        const Offset(0, -4),
        chest: const Offset(0, -4),
      ),
    );
    return [
      LifterMove(_grip(1), 420, curve: Curves.easeInOutCubic),
      LifterMove(_down(_handsOnHips, 1), 260),
      LifterMove(resting, 380),
      for (var i = 0; i < 4; i++) ...[
        LifterMove(breath, 850, curve: Curves.easeInOutCubic),
        LifterMove(resting, 1050, curve: Curves.easeInOutCubic),
      ],
    ];
  }

  /// Three plates: off the floor, but not for long.
  static List<LifterMove> liftHeavy(LifterMotion motion) {
    LifterScene Function(LifterScene, double) shaking(double by) =>
        (scene, at) {
          final x = by * math.sin(at * 70) * (1 - (at - 0.6).abs());
          return scene.copyWith(
            pose: scene.pose.nudged(Offset(x * 0.6, 0)),
            shift: scene.shift + Offset(x, 0),
          );
        };
    return [
      LifterMove(_grip(3), 540),
      LifterMove(
        _atHips(3),
        1050,
        curve: Curves.easeInOutCubic,
        sway: shaking(2.2),
      ),
      LifterMove(
        _atHips(3),
        420,
        sway: shaking(1.6),
        onStart: () => motion.say('Heavy.'),
      ),
      LifterMove(_grip(3), 300, curve: Curves.easeInQuad),
      LifterMove(_grip(3), 250),
      LifterMove(wondering(3), 320, onStart: () => motion.say('')),
    ];
  }

  /// Four plates: they stay where they are. [onFail] is called as the lifter
  /// lets go, [onRested] once they could try again.
  static List<LifterMove> failToLift({
    required bool arriving,
    required VoidCallback onFail,
    required VoidCallback onRested,
  }) {
    final pull = LifterScene(_pulling, bar: 189, plates: 4, strain: 1);
    return [
      LifterMove(_grip(4), arriving ? 460 : 240),
      if (arriving) LifterMove(_grip(4), 260),
      LifterMove(pull, 260),
      LifterMove(
        pull,
        900,
        sway: (scene, at) {
          final x = 1.8 * math.sin(at * 80);
          final y = 0.9 * math.sin(at * 63);
          return scene.copyWith(
            pose: scene.pose.nudged(Offset(x * 0.8, y)),
            shift: Offset(x, 0),
          );
        },
      ),
      LifterMove(_grip(4), 200, curve: Curves.easeInQuad),
      LifterMove(gaveUp, 260, onStart: onFail),
      LifterMove(gaveUp, 1500),
      LifterMove(gaveUp, 0, onStart: onRested),
    ];
  }
}
