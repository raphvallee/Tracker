import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';

class _Counter extends Cubit<int> {
  _Counter() : super(0);

  void set(int value) => emit(value);
}

void main() {
  late _Counter counter;
  late int builds;

  Widget page() => BlocProvider.value(
    value: counter,
    child: WhenSeen<_Counter, int, int>(
      select: (state) => state,
      builder: (_, value) {
        builds++;
        return Text('$value');
      },
    ),
  );

  setUp(() {
    counter = _Counter();
    builds = 0;
  });
  tearDown(() => counter.close());

  testWidgets('a page under another one is up to date as it comes back', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: page())));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('on'))),
    );
    await tester.pumpAndSettle();

    builds = 0;
    counter.set(1);
    await tester.pump();
    await tester.pump();
    expect(builds, 0);

    // Back at once, before it would catch up by itself.
    navigator.pop();
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    // And seen, it follows every change.
    await tester.pumpAndSettle();
    counter.set(2);
    await tester.pump();
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('a hidden tab catches up by itself, or as it is shown', (
    tester,
  ) async {
    final shown = ValueNotifier(false);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TabVisibilityScope(
            index: 0,
            isActive: false,
            shown: shown,
            child: page(),
          ),
        ),
      ),
    );
    counter.set(1);
    await tester.pump();
    expect(find.text('0'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    counter.set(2);
    await tester.pump();
    shown.value = true;
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
  });
}
