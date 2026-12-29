import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';

/// A split whose days plan movements: ready to train, the exercises chosen
/// at each workout.
class MovementSplitTemplate {
  const MovementSplitTemplate({required this.title, required this.days});

  final String title;
  final List<(String, List<MovementPattern>)> days;

  /// The days, each movement planning three sets of [target].
  List<WorkoutSplitDay> createDays(SetTarget target) => [
    for (final (i, (title, patterns)) in days.indexed)
      WorkoutSplitDay(
        title: title,
        order: i,
        exercises: [
          for (final (j, pattern) in patterns.indexed)
            ExerciseItem(
              pattern: pattern,
              order: j,
              sets: [for (var k = 0; k < 3; k++) target.toPlanned(k)],
            ),
        ],
      ),
  ];
}

/// In the order the new split sheet lists them.
const movementSplitTemplates = <MovementSplitTemplate>[
  MovementSplitTemplate(
    title: 'Push Pull Legs',
    days: [
      (
        'Push',
        [
          MovementPattern.chestPress,
          MovementPattern.shoulderPress,
          MovementPattern.chestFly,
          MovementPattern.lateralRaise,
          MovementPattern.tricepsExtension,
        ],
      ),
      (
        'Pull',
        [
          MovementPattern.row,
          MovementPattern.verticalPull,
          MovementPattern.rearDeltFly,
          MovementPattern.bicepsCurl,
        ],
      ),
      (
        'Legs',
        [
          MovementPattern.squat,
          MovementPattern.hipHinge,
          MovementPattern.kneeFlexion,
          MovementPattern.kneeExtension,
          MovementPattern.straightLegCalfRaise,
        ],
      ),
    ],
  ),
  MovementSplitTemplate(
    title: 'Upper Lower',
    days: [
      (
        'Upper',
        [
          MovementPattern.chestPress,
          MovementPattern.row,
          MovementPattern.shoulderPress,
          MovementPattern.verticalPull,
          MovementPattern.chestFly,
        ],
      ),
      (
        'Lower',
        [
          MovementPattern.squat,
          MovementPattern.hipHinge,
          MovementPattern.kneeFlexion,
          MovementPattern.kneeExtension,
          MovementPattern.straightLegCalfRaise,
        ],
      ),
    ],
  ),
  MovementSplitTemplate(
    title: 'Full Body',
    days: [
      (
        'Full Body',
        [
          MovementPattern.squat,
          MovementPattern.chestPress,
          MovementPattern.row,
          MovementPattern.hipHinge,
          MovementPattern.shoulderPress,
          MovementPattern.verticalPull,
        ],
      ),
    ],
  ),
  MovementSplitTemplate(
    title: 'Bro Split',
    days: [
      (
        'Chest',
        [
          MovementPattern.chestPress,
          MovementPattern.chestFly,
          MovementPattern.tricepsExtension,
        ],
      ),
      (
        'Back',
        [
          MovementPattern.row,
          MovementPattern.verticalPull,
          MovementPattern.straightArmPulldown,
          MovementPattern.bicepsCurl,
        ],
      ),
      (
        'Legs',
        [
          MovementPattern.squat,
          MovementPattern.hipHinge,
          MovementPattern.kneeFlexion,
          MovementPattern.kneeExtension,
          MovementPattern.straightLegCalfRaise,
        ],
      ),
    ],
  ),
];
