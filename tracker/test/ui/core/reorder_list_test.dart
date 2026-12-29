import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';

void main() {
  /// Rows of [heights], in a list that keeps the moves made.
  Future<List<int>> pumpRows(
    WidgetTester tester,
    List<double> heights, [
    List<(int, int)>? moves,
  ]) async {
    final order = [for (var i = 0; i < heights.length; i++) i];
    await tester.pumpWidget(
      MaterialApp(
        home: FTheme(
          data: FTheme.neutral.light.touch,
          child: Material(
            child: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) => ReorderList(
                  onReorderItem: (from, to) => setState(() {
                    moves?.add((from, to));
                    order.insert(to, order.removeAt(from));
                  }),
                  children: [
                    for (final (index, row) in order.indexed)
                      SizedBox(
                        key: ValueKey(row),
                        height: heights[row],
                        child: DragGrip(index: index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return order;
  }

  Finder grip(int row) => find.descendant(
    of: find.byKey(ValueKey(row)),
    matching: find.byType(DragGrip),
  );

  /// Drags [row] down by [distance] and lets go.
  Future<void> drag(WidgetTester tester, int row, double distance) async {
    final gesture = await tester.startGesture(tester.getCenter(grip(row)));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, kTouchSlop + 1));
    await tester.pump(const Duration(milliseconds: 20));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
  }

  testWidgets('a row past the middle of a taller one takes its place', (
    tester,
  ) async {
    final moves = <(int, int)>[];
    await pumpRows(tester, const [60, 200, 60], moves);
    await drag(tester, 0, 100);
    await tester.pumpAndSettle();
    expect(moves, [(0, 1)]);
  });

  testWidgets('a row let go keeps its place when the next is taken at once', (
    tester,
  ) async {
    final order = await pumpRows(tester, const [60, 60, 60, 60]);
    await drag(tester, 0, 60);
    // Still on its way there.
    await tester.pump(const Duration(milliseconds: 16));
    expect(order, [0, 1, 2, 3]);
    await drag(tester, 2, 60);
    await tester.pumpAndSettle();
    expect(order, [1, 0, 3, 2]);
  });
}
