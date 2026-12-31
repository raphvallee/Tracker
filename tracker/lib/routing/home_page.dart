import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/rest_alerts.dart';
import 'package:tracker/routing/tab_glow.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/held_look.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/exercises/widgets/exercises_page.dart';
import 'package:tracker/ui/feed/widgets/feed_page.dart';
import 'package:tracker/ui/history/widgets/history_page.dart';
import 'package:tracker/ui/splits/widgets/splits_page.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/elapsed_clock.dart';
import 'package:tracker/ui/workout/widgets/workout_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  /// How many frames the app takes to build its first screen: the shell, the
  /// bottom bar, then the Feed. `main` shows the last one first.
  static const int launchFrames = 3;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentIndex = 0;
  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    5,
    (index) => GlobalKey<NavigatorState>(),
  );
  final List<ValueNotifier<bool>> _shown = List.generate(
    5,
    (index) => ValueNotifier(index == 0),
  );
  final Set<int> _visited = {0};
  final List<_TabPopObserver> _popObservers = List.generate(
    5,
    (index) => _TabPopObserver(),
  );
  bool _poppingActiveTab = false;
  Timer? _prebuildTimer;

  /// Each tab's navigator, made again only when the tab is shown or hidden:
  /// a new one builds the page routes of its tab again.
  final Map<int, ({bool isActive, Widget navigator})> _navigators = {};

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
    for (final (i, shown) in _shown.indexed) {
      shown.value = i == index;
    }
  }

  Widget _buildOffstageNavigator(int index, Widget child) {
    final isActive = _currentIndex == index;
    return Offstage(
      // Keyed, so a tab built before this one (ahead of its first open) does not
      // move it to another slot, which would drop a swipe under way on it.
      key: ValueKey(index),
      offstage: !isActive,
      child: TabVisibilityScope(
        index: index,
        isActive: isActive,
        shown: _shown[index],
        // Offstage hides a tab from fingers, not from a keyboard's Tab and Enter.
        child: ExcludeFocus(
          excluding: !isActive,
          child: _HiddenTabKeyboard(
            hidden: !isActive,
            child: HeldLook(
              hidden: !isActive,
              child: _navigatorFor(index, isActive, child),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navigatorFor(int index, bool isActive, Widget child) {
    final kept = _navigators[index];
    if (kept != null && kept.isActive == isActive) return kept.navigator;
    final navigator = Navigator(
      key: _navigatorKeys[index],
      // A tab built offstage (ahead of its first open) must not take the
      // focus from a field being typed in on the tab in view.
      requestFocus: isActive,
      observers: [_popObservers[index]],
      onGenerateRoute: (settings) => FirstPageRoute(
        // A page over it covers it whole, and then stops its tickers.
        builder: (context) => HeldLook(
          hidden: !TickerMode.valuesOf(context).enabled,
          child: child,
        ),
      ),
    );
    _navigators[index] = (isActive: isActive, navigator: navigator);
    return navigator;
  }

  @override
  void initState() {
    super.initState();
    HomePageSingleton().indexSetState = indexSetState;
    HomePageSingleton().navigatorOf = _navigatorOf;
    unawaited(
      const RestAlerts().listen(
        () => HomePageSingleton().changeTab(TabName.currentWorkout),
      ),
    );
    // Build the other tabs offstage shortly after launch, so their first open
    // is a visibility flip instead of a cold build. A one-shot timer, not an
    // idle-priority scheduler task: while any animation runs the scheduler
    // rejects idle tasks and immediately re-polls with Timer.run, a busy loop
    // (and an endless one under fake-async tests with a looping spinner).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _prebuildTimer = Timer(const Duration(seconds: 1), _prebuildNext);
    });
  }

  /// Builds the next tab nobody opened yet, one at a time.
  void _prebuildNext() {
    if (!mounted) return;
    final next = _navigatorKeys.indexed
        .map((tab) => tab.$1)
        .where((index) => !_visited.contains(index))
        .firstOrNull;
    if (next == null) return;
    // Keep the build frame out of animations and flings: try again later.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      _prebuildTimer = Timer(const Duration(seconds: 1), _prebuildNext);
      return;
    }
    setState(() => _visited.add(next));
    _prebuildTimer = Timer(const Duration(milliseconds: 250), _prebuildNext);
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
    for (final shown in _shown) {
      shown.dispose();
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
    0 => const LaterFrame(
      arriving: true,
      frames: HomePage.launchFrames - 1,
      child: FeedPage(),
    ),
    1 => const HistoryPage(),
    2 => const WorkoutPage(),
    3 => const SplitsPage(),
    4 => const ExercisesPage(),
    _ => const SizedBox.shrink(),
  };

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
        bottomNavigationBar: LaterFrame(
          arriving: true,
          frames: 1,
          child: _TabBar(
            index: _currentIndex,
            onPick: _setCurrentIndex,
            onChange: _selectTab,
          ),
        ),
      ),
    );
  }
}

/// The bottom bar with the five tabs. Its own widget, so the insets it reads
/// build only the bar again as the keyboard moves, not the tabs over it.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.onPick,
    required this.onChange,
  });

  final int index;
  final ValueChanged<int> onPick;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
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
        child: _WithoutBottomPadding(
          child: TabGlow(
            index: index,
            length: 5,
            onPick: onPick,
            decoration: decoration,
            raised: const {2: workoutIconRise},
            // One size for the five labels: each shrunk to its own fit, the
            // longest reads as the least.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: math.max(
                1,
                (MediaQuery.sizeOf(context).width / 5 - 12) / _longestLabel,
              ),
              child: FBottomNavigationBar(
                style: const .delta(decoration: .value(BoxDecoration())),
                index: index,
                onChange: onChange,
                children: <Widget>[
                  const FBottomNavigationBarItem(
                    key: ValueKey('feed-tab'),
                    icon: TabGlowIcon(
                      index: 0,
                      child: AppIcon(FLucideIcons.house),
                    ),
                    label: _TabLabel(Text('Home')),
                    semanticsLabel: 'Home',
                  ),
                  const FBottomNavigationBarItem(
                    key: ValueKey('history-tab'),
                    icon: TabGlowIcon(
                      index: 1,
                      child: AppIcon(FLucideIcons.history),
                    ),
                    label: _TabLabel(Text('History')),
                    semanticsLabel: 'History',
                  ),
                  BlocBuilder<WorkoutCubit, WorkoutState>(
                    buildWhen: (previous, current) =>
                        previous.isInProgress != current.isInProgress ||
                        previous.startTime != current.startTime ||
                        previous.endTime != current.endTime ||
                        previous.keepsEndTime != current.keepsEndTime,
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
                            child: AppIcon(FLucideIcons.dumbbell),
                          ),
                        ),
                        label: _TabLabel(
                          start == null
                              ? const Text('Workout')
                              : ElapsedClock(
                                  start: start,
                                  keepsEnd: state.keepsEndTime,
                                  end: state.endTime,
                                ),
                        ),
                        semanticsLabel: start == null
                            ? 'Workout'
                            : 'Workout running',
                      );
                    },
                  ),
                  const FBottomNavigationBarItem(
                    key: ValueKey('splits-tab'),
                    icon: TabGlowIcon(
                      index: 3,
                      child: AppIcon(FLucideIcons.notebookText),
                    ),
                    label: _TabLabel(Text('Splits')),
                    semanticsLabel: 'Splits',
                  ),
                  const FBottomNavigationBarItem(
                    key: ValueKey('exercises-tab'),
                    icon: TabGlowIcon(
                      index: 4,
                      child: AppIcon(FLucideIcons.personStanding),
                    ),
                    label: _TabLabel(Text('Exercises')),
                    semanticsLabel: 'Exercises',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab's name. Large text shrinks to the tab's fifth of the bar.
/// About how wide "Exercises", the longest label, is at the normal text
/// size.
const double _longestLabel = 52;

class _TabLabel extends StatelessWidget {
  const _TabLabel(this.label);

  final Widget label;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: label);
}

/// The padding is read here and not in the bar: reading all of the screen's
/// insets builds again with every frame of the keyboard moving.
class _WithoutBottomPadding extends StatelessWidget {
  const _WithoutBottomPadding({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.removeViewPadding(
    context: context,
    removeBottom: true,
    child: child,
  );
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
              // The bar under the tabs keeps the bottom padding, but as the
              // keyboard eats into it some seems to be left for them.
              padding: media.padding.copyWith(bottom: 0),
              viewPadding: media.viewPadding.copyWith(bottom: 0),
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
