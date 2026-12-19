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
        builder: (_, state) =>
            _InheritedSettings(look: _lookOf(state), child: child),
      );

  /// The settings values are shown by. Others (the graphs' range, the
  /// splits' use...) change nothing here: what shows them listens itself.
  static Object _lookOf(SettingsState state) => (
    state.unit,
    state.effortScale,
    state.effectiveReps,
    state.prefillSets,
    state.numberEntry,
    state.defaultRepMode,
    state.defaultReps,
    state.defaultRepRangeMin,
    state.defaultRepRangeMax,
  );
}

class _InheritedSettings extends InheritedWidget {
  const _InheritedSettings({required this.look, required super.child});

  final Object look;

  @override
  bool updateShouldNotify(_InheritedSettings oldWidget) =>
      look != oldWidget.look;
}

/// The settings as they are now, null without a [SettingsCubit]. Read while
/// building, [context] builds again when a setting of [SettingsScope]
/// changes; safe to read from a callback too.
SettingsState? settingsOf(BuildContext context) {
  context.dependOnInheritedWidgetOfExactType<_InheritedSettings>();
  return SettingsCubit.maybeOf(context)?.state;
}

/// Whether rated sets count their reps in reserve
/// ([SettingsState.effectiveReps]); off without settings.
bool countsEffectiveReps(BuildContext context) =>
    settingsOf(context)?.effectiveReps ?? false;
