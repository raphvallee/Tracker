import 'muscle.dart';

/// What a movement does, whichever exercise does it: a split day can plan
/// one in place of a fixed exercise, and an exercise says which ones it
/// fits. Stored by name, so the order here is only the order they are
/// listed in.
enum MovementPattern {
  chestPress(
    'Chest press',
    MuscleGroup.chest,
    primary: [Muscle.chest],
    secondary: [Muscle.upperChest, Muscle.triceps, Muscle.frontDelts],
  ),
  chestFly(
    'Chest fly',
    MuscleGroup.chest,
    primary: [Muscle.chest],
    secondary: [Muscle.upperChest],
  ),
  row(
    'Back row',
    MuscleGroup.back,
    primary: [Muscle.lats],
    secondary: [Muscle.biceps, Muscle.rearDelts],
  ),
  verticalPull(
    'Vertical pull',
    MuscleGroup.back,
    primary: [Muscle.lats],
    secondary: [Muscle.biceps],
  ),
  straightArmPulldown(
    'Straight-arm pulldown',
    MuscleGroup.back,
    primary: [Muscle.lats],
  ),
  shrug('Shrug', MuscleGroup.back, primary: [Muscle.traps]),
  backExtension(
    'Back extension',
    MuscleGroup.back,
    primary: [Muscle.lowerBack],
    secondary: [Muscle.glutes, Muscle.hamstrings],
  ),
  squat(
    'Squat',
    MuscleGroup.legs,
    primary: [Muscle.quadriceps],
    secondary: [Muscle.glutes],
  ),
  hipHinge(
    'Hip hinge',
    MuscleGroup.legs,
    primary: [Muscle.hamstrings],
    secondary: [Muscle.glutes, Muscle.lowerBack],
  ),
  kneeFlexion('Knee flexion', MuscleGroup.legs, primary: [Muscle.hamstrings]),
  kneeExtension(
    'Knee extension',
    MuscleGroup.legs,
    primary: [Muscle.quadriceps],
  ),
  straightLegCalfRaise(
    'Straight-leg calf raise',
    MuscleGroup.legs,
    primary: [Muscle.gastroc],
    secondary: [Muscle.soleus],
  ),
  bentLegCalfRaise(
    'Bent-leg calf raise',
    MuscleGroup.legs,
    primary: [Muscle.soleus],
  ),
  lunge(
    'Lunge',
    MuscleGroup.legs,
    primary: [Muscle.quadriceps, Muscle.glutes],
    secondary: [Muscle.hamstrings],
  ),
  hipThrust(
    'Hip thrust',
    MuscleGroup.legs,
    primary: [Muscle.glutes],
    secondary: [Muscle.hamstrings],
  ),
  hipAbduction('Hip abduction', MuscleGroup.legs, primary: [Muscle.glutes]),
  hipAdduction('Hip adduction', MuscleGroup.legs, primary: [Muscle.adductors]),
  shoulderPress(
    'Shoulder press',
    MuscleGroup.shoulders,
    primary: [Muscle.frontDelts, Muscle.sideDelts],
    secondary: [Muscle.triceps],
  ),
  lateralRaise(
    'Lateral raise',
    MuscleGroup.shoulders,
    primary: [Muscle.sideDelts],
  ),
  rearDeltFly(
    'Rear delt fly',
    MuscleGroup.shoulders,
    primary: [Muscle.rearDelts],
  ),
  bicepsCurl('Biceps curl', MuscleGroup.arms, primary: [Muscle.biceps]),
  tricepsExtension(
    'Triceps extension',
    MuscleGroup.arms,
    primary: [Muscle.triceps],
  ),
  coreFlexion(
    'Core flexion',
    MuscleGroup.abdominals,
    primary: [Muscle.abdominals],
  ),
  coreRotation(
    'Core rotation',
    MuscleGroup.abdominals,
    primary: [Muscle.obliques],
    secondary: [Muscle.abdominals],
  ),
  coreStability(
    'Core stability',
    MuscleGroup.abdominals,
    primary: [Muscle.abdominals],
    secondary: [Muscle.obliques],
  );

  const MovementPattern(
    this.label,
    this.group, {
    required this.primary,
    this.secondary = const [],
  });

  final String label;

  /// Where it is listed.
  final MuscleGroup group;

  /// The muscles most exercises for it work, what a new exercise starts with.
  final List<Muscle> primary;
  final List<Muscle> secondary;

  /// [label] inside a sentence: "knee flexion".
  String get inSentence => '${label[0].toLowerCase()}${label.substring(1)}';
}

/// The muscles [movements] work together. One that is primary in any of them
/// is not secondary too.
({Set<Muscle> primary, Set<Muscle> secondary}) musclesWorkedBy(
  Iterable<MovementPattern> movements,
) {
  final primary = {for (final m in movements) ...m.primary};
  return (
    primary: primary,
    secondary: {for (final m in movements) ...m.secondary}.difference(primary),
  );
}

/// Every movement, the likely ones first: those [picked], then those that
/// train [muscles], then those listed beside them.
List<MovementPattern> movementsNear(
  Iterable<MovementPattern> picked,
  Set<Muscle> muscles,
) {
  final groups = {
    for (final movement in picked) movement.group,
    for (final muscle in muscles) Muscle.muscleToGroup[muscle],
  };
  int nearness(MovementPattern movement) => picked.contains(movement)
      ? 3
      : movement.primary.any(muscles.contains)
      ? 2
      : groups.contains(movement.group)
      ? 1
      : 0;
  return [
    for (var near = 3; near >= 0; near--)
      for (final movement in MovementPattern.values)
        if (nearness(movement) == near) movement,
  ];
}
