import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';

void main() {
  testWidgets('a row past the middle of a taller one takes its place', (
    tester,
  ) async {
    final moves = <(int, int)>[];
    const heights = [60.0, 200.0, 60.0];
    await tester.pumpWidget(
      MaterialApp(
        home: FTheme(
          data: FTheme.neutral.light.touch,
          child: Material(
            child: SingleChildScrollView(
              child: ReorderList(
                onReorderItem: (from, to) => moves.add((from, to)),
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

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(DragGrip).first),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, kTouchSlop + 1));
    await tester.pump(const Duration(milliseconds: 20));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, [(0, 1)]);
  });
}
