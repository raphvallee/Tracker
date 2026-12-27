import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// Wrapped around the app: whatever shows a value the way Settings says
/// (through [settingsOf], which `weightUnitOf`, `formatWeight` and
/// `effortScaleOf` read) builds again when that setting changes, on every
/// tab and under every page.
class SettingsScope extends StatelessWidget {
  const SettingsScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<SettingsCubit, SettingsState>(
        builder: (_, state) => _InheritedSettings(state: state, child: child),
      );

  /// The settings of the scope around [context], which builds again when any
  /// [DisplaySetting] changes.
  static SettingsState? shownOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedSettings>()?.state;

  /// A scope inside another one that says nothing changed for as long as it
  /// is given the same [state].
  static Widget held(SettingsState state, {required Widget child}) =>
      _InheritedSettings(state: state, child: child);

  /// Whether values are shown the same way by [a] and [b].
  static bool same(SettingsState? a, SettingsState? b) =>
      identical(a, b) ||
      a != null &&
          b != null &&
          !DisplaySetting.values.any((setting) => setting.changed(a, b));
}

/// The settings pages of several tabs show their values by. Others (the
/// splits' use, the theme...) are not here: what shows them listens itself.
enum DisplaySetting {
  unit,
  effortScale,
  effectiveReps,
  prefillSets,
  numberEntry,
  defaultTarget,

  /// The clock times are written on, and the order of dates.
  dates,

  /// The graphs, their range, and the training block they lead with.
  graphs;

  Object _of(SettingsState state) => switch (this) {
    unit => state.unit,
    effortScale => state.effortScale,
    effectiveReps => state.effectiveReps,
    prefillSets => state.prefillSets,
    numberEntry => state.numberEntry,
    defaultTarget => (
      state.defaultRepMode,
      state.defaultReps,
      state.defaultRepRangeMin,
      state.defaultRepRangeMax,
    ),
    dates => (state.timeFormat, state.dateOrder),
    graphs => (state.graphRange, state.graphScope, state.currentBlock),
  };

  bool changed(SettingsState a, SettingsState b) =>
      _of(a) != _of(b) ||
      // By their values: a change of any setting makes the list anew.
      this == graphs && !listEquals(a.graphs, b.graphs);
}

class _InheritedSettings extends InheritedModel<DisplaySetting> {
  const _InheritedSettings({required this.state, required super.child});

  final SettingsState state;

  @override
  bool updateShouldNotify(_InheritedSettings oldWidget) =>
      !SettingsScope.same(state, oldWidget.state);

  @override
  bool updateShouldNotifyDependent(
    _InheritedSettings oldWidget,
    Set<DisplaySetting> dependencies,
  ) => dependencies.any((setting) => setting.changed(state, oldWidget.state));
}

/// The settings as they are now, null without a [SettingsCubit]. Read while
/// building, [context] builds again when [setting] changes, and only then;
/// safe to read from a callback too.
SettingsState? settingsOf(BuildContext context, DisplaySetting setting) {
  InheritedModel.inheritFrom<_InheritedSettings>(context, aspect: setting);
  return SettingsCubit.maybeOf(context)?.state;
}

/// Whether rated sets count their reps in reserve
/// ([SettingsState.effectiveReps]); off without settings.
bool countsEffectiveReps(BuildContext context) =>
    settingsOf(context, DisplaySetting.effectiveReps)?.effectiveReps ?? false;
