import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

const _pageKey = Key('page');

void main() {
  /// Opens [page] with [pushTo] over a home page, on the 800 x 600 test
  /// screen.
  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            FTheme(data: FTheme.neutral.light.touch, child: child!),
        home: Builder(
          builder: (context) => Material(
            child: Center(
              child: GestureDetector(
                onTap: () => pushTo<void>(
                  context,
                  Material(
                    key: _pageKey,
                    child: SizedBox.expand(child: page),
                  ),
                ),
                child: const Text('Home'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsOneWidget);
  }

  /// Drags from [from] by [dx] and lets go with the finger still, so where
  /// it let go decides, not how fast it moved.
  Future<void> drag(WidgetTester tester, Offset from, double dx) async {
    final gesture = await tester.startGesture(from);
    const steps = 20;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(dx / steps, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  bool pageOpen() => find.byKey(_pageKey).evaluate().isNotEmpty;

  double pageLeft(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(_pageKey)).dx;

  group('back swipe', () {
    testWidgets('from the middle of the page goes back', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      await drag(tester, const Offset(400, 300), 500);
      expect(pageOpen(), isFalse);
      expect(find.text('Home'), findsOneWidget);
    }, variant: _ios);

    testWidgets('the page follows the finger', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      final gesture = await tester.startGesture(const Offset(300, 300));
      // The first 20 px only decide that it is a swipe.
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(150, 0));
      await tester.pump();
      expect(pageLeft(tester), closeTo(150, 1));
      await gesture.moveBy(const Offset(-50, 0));
      await tester.pump();
      expect(pageLeft(tester), closeTo(100, 1));
      await gesture.up();
      await tester.pumpAndSettle();
    }, variant: _ios);

    testWidgets('a short drag settles back in place', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      await drag(tester, const Offset(300, 300), 250);
      expect(pageOpen(), isTrue);
      expect(pageLeft(tester), 0);
    }, variant: _ios);

    testWidgets('a quick flick goes back from a short drag', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      await tester.flingFrom(
        const Offset(300, 300),
        const Offset(150, 0),
        1500,
      );
      await tester.pumpAndSettle();
      expect(pageOpen(), isFalse);
    }, variant: _ios);

    testWidgets('a swipe left or up never goes back', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      await drag(tester, const Offset(600, 300), -500);
      expect(pageOpen(), isTrue);
      expect(pageLeft(tester), 0);

      final gesture = await tester.startGesture(const Offset(400, 500));
      await gesture.moveBy(const Offset(10, -300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pageOpen(), isTrue);
    }, variant: _ios);

    group('with a sideways drag on the page', () {
      late int scrubbed;
      Widget scrubber() => GestureDetector(
        onHorizontalDragUpdate: (_) => scrubbed++,
        child: const ColoredBox(color: Color(0xFFEEEEEE)),
      );
      setUp(() => scrubbed = 0);

      testWidgets('the page keeps a drag that starts on it', (tester) async {
        await open(tester, scrubber());
        await drag(tester, const Offset(400, 300), 500);
        expect(pageOpen(), isTrue);
        expect(scrubbed, greaterThan(0));
      }, variant: _ios);

      testWidgets('a swipe from the leading edge still goes back', (
        tester,
      ) async {
        await open(tester, scrubber());
        await drag(tester, const Offset(5, 300), 500);
        expect(pageOpen(), isFalse);
        expect(scrubbed, 0);
      }, variant: _ios);
    });

    testWidgets('a page that asks first resists, then asks', (tester) async {
      var asked = 0;
      await open(
        tester,
        PopScope<void>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) asked++;
          },
          child: const Center(child: Text('Page')),
        ),
      );
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(20, 0));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(50, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The finger went 500 px; the page gives way far less.
      expect(pageLeft(tester), lessThan(800 * 0.3));
      expect(pageLeft(tester), greaterThan(0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pageOpen(), isTrue);
      expect(pageLeft(tester), 0);
      expect(asked, 1);
    }, variant: _ios);

    testWidgets('a page that asks first stays quiet on a short drag', (
      tester,
    ) async {
      var asked = 0;
      await open(
        tester,
        PopScope<void>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) => asked++,
          child: const Center(child: Text('Page')),
        ),
      );
      await drag(tester, const Offset(300, 300), 150);
      expect(pageOpen(), isTrue);
      expect(asked, 0);
    }, variant: _ios);

    testWidgets('with reduced motion the page goes at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester, const Center(child: Text('Page')));
      final gesture = await tester.startGesture(const Offset(300, 300));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(50, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
      expect(pageOpen(), isFalse);
    }, variant: _ios);

    testWidgets('Android keeps its own system back', (tester) async {
      await open(tester, const Center(child: Text('Page')));
      await drag(tester, const Offset(400, 300), 500);
      expect(pageOpen(), isTrue);
      await drag(tester, const Offset(5, 300), 500);
      expect(pageOpen(), isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('back swipe over a swipe-to-delete row', () {
    late int deleted;
    setUp(() => deleted = 0);

    Widget row() => Align(
      alignment: Alignment.topLeft,
      child: SwipeToDelete(
        canDelete: true,
        onDelete: () => deleted++,
        child: const SizedBox(
          height: 56,
          child: Align(alignment: Alignment.centerLeft, child: Text('Row')),
        ),
      ),
    );

    /// How far the row has slid within its slot.
    double rowOffset(WidgetTester tester) =>
        tester.getTopLeft(find.text('Row')).dx -
        tester.getTopLeft(find.byType(SwipeToDelete)).dx;

    testWidgets('a swipe right on a closed row goes back', (tester) async {
      await open(tester, row());
      final gesture = await tester.startGesture(const Offset(300, 28));
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(150, 0));
      await tester.pump();
      expect(rowOffset(tester), 0, reason: 'the row stays put');
      expect(pageLeft(tester), closeTo(150, 1));
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(60, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pageOpen(), isFalse);
      expect(deleted, 0);
    }, variant: _ios);

    testWidgets('a swipe left still opens the row on Delete', (tester) async {
      await open(tester, row());
      await drag(tester, const Offset(600, 28), -280);
      expect(pageOpen(), isTrue);
      expect(pageLeft(tester), 0);
      expect(find.text('Delete'), findsOneWidget);
      expect(rowOffset(tester), -SwipeToDelete.actionWidth);
    }, variant: _ios);

    testWidgets('an open row keeps a swipe right: it closes, the page stays', (
      tester,
    ) async {
      await open(tester, row());
      await drag(tester, const Offset(600, 28), -280);
      expect(rowOffset(tester), -SwipeToDelete.actionWidth);

      await drag(tester, const Offset(300, 28), 500);
      expect(pageOpen(), isTrue);
      expect(pageLeft(tester), 0);
      expect(rowOffset(tester), 0);
      expect(deleted, 0);
    }, variant: _ios);
  });
}
