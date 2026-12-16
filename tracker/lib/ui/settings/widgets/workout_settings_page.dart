import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/rest_sheet.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';

const numberEntryOptions = <SettingOption<NumberEntry>>[
  SettingOption(
    NumberEntry.keypadSteppers,
    'Keypad and steppers',
    'The keypad, with - and + beside the digits. Hold one to repeat, or '
        'drag along them.',
  ),
  SettingOption(
    NumberEntry.keypadRuler,
    'Keypad and ruler',
    'The keypad, with a ruler on top: drag it to slide the number, or tap '
        '- and + at its ends.',
  ),
  SettingOption(
    NumberEntry.phoneKeyboard,
    'Phone keyboard',
    "Your phone's number keyboard, with Next and Log above it.",
  ),
];

const effortScaleOptions = <SettingOption<EffortScale>>[
  SettingOption(
    EffortScale.rpe,
    'RPE',
    'Rate of perceived exertion: how hard the set was. 10 is a set taken '
        'to failure.',
  ),
  SettingOption(
    EffortScale.rir,
    'RIR',
    'Reps in reserve: how many more reps you had in you. 0 is a set taken '
        'to failure.',
  ),
];

const restClockOptions = <SettingOption<RestClock>>[
  SettingOption(
    RestClock.stopwatch,
    'Stopwatch',
    'Counts up from the set you just logged.',
  ),
  SettingOption(
    RestClock.timer,
    'Timer',
    'Counts down, buzzes, counts up again.',
  ),
];

/// One line on the Settings page saying how sets are logged.
String workoutSummary(SettingsState state) =>
    '${optionOf(numberEntryOptions, state.numberEntry).label} entry, '
    '${state.prefillSets ? 'prefilled sets' : 'no prefill'}, '
    '${state.effortScale.label}'
    '${state.effectiveReps ? ', effective reps' : ''}'
    '${state.restClock == RestClock.timer ? ', ${restLabel(state.defaultRestSeconds)} rest timer' : ''}';

/// Edits the rest exercises without one of their own count down.
Future<void> _editDefaultRest(BuildContext context, SettingsState state) async {
  final cubit = context.read<SettingsCubit>();
  final choice = await showRestSheet(
    context,
    title: 'Default rest',
    description: 'For exercises without a rest of their own',
    initial: state.defaultRestSeconds,
  );
  if (choice?.seconds case final seconds?) cubit.setDefaultRest(seconds);
}

/// Effective reps in [scale]'s words: what a rated set counts as.
String effectiveRepsExample(EffortScale scale) => scale == EffortScale.rpe
    ? '8 reps at RPE 7 count as 11'
    : '8 reps with 3 in reserve count as 11';

/// Turns effective reps on or off, then works the gyms' machine factors out
/// again the new way, in the background.
void _setEffectiveReps(BuildContext context, bool value) {
  context.read<SettingsCubit>().setEffectiveReps(value);
  final repo = RepositoryScope.maybeOf(context);
  if (repo != null) unawaited(_refreshGymFactors(repo, value));
}

Future<void> _refreshGymFactors(
  TrackerRepository repo,
  bool effectiveReps,
) async {
  try {
    await refreshGymFactors(repo, effectiveReps: effectiveReps);
  } catch (error, stackTrace) {
    AppLog.error('settings-gym-factors', error, stackTrace);
  }
}

/// How sets are logged during a workout.
class WorkoutSettingsPage extends StatelessWidget {
  const WorkoutSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) {
        final heavy = state.unit.heavyWeightThreshold;
        return SettingsScaffold(
          title: 'Workout',
          sections: <Widget>[
            SettingsSection(
              title: 'Logging sets',
              children: [
                SettingsChoiceItem<NumberEntry>(
                  title: 'Number entry',
                  description: 'What opens when you tap a weight or reps',
                  options: numberEntryOptions,
                  value: state.numberEntry,
                  onChanged: cubit.setNumberEntry,
                  sheetNote: 'Also used for planned sets in Splits.',
                ),
                SettingsSwitchItem(
                  title: 'Prefill sets',
                  description:
                      "Show last time's numbers in grey, ready to log in one "
                      'tap',
                  value: state.prefillSets,
                  onChanged: cubit.setPrefillSets,
                ),
                SettingsChoiceItem<EffortScale>(
                  title: 'Effort rating',
                  description: 'How you rate how hard each set was',
                  options: effortScaleOptions,
                  value: state.effortScale,
                  onChanged: cubit.setEffortScale,
                  sheetNote:
                      'Switching keeps every rating you logged: RIR is 10 '
                      'minus RPE.',
                ),
              ],
            ),
            SettingsSection(
              title: 'Movements',
              children: [
                SettingsSwitchItem(
                  title: 'Choose exercises in one tap',
                  description:
                      'When a split day plans a movement, a tap on an '
                      'exercise starts it without asking you to confirm',
                  value: state.oneTapExercise,
                  onChanged: cubit.setOneTapExercise,
                ),
              ],
            ),
            SettingsSection(
              title: 'Rest',
              footer: state.restClock == RestClock.timer
                  ? 'Give an exercise its own rest in its split day.'
                  : null,
              children: [
                SettingsChoiceItem<RestClock>(
                  title: 'Rest clock',
                  description: 'What runs after you log a set',
                  options: restClockOptions,
                  value: state.restClock,
                  onChanged: cubit.setRestClock,
                  sheetNote:
                      'An exercise rests for the time set in its split day, '
                      'or the default rest.',
                ),
                // Only the timer counts to a rest.
                if (state.restClock == RestClock.timer)
                  SettingsValueItem(
                    title: 'Default rest',
                    description: 'For exercises without a rest of their own',
                    value: restLabel(state.defaultRestSeconds),
                    onPress: () => _editDefaultRest(context, state),
                  ),
              ],
            ),
            SettingsSection(
              title: 'Checks',
              children: [
                SettingsSwitchItem(
                  title: 'Confirm heavy weights',
                  description:
                      'Ask before logging more than '
                      '${formatDecimal(heavy)} ${state.unit.symbol}, in case '
                      'of a typo',
                  value: state.showHeavyWeightWarning,
                  onChanged: cubit.setShowHeavyWeightWarning,
                ),
              ],
            ),
            SettingsSection(
              title: 'Other gyms',
              footer:
                  'Used where machine and cable weights carry to another '
                  'gym: their factors, and the sets after one rated very '
                  'easy or taken to failure.',
              children: [
                SettingsSwitchItem(
                  title: 'Effective reps',
                  description:
                      'Rated sets count the reps left in them: '
                      '${effectiveRepsExample(state.effortScale)}',
                  value: state.effectiveReps,
                  onChanged: (value) => _setEffectiveReps(context, value),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
