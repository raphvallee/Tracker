import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

class TabVisibilityScope extends InheritedWidget {
  const TabVisibilityScope({
    required this.index,
    required this.isActive,
    required this.shown,
    required super.child,
    super.key,
  });

  final int index;
  final bool isActive;

  /// [isActive] to listen to; the same object for as long as the tab lives.
  final ValueListenable<bool> shown;

  static bool isActiveOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TabVisibilityScope>()
          ?.isActive ??
      true;

  /// Whether the tab [context] is in is the one shown, without building
  /// [context] again when that changes: for a page that only catches up with
  /// its data then. Null outside a tab, which is always shown.
  static ValueListenable<bool>? shownOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TabVisibilityScope>()?.shown;

  @override
  bool updateShouldNotify(TabVisibilityScope oldWidget) =>
      isActive != oldWidget.isActive || index != oldWidget.index;
}

class HomePageSingleton {
  factory HomePageSingleton() => _singleton;

  HomePageSingleton._internal();

  static final HomePageSingleton _singleton = HomePageSingleton._internal();

  Function? indexSetState;

  /// The nested navigator of a tab (by index), once that tab has been built.
  NavigatorState? Function(int index)? navigatorOf;

  static const Map<TabName, int> _tabIndexes = {
    TabName.feed: 0,
    TabName.history: 1,
    TabName.currentWorkout: 2,
    TabName.splits: 3,
    TabName.exercises: 4,
  };

  void changeTab(TabName tabName) {
    final index = _tabIndexes[tabName];
    if (index != null) indexSetState?.call(index);
  }

  /// Closes every page, sheet and dialog left open outside [here]'s own tab,
  /// past any unsaved-changes guard: for when the records they hold were
  /// replaced, and saving one would write an old record over a new one.
  void closeOtherPages(NavigatorState here) {
    final navigators = [
      Navigator.of(here.context, rootNavigator: true),
      for (final index in _tabIndexes.values) navigatorOf?.call(index),
    ];
    for (final navigator in navigators.nonNulls) {
      if (navigator != here) navigator.popUntil((route) => route.isFirst);
    }
  }

  /// Switches to [tabName] and pushes [route] on its navigator. A tab opened
  /// for the first time builds its navigator in the next frame, so the push
  /// waits for it.
  void pushInTab(TabName tabName, Route<void> route) {
    final index = _tabIndexes[tabName];
    if (index == null) return;
    indexSetState?.call(index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorOf?.call(index)?.push(route);
    });
  }
}

enum TabName { feed, history, currentWorkout, splits, exercises }
