import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/rep_limits.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// What came of asking about a typed value.
enum EntryAnswer {
  /// It stands.
  use,

  /// It is wrong: its field opens to type it again.
  change,

  /// The sheet was closed without an answer.
  dismissed,
}

/// Asks about a weight that is negative (an assisted machine) or very heavy.
/// [displayed] is in the shown unit. The sheet names the whole set with
/// [reps] (the seconds of a [timed] set) and, for a heavy one, holds it
/// against [reference]. [live] logs a set of the running workout.
Future<EntryAnswer> confirmWeightEntry(
  BuildContext context,
  double displayed, {
  required double reps,
  required bool timed,
  ConfirmValue? reference,
  bool live = false,
}) async {
  final unit = weightUnitOf(context);
  final weight = '${formatDecimal(displayed)} ${unit.symbol}';
  final set = timed
      ? '${formatDuration(reps)} with $weight'
      : '$weight × ${formatReps(reps)}';
  final action = '${live ? 'Log' : 'Use'} $set';
  final tone = live ? ConfirmTone.live : ConfirmTone.plain;

  if (displayed < 0) {
    return _answerOf(
      await askInSheet(
        context,
        title: '$action?',
        message:
            'A negative weight means the machine helps you lift, like an '
            'assisted pull-up.',
        confirmLabel: live ? 'Log as assisted' : 'Use as assisted',
        cancelLabel: 'Change weight',
        tone: tone,
      ),
    );
  }

  final settings = SettingsCubit.maybeOf(context);
  final warningOn = settings?.state.showHeavyWeightWarning ?? true;
  if (!warningOn || displayed <= unit.heavyWeightThreshold) {
    return EntryAnswer.use;
  }

  // Offered only after a first confirmed heavy weight, so a one-off slip is
  // not turned into a permanent silence on the very first prompt.
  final offerSilence = settings?.state.heavyWeightConfirmed ?? false;
  var silence = false;
  final answer = _answerOf(
    await askInSheet(
      context,
      title: '$action?',
      message:
          'That is more than ${formatDecimal(unit.heavyWeightThreshold)} '
          '${unit.symbol}. Check the weight first.',
      confirmLabel: action,
      cancelLabel: 'Change weight',
      tone: tone,
      child: reference == null && !offerSilence
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: <Widget>[
                if (reference != null)
                  ConfirmComparison(
                    reference: reference,
                    value: (value: set, label: 'this set'),
                  ),
                if (offerSilence)
                  StatefulBuilder(
                    builder: (context, setState) => FCheckbox(
                      label: const Text("Don't show this again"),
                      value: silence,
                      onChange: (value) => setState(() => silence = value),
                    ),
                  ),
              ],
            ),
    ),
  );
  if (answer != EntryAnswer.use) return answer;
  settings?.confirmHeavyWeight();
  if (silence) settings?.setShowHeavyWeightWarning(false);
  return answer;
}

/// Above [highRepsThreshold] reps, asks about the count: a slip of the thumb
/// (250 for 25) is far likelier than the set. [weight] is in the shown unit.
Future<EntryAnswer> confirmRepsEntry(
  BuildContext context,
  double reps, {
  required double weight,
  ConfirmValue? reference,
  bool live = false,
}) async {
  if (reps <= highRepsThreshold) return EntryAnswer.use;
  final set =
      '${formatDecimal(weight)} ${weightUnitOf(context).symbol} × '
      '${formatReps(reps)}';
  final action = '${live ? 'Log' : 'Use'} $set';
  return _answerOf(
    await askInSheet(
      context,
      title: '$action?',
      message:
          'That is more than ${formatDecimal(highRepsThreshold)} reps. Check '
          'the count first.',
      confirmLabel: action,
      cancelLabel: 'Change reps',
      tone: live ? ConfirmTone.live : ConfirmTone.plain,
      child: reference == null
          ? null
          : ConfirmComparison(
              reference: reference,
              value: (value: set, label: 'this set'),
            ),
    ),
  );
}

EntryAnswer _answerOf(bool? answer) => switch (answer) {
  true => EntryAnswer.use,
  false => EntryAnswer.change,
  null => EntryAnswer.dismissed,
};
