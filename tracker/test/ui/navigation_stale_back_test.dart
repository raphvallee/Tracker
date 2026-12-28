import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import '../../testing/test_helpers.dart';

void main() {
  testWidgets(
    'system back pops the active tab subpage instead of exiting the app',
    (tester) async {
      final exitRequests = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.pop') exitRequests.add(call);
          return null;
        },
      );

      await pumpApp(tester);

      final navBar = tester.widget<FBottomNavigationBar>(
        find.byType(FBottomNavigationBar),
      );

      navBar.onChange!(4);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      expect(find.text('Name'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Name'), findsNothing);
      expect(
        find.text('No exercises in your library yet'),
        findsOneWidget,
        reason: 'the app must not exit; the tab root remains',
      );
      expect(find.byType(FBottomNavigationBar), findsOneWidget);
      expect(
        exitRequests,
        isEmpty,
        reason: 'a poppable subpage must consume the back press',
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(exitRequests.length, 1, reason: 'back at the root must exit');
      expect(find.byType(FBottomNavigationBar), findsOneWidget);
    },
  );
}
