import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/ui/splits/widgets/set_grid.dart';

void main() {
  testWidgets('a held set goes in the bin or to another place', (tester) async {
    var sets = [for (var reps = 1; reps <= 6; reps++) SetTarget(reps)];
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FTheme(
          data: FTheme.neutral.light.touch,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              // Five to a row: the sixth set and the bin are on the second.
              width: 270,
              child: StatefulBuilder(
                builder: (context, setState) {
                  void edit(ExerciseDraft Function(ExerciseDraft) change) =>
                      setState(
                        () => sets = change(
                          ExerciseDraft(exerciseId: 1, sets: sets),
                        ).sets,
                      );
                  return SetGrid(
                    sets: sets,
                    changed: (_) => false,
                    onSet: (_) => tapped++,
                    onAdd: () => tapped++,
                    onRemove: (set) => edit((item) => item.removeSet(set)),
                    onMove: (from, to) =>
                        edit((item) => item.moveSet(from, to)),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    List<int> reps() => [for (final set in sets) set.minReps];

    Future<TestGesture> lift(int rep) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('$rep')),
      );
      await tester.pump(kLongPressTimeout);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byIcon(FLucideIcons.trash2), findsOneWidget);
      return gesture;
    }

    // Over other sets on the way: only the held one goes.
    var gesture = await lift(2);
    await gesture.moveTo(tester.getCenter(find.text('4')));
    await tester.pumpAndSettle();
    await gesture.moveTo(tester.getCenter(find.byIcon(FLucideIcons.trash2)));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(reps(), [1, 3, 4, 5, 6]);
    expect(find.byIcon(FLucideIcons.trash2), findsNothing);

    gesture = await lift(5);
    await gesture.moveTo(tester.getCenter(find.text('1')));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(reps(), [5, 1, 3, 4, 6]);

    // The system takes the touch over the bin: nothing is lost.
    gesture = await lift(1);
    await gesture.moveTo(tester.getCenter(find.byIcon(FLucideIcons.trash2)));
    await tester.pumpAndSettle();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(reps(), [5, 1, 3, 4, 6]);
    expect(tapped, 0);
  });
}
