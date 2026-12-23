import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/superset_layout.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/ui/segmented.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/logging_preview.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';

/// A number entry in full: what its short segment stands for.
String _entryLabel(NumberEntry entry) => switch (entry) {
  NumberEntry.keypadSteppers => 'Keypad and steppers',
  NumberEntry.keypadRuler => 'Keypad and ruler',
  NumberEntry.phoneKeyboard => 'Phone keyboard',
};

/// How the picked number entry is used; the preview shows what it looks
/// like.
String _entryNote(NumberEntry entry) => switch (entry) {
  NumberEntry.keypadSteppers =>
    'Drag the handle beside the digits up or down, or tap - and + around it.',
  NumberEntry.keypadRuler =>
    'Drag the ruler to slide the number, or tap - and + at its ends.',
  NumberEntry.phoneKeyboard =>
    "Your phone's number keyboard, with Next and Log above it.",
};

final _entrySegments = <Segment<NumberEntry>>[
  for (final (entry, label) in const [
    (NumberEntry.keypadSteppers, 'Steppers'),
    (NumberEntry.keypadRuler, 'Ruler'),
    (NumberEntry.phoneKeyboard, 'Phone'),
  ])
    Segment(entry, label, semantics: _entryLabel(entry)),
];

const _effortSegments = <Segment<EffortScale>>[
  Segment(EffortScale.rpe, 'RPE', semantics: 'RPE, perceived exertion'),
  Segment(EffortScale.rir, 'RIR', semantics: 'RIR, reps in reserve'),
];

const _supersetSegments = <Segment<SupersetLayout>>[
  Segment(SupersetLayout.list, 'List', semantics: 'List, in the order done'),
  Segment(SupersetLayout.tabs, 'Tabs', semantics: 'Tabs, one per exercise'),
];

/// One line on the Settings page saying how sets are logged.
String loggingSummary(SettingsState state) =>
    '${_entryLabel(state.numberEntry)}, ${state.effortScale.label}';

/// How sets are logged during a workout, under a set that shows it.
class LoggingSettingsPage extends StatelessWidget {
  const LoggingSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => SettingsScaffold(
        title: 'Logging sets',
        sections: <Widget>[
          LoggingPreview(
            entry: state.numberEntry,
            scale: state.effortScale,
            prefill: state.prefillSets,
            unit: state.unit,
          ),
          SettingsBlock(
            title: 'Number entry',
            footer: _entryNote(state.numberEntry),
            child: Segmented<NumberEntry>(
              segments: _entrySegments,
              value: state.numberEntry,
              onChange: cubit.setNumberEntry,
            ),
          ),
          SettingsSection(
            children: [
              SettingsSegmentItem<EffortScale>(
                title: 'Effort rating',
                description: state.effortScale == EffortScale.rpe
                    ? 'How hard it was, 10 is failure'
                    : 'Reps you had left, 0 is failure',
                segments: _effortSegments,
                value: state.effortScale,
                onChanged: cubit.setEffortScale,
              ),
              SettingsSwitchItem(
                title: 'Prefill sets',
                description: "Last time's numbers, ready to log",
                value: state.prefillSets,
                onChanged: cubit.setPrefillSets,
              ),
              SettingsSwitchItem(
                title: 'Confirm heavy weights',
                description:
                    'Ask above '
                    '${formatDecimal(state.unit.heavyWeightThreshold)} '
                    '${state.unit.symbol}, in case of a typo',
                value: state.showHeavyWeightWarning,
                onChanged: cubit.setShowHeavyWeightWarning,
              ),
              SettingsSwitchItem(
                title: 'Choose exercises in one tap',
                description:
                    'When a split day plans a movement, a tap on an exercise '
                    'starts it',
                value: state.oneTapExercise,
                onChanged: cubit.setOneTapExercise,
              ),
              SettingsSegmentItem<SupersetLayout>(
                title: 'Supersets',
                description: state.supersetLayout == SupersetLayout.list
                    ? 'Both, in the order you do them'
                    : 'One exercise at a time',
                segments: _supersetSegments,
                value: state.supersetLayout,
                onChanged: cubit.setSupersetLayout,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
