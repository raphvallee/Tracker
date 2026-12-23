import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';

void main() {
  testWidgets('a row is moved past another one, or dropped on it', (
    tester,
  ) async {
    final moves = <(int, int)>[];
    final joins = <(int, int)>[];
    // Uneven rows: Flutter's list moves the tall one aside as soon as the
    // small one reaches it, before it is over its middle.
    const heights = [60.0, 200.0, 60.0];
    await tester.pumpWidget(
      MaterialApp(
        home: FTheme(
          data: FTheme.neutral.light.touch,
          child: Material(
            child: SingleChildScrollView(
              child: ReorderList(
                onReorderItem: (from, to) => moves.add((from, to)),
                canJoin: (from, onto) => true,
                onJoin: (from, onto, _) => joins.add((from, onto)),
                children: [
                  for (final (i, height) in heights.indexed)
                    SizedBox(
                      key: ValueKey(i),
                      height: height,
                      child: DragGrip(index: i),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> drag(int from, double dy, {required Duration hold}) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(DragGrip).at(from)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(Offset(0, (kTouchSlop + 1) * dy.sign));
      await tester.pump(const Duration(milliseconds: 20));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, dy / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(hold);
      await gesture.up();
      await tester.pumpAndSettle();
    }

    // The middles of the first two rows are 130 apart.
    await drag(0, 130, hold: const Duration(milliseconds: 300));
    expect(joins, [(0, 1)]);
    expect(moves, isEmpty);

    await drag(0, 220, hold: const Duration(milliseconds: 300));
    expect(moves, [(0, 1)]);
    expect(joins, hasLength(1));
  });
}
