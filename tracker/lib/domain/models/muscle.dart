/// Saved exercises keep a muscle by its place in this list, and backups and
/// shared splits by its name: add new ones at the end, rename none.
enum Muscle {
  abdominals,
  obliques,
  biceps,
  triceps,
  frontDelts,
  sideDelts,
  rearDelts,
  lowerBack,
  lats,
  traps,

  /// The middle of the chest; [upperChest] is on its own.
  chest,
  glutes,
  gastroc,
  soleus,
  hamstrings,
  quadriceps,
  adductors,
  forearms,
  upperChest;

  /// Each muscle's group, in the order a group's muscles are listed.
  static final Map<Muscle, MuscleGroup> muscleToGroup = {
    Muscle.abdominals: MuscleGroup.abdominals,
    Muscle.obliques: MuscleGroup.abdominals,
    Muscle.biceps: MuscleGroup.arms,
    Muscle.triceps: MuscleGroup.arms,
    Muscle.forearms: MuscleGroup.arms,
    Muscle.frontDelts: MuscleGroup.shoulders,
    Muscle.sideDelts: MuscleGroup.shoulders,
    Muscle.rearDelts: MuscleGroup.shoulders,
    Muscle.lowerBack: MuscleGroup.back,
    Muscle.lats: MuscleGroup.back,
    Muscle.traps: MuscleGroup.back,
    Muscle.upperChest: MuscleGroup.chest,
    Muscle.chest: MuscleGroup.chest,
    Muscle.glutes: MuscleGroup.legs,
    Muscle.gastroc: MuscleGroup.legs,
    Muscle.soleus: MuscleGroup.legs,
    Muscle.hamstrings: MuscleGroup.legs,
    Muscle.quadriceps: MuscleGroup.legs,
    Muscle.adductors: MuscleGroup.legs,
  };
}

enum MuscleGroup { abdominals, arms, shoulders, back, legs, chest }
