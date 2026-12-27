// In-memory Storage, not HydratedStorage: the real implementation keeps a
// static lock that cannot complete across the test's fake-async zone once a
// cubit has been pumped, so it can't survive repeated pumps in one file.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/ui/history/widgets/history_page.dart';

import '../testing/fakes/in_memory_storage.dart';
import '../testing/test_helpers.dart';

void main() {
  setUp(() {
    HydratedBloc.storage = InMemoryStorage();
  });

  testWidgets(
    'boots into the five-tab shell, every screen builds, and tabs switch',
    (WidgetTester tester) async {
      final cubit = await pumpApp(tester);

      expect(find.byType(FBottomNavigationBar), findsOneWidget);
      expect(find.byType(FBottomNavigationBarItem), findsNWidgets(5));
      expect(find.text('Workout'), findsOneWidget);

      expect(find.text('Progression'), findsOneWidget);

      expect(find.text('Go to current workout'), findsNothing);
      cubit.startWorkout();
      expect(cubit.state.isInProgress, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Go to current workout'), findsOneWidget);

      // Drive tab switches through onChange rather than hit-testing, which is
      // brittle under the Offstage navigators.
      for (final index in {2, 3, 4, 1, 0}) {
        tester
            .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
            .onChange!(index);
        await tester.pump();
        expect(
          tester
              .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
              .index,
          index,
          reason: 'selecting index $index did not update the nav bar',
        );
      }
    },
  );

  testWidgets('builds the History tab offstage shortly after launch', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.byType(HistoryPage), findsNothing);
    expect(find.byType(HistoryPage, skipOffstage: false), findsOneWidget);

    tester
        .widget<FBottomNavigationBar>(find.byType(FBottomNavigationBar))
        .onChange!(1);
    await tester.pump();
    expect(find.byType(HistoryPage), findsOneWidget);
  });

  testWidgets('stays left to right on an Arabic phone', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ar', 'EG')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pumpApp(tester);

    final bar = find.byType(FBottomNavigationBar);
    expect(Directionality.of(tester.element(bar)), TextDirection.ltr);

    await tester.tap(
      find.descendant(of: bar, matching: find.text('History')).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPage), findsOneWidget);
  });
}
