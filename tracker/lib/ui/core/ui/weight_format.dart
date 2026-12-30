import 'package:flutter/widgets.dart';
import 'package:tracker/domain/models/hold_time.dart';
import 'package:tracker/domain/models/volume.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/utils/decimal_input.dart';

WeightUnit weightUnitOf(BuildContext context) {
  return settingsOf(context, DisplaySetting.unit)?.unit ?? WeightUnit.kilograms;
}

double displayWeightOf(BuildContext context, double kilograms) =>
    weightUnitOf(context).fromKilograms(kilograms);

double kilogramsFromDisplay(BuildContext context, double displayed) =>
    weightUnitOf(context).toKilograms(displayed);

String formatWeight(BuildContext context, double kilograms) {
  final value = displayWeightOf(context, kilograms);
  return '${formatDecimal(value)} ${weightUnitOf(context).symbol}';
}

String formatReps(double reps) => formatDecimal(reps);

/// A hold of [seconds] as a clock: "0:45", "1:30", "1:02:05".
String formatDuration(double seconds) => holdLabel(seconds);

/// [text], a weight typed in [from], as its field shows it in [to]. While it
/// still reads as [kilograms] it is written from that, so nothing is lost to
/// rounding; what is not a weight stays as it is.
String convertWeightText(
  String text, {
  required WeightUnit from,
  required WeightUnit to,
  double? kilograms,
}) {
  final typed = parseDecimal(text, allowNegative: true);
  if (typed == null) return text;
  final exact =
      kilograms != null &&
      formatDecimal(typed) == formatDecimal(from.fromKilograms(kilograms));
  return formatDecimal(
    to.fromKilograms(exact ? kilograms : from.toKilograms(typed)),
  );
}

/// A set's count: its reps, or for a timed exercise the time held.
String formatSetCount(double reps, {required bool timed}) =>
    timed ? formatDuration(reps) : formatReps(reps);

/// Whether the exercise with [exerciseId] is held for a time, read at once
/// from the repository (false without one).
bool isTimedExercise(BuildContext context, int exerciseId) =>
    RepositoryScope.maybeOf(context)?.exercises
        .getTimedSync([exerciseId])
        .isNotEmpty ??
    false;

/// A set in one line: "80 kg × 8", "12 reps" without weight; timed, "1:30"
/// or "1:30 with 20 kg".
String setLabel(
  BuildContext context,
  double weight,
  double reps, {
  bool timed = false,
}) => shownSetLabel(
  context,
  displayWeightOf(context, weight),
  reps,
  timed: timed,
);

/// [setLabel] for a [weight] already in the unit shown, as it was typed.
String shownSetLabel(
  BuildContext context,
  double weight,
  double reps, {
  required bool timed,
}) {
  final load = '${formatDecimal(weight)} ${weightUnitOf(context).symbol}';
  if (timed) {
    return weight == 0
        ? formatDuration(reps)
        : '${formatDuration(reps)} with $load';
  }
  if (weight == 0) return reps == 1 ? '1 rep' : '${formatReps(reps)} reps';
  return '$load × ${formatReps(reps)}';
}

/// The weight added to a hold: "+10 kg", or "-10 kg" of help.
String addedWeightLabel(BuildContext context, double kilograms) =>
    '${kilograms < 0 ? '' : '+'}${formatWeight(context, kilograms)}';

/// A total lifted, rounded and grouped by thousands: "5,540 kg".
String formatVolume(BuildContext context, Volume volume) =>
    '${groupedNumber(displayWeightOf(context, volume.kilograms))} '
    '${weightUnitOf(context).symbol}';

/// What a workout lifted: "5,540 kg lifted"; null for nothing but holds or
/// no sets at all, which lift nothing.
String? liftedLabel(BuildContext context, Volume volume) =>
    volume.kilograms <= 0 ? null : '${formatVolume(context, volume)} lifted';

/// [value] rounded and grouped by thousands: "5,540".
String groupedNumber(double value) {
  final rounded = value.round();
  final digits = rounded.abs().toString();
  final grouped = StringBuffer(rounded < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return grouped.toString();
}

String formatDecimal(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(maxDecimalPlaces)
      .replaceFirst(RegExp(r'\.?0+$'), '');
}

String plural(String noun, int n) => n == 1 ? '1 $noun' : '$n ${noun}s';

/// "a", "a and b", "a, b and c", with [last] for the "and".
String listed(List<String> items, {String last = 'and'}) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} $last ${items.last}';
