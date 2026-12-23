/// Saved exercises keep a muscle by its place in this list, and backups and
/// shared splits by its name: add new ones at the end, rename none.
enum Muscle {
  abdominals(scientificName: 'abdominals'),
  obliques(scientificName: 'obliques'),
  biceps(scientificName: 'biceps brachii'),
  triceps(scientificName: 'triceps brachii'),
  frontDelts(scientificName: 'anterior deltoid'),
  sideDelts(scientificName: 'medial deltoid'),
  rearDelts(scientificName: 'posterior deltoid'),
  lowerBack(scientificName: 'erector spinae'),
  lats(scientificName: 'latissimus dorsi'),
  traps(scientificName: 'trapezius'),

  /// The middle of the chest; [upperChest] is on its own.
  chest(scientificName: 'middle pectoralis major'),
  glutes(scientificName: 'glutaeus maximus'),
  gastroc(scientificName: 'gastrocnemius'),
  soleus(scientificName: 'soleus'),
  hamstrings(scientificName: 'hamstrings'),
  quadriceps(scientificName: 'quadriceps'),
  adductors(scientificName: 'hip adductors'),
  forearms(scientificName: 'forearm flexors and extensors'),
  upperChest(scientificName: 'upper pectoralis major');

  const Muscle({required this.scientificName});

  final String scientificName;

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
