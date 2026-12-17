import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/routing/tab_glow.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'package:tracker/ui/exercises/widgets/exercises_page.dart';
import 'package:tracker/ui/feed/widgets/feed_page.dart';
import 'package:tracker/ui/history/widgets/history_page.dart';
import 'package:tracker/ui/splits/widgets/splits_page.dart';
import 'package:tracker/ui/workout/widgets/elapsed_clock.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentIndex = 0;
  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    5,
    (index) => GlobalKey<NavigatorState>(),
  );
  final Set<int> _visited = {0};
  final List<_TabPopObserver> _popObservers = List.generate(
    5,
    (index) => _TabPopObserver(),
  );
  bool _poppingActiveTab = false;
  Timer? _prebuildTimer;

  Future<bool> _handlePop() async {
    final navigator = _navigatorKeys[_currentIndex].currentState;
    if (navigator != null && await navigator.maybePop()) return true;
    return false;
  }

  Future<void> _selectTab(int index) async {
    if (index != _currentIndex) {
      _setCurrentIndex(index);
      return;
    }
    // Re-tapping the active tab pops it back to its root. Use maybePop so
    // PopScope guards (e.g. the editor's unsaved-changes dialog) can veto
    // each pop instead of being bypassed by popUntil. maybePop reports true
    // both when a pop happens and when a guard refuses one (leaving its
    // dialog open), so actual pops are counted via the observer: the loop
    // stops as soon as an iteration pops nothing.
    if (_poppingActiveTab) return;
    _poppingActiveTab = true;
    try {
      final navigator = _navigatorKeys[index].currentState;
      final observer = _popObservers[index];
      while (navigator != null && navigator.canPop()) {
        final popsBefore = observer.popCount;
        final popped = await navigator.maybePop();
        if (!popped || observer.popCount == popsBefore) break;
      }
    } finally {
      _poppingActiveTab = false;
    }
  }

  void _setCurrentIndex(int index) {
    if (index < 0 || index >= _navigatorKeys.length) return;
    setState(() {
      _currentIndex = index;
      _visited.add(index);
    });
  }

  Widget _buildOffstageNavigator(int index, Widget child) {
    final isActive = _currentIndex == index;
    return Offstage(
      // Keyed, so a tab built before this one (History's prebuild) does not
      // move it to another slot, which would drop a swipe under way on it.
      key: ValueKey(index),
      offstage: !isActive,
      child: TabVisibilityScope(
        index: index,
        isActive: isActive,
        child: _HiddenTabKeyboard(
          hidden: !isActive,
          child: Navigator(
            key: _navigatorKeys[index],
            // A tab built offstage (History's prebuild) must not take the
            // focus from a field being typed in on the tab in view.
            requestFocus: isActive,
            observers: [_popObservers[index]],
            onGenerateRoute: (settings) =>
                MaterialPageRoute(builder: (context) => child),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    HomePageSingleton().indexSetState = indexSetState;
    HomePageSingleton().navigatorOf = _navigatorOf;
    // Build the History tab offstage shortly after launch, so its first open
    // is a visibility flip instead of a cold build. A one-shot timer, not an
    // idle-priority scheduler task: while any animation runs the scheduler
    // rejects idle tasks and immediately re-polls with Timer.run, a busy loop
    // (and an endless one under fake-async tests with a looping spinner).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _prebuildTimer = Timer(const Duration(seconds: 1), _prebuildHistory);
    });
  }

  void _prebuildHistory() {
    const historyTab = 1;
    if (!mounted || _visited.contains(historyTab)) return;
    // Keep the build frame out of animations and flings: try again later.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      _prebuildTimer = Timer(const Duration(seconds: 1), _prebuildHistory);
      return;
    }
    setState(() => _visited.add(historyTab));
  }

  @override
  void dispose() {
    _prebuildTimer?.cancel();
    if (HomePageSingleton().indexSetState == indexSetState) {
      HomePageSingleton().indexSetState = null;
    }
    if (HomePageSingleton().navigatorOf == _navigatorOf) {
      HomePageSingleton().navigatorOf = null;
    }
    super.dispose();
  }

  NavigatorState? _navigatorOf(int index) =>
      index < 0 || index >= _navigatorKeys.length
      ? null
      : _navigatorKeys[index].currentState;

  void indexSetState(int index) {
    if (!mounted || index < 0 || index >= _navigatorKeys.length) return;
    _setCurrentIndex(index);
  }

  Widget _pageFor(int index) => switch (index) {
    0 => const FeedPage(),
    1 => const HistoryPage(),
    2 => const WorkoutPage(),
    3 => const SplitsPage(),
    4 => const ExercisesPage(),
    _ => const SizedBox.shrink(),
  };

  Widget _buildTabBar(BuildContext context) {
    const workoutIconRise = 6.0;
    final decoration = context.theme.bottomNavigationBarStyle.decoration;
    // The room under the tabs for the system's home indicator, two thirds of
    // it as the bar itself would keep: out here, so the glow knows the bar's
    // height.
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom * 2 / 3;
    return ColoredBox(
      color: context.theme.colors.background,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: MediaQuery.removeViewPadding(
          context: context,
          removeBottom: true,
          child: TabGlow(
            index: _currentIndex,
            length: _navigatorKeys.length,
            onPick: _setCurrentIndex,
            decoration: decoration,
            raised: const {2: workoutIconRise},
            child: FBottomNavigationBar(
              style: const .delta(decoration: .value(BoxDecoration())),
              index: _currentIndex,
              onChange: _selectTab,
              children: <Widget>[
                const FBottomNavigationBarItem(
                  key: ValueKey('feed-tab'),
                  icon: TabGlowIcon(index: 0, child: Icon(FLucideIcons.house)),
                  label: Text('Feed'),
                  semanticsLabel: 'Feed',
                ),
                const FBottomNavigationBarItem(
                  key: ValueKey('history-tab'),
                  icon: TabGlowIcon(
                    index: 1,
                    child: Icon(FLucideIcons.history),
                  ),
                  label: Text('History'),
                  semanticsLabel: 'History',
                ),
                BlocBuilder<WorkoutCubit, WorkoutState>(
                  buildWhen: (previous, current) =>
                      previous.isInProgress != current.isInProgress ||
                      previous.startTime != current.startTime,
                  builder: (context, state) {
                    // While a workout runs the tab shows its live time, from
                    // every tab; like any tab it is colored only when selected.
                    final start = state.isInProgress ? state.startTime : null;
                    return FBottomNavigationBarItem(
                      key: const ValueKey('workout-tab'),
                      icon: Transform.translate(
                        offset: const Offset(0, -workoutIconRise),
                        child: const TabGlowIcon(
                          index: 2,
                          child: Icon(FLucideIcons.dumbbell),
                        ),
                      ),
                      label: start == null
                          ? const Text('Workout')
                          : ElapsedClock(start: start),
                      semanticsLabel: start == null
                          ? 'Workout'
                          : 'Workout in progress',
                    );
                  },
                ),
                const FBottomNavigationBarItem(
                  key: ValueKey('splits-tab'),
                  icon: TabGlowIcon(
                    index: 3,
                    child: Icon(FLucideIcons.notebookText),
                  ),
                  label: Text('Splits'),
                  semanticsLabel: 'Splits',
                ),
                const FBottomNavigationBarItem(
                  key: ValueKey('exercises-tab'),
                  icon: TabGlowIcon(
                    index: 4,
                    child: Icon(FLucideIcons.personStanding),
                  ),
                  label: Text('Exercises'),
                  semanticsLabel: 'Exercises',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visited = _visited.toList()..sort();
    // Never resize the shell for the on-screen keyboard: the default (true)
    // compressed the whole tab shell (app bar, list, bottom nav) every time an
    // input was focused. With `false` the keyboard simply overlays the shell
    // while pages pad their scrollable content by MediaQuery.viewInsets so the
    // focused field and primary actions stay reachable above the keyboard.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _handlePop()) return;

        SystemNavigator.pop();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            for (final index in visited)
              _buildOffstageNavigator(index, _pageFor(index)),
          ],
        ),
        bottomNavigationBar: _buildTabBar(context),
      ),
    );
  }
}

/// Keeps the keyboard from a tab that is not shown: its pages see the screen
/// as if the keyboard were down, so they do not rebuild on every frame of
/// the keyboard sliding in over another tab.
class _HiddenTabKeyboard extends StatelessWidget {
  const _HiddenTabKeyboard({required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: hidden
          ? media.copyWith(
              viewInsets: EdgeInsets.zero,
              // The keyboard also eats into the bottom padding.
              padding: media.padding.copyWith(bottom: media.viewPadding.bottom),
            )
          : media,
      child: child,
    );
  }
}

/// Counts actual route pops on a tab's nested navigator. Used by
/// [_selectTab] to tell a successful maybePop apart from a PopScope guard
/// refusing one (both report true), so the pop-to-root loop cannot spin
/// forever while a guard dialog is open.
class _TabPopObserver extends NavigatorObserver {
  int popCount = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    popCount++;
  }
}
