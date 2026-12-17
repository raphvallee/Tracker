import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/movement_picks.dart';

Exercise _exercise(int id, String title, MovementPattern pattern) => Exercise(
  title: title,
  primaryMuscle: const [],
  equipment: const [],
  movementPatterns: [pattern],
)..id = id;

WorkoutSession _session(int day, List<int> ids) => WorkoutSession(
  startTime: DateTime(2026, 11, day),
  sets: [for (final id in ids) WorkoutSet(exerciseId: id)],
);

void main() {
  test('the most done lately come first, then the latest, then A to Z', () {
    const squat = MovementPattern.squat;
    final picks = movementPicks(
      squat,
      library: [
        _exercise(1, 'Front Squat', squat),
        _exercise(2, 'Belt Squat', squat),
        _exercise(3, 'Goblet Squat', squat),
        _exercise(4, 'Squat', squat),
        _exercise(5, 'Leg Press', squat),
        _exercise(6, 'Leg Extension', MovementPattern.kneeExtension),
      ],
      recent: [
        // Many sets in one workout count once.
        _session(9, [4, 4, 4, 4, 6]),
        _session(7, [5]),
        _session(5, [5, 6]),
      ],
      lastDone: {
        3: DateTime(2026, 3),
        4: DateTime(2026, 11, 9),
        5: DateTime(2026, 11, 7),
      },
    );
    expect(picks.map((e) => e.title), [
      'Leg Press',
      'Squat',
      'Goblet Squat',
      'Belt Squat',
      'Front Squat',
    ]);
  });

  test('a swap offers the same movement, but for what the gym lacks', () {
    const press = MovementPattern.chestPress;
    final machine = _exercise(1, 'Machine Chest Press', press);
    final picks = swapPicks(
      machine,
      library: [
        machine,
        _exercise(2, 'Bench Press', press),
        _exercise(3, 'Dips', press),
        _exercise(4, 'Smith Press', press),
        _exercise(5, 'Pec Deck', MovementPattern.chestFly),
      ],
      recent: [
        _session(9, [3, 4, 5]),
      ],
      unavailable: {1, 4},
    );
    expect(picks.map((e) => e.title), ['Dips', 'Bench Press']);
  });

  test('a day never gets the same replacement twice', () {
    const press = MovementPattern.chestPress;
    final bench = _exercise(3, 'Bench Press', press);
    final dips = _exercise(4, 'Dips', press);
    final picks = {
      1: [bench, dips],
      2: [bench, dips],
    };
    Map<int, int> swaps(List<int> plan, [Map<int, Exercise>? chosen]) =>
        suggestedSwaps(
          plan: plan,
          picks: picks,
          chosen: chosen ?? const {},
        ).map((id, exercise) => MapEntry(id, exercise.id));
    expect(swaps([1, 2]), {1: 3, 2: 4});
    expect(swaps([1, 2, 3]), {1: 4}, reason: 'bench is planned already');
    expect(swaps([1, 2], {2: bench}), {1: 4, 2: 3}, reason: 'a choice wins');
  });
}
