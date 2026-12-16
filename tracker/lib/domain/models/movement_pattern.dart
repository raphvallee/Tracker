import 'muscle.dart';

/// What a movement does, whichever exercise does it: a split day can plan
/// one in place of a fixed exercise, and an exercise says which ones it
/// fits. Stored by name, so the order here is only the order they are
/// listed in.
enum MovementPattern {
  chestPress('Chest press', MuscleGroup.chest),
  chestFly('Chest fly', MuscleGroup.chest),
  row('Back row', MuscleGroup.back),
  verticalPull('Vertical pull', MuscleGroup.back),
  straightArmPulldown('Straight-arm pulldown', MuscleGroup.back),
  shrug('Shrug', MuscleGroup.back),
  backExtension('Back extension', MuscleGroup.back),
  squat('Squat', MuscleGroup.legs),
  hipHinge('Hip hinge', MuscleGroup.legs),
  kneeFlexion('Knee flexion', MuscleGroup.legs),
  kneeExtension('Knee extension', MuscleGroup.legs),
  straightLegCalfRaise('Straight-leg calf raise', MuscleGroup.legs),
  bentLegCalfRaise('Bent-leg calf raise', MuscleGroup.legs),
  lunge('Lunge', MuscleGroup.legs),
  hipThrust('Hip thrust', MuscleGroup.legs),
  hipAbduction('Hip abduction', MuscleGroup.legs),
  hipAdduction('Hip adduction', MuscleGroup.legs),
  shoulderPress('Shoulder press', MuscleGroup.shoulders),
  lateralRaise('Lateral raise', MuscleGroup.shoulders),
  rearDeltFly('Rear delt fly', MuscleGroup.shoulders),
  bicepsCurl('Biceps curl', MuscleGroup.arms),
  tricepsExtension('Triceps extension', MuscleGroup.arms),
  coreFlexion('Core flexion', MuscleGroup.abdominals),
  coreRotation('Core rotation', MuscleGroup.abdominals),
  coreStability('Core stability', MuscleGroup.abdominals);

  const MovementPattern(this.label, this.group);

  final String label;

  /// Where it is listed.
  final MuscleGroup group;

  /// [label] inside a sentence: "knee flexion".
  String get inSentence => '${label[0].toLowerCase()}${label.substring(1)}';
}
