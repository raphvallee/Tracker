import 'package:tracker/ui/core/ui/weight_format.dart';

/// How a set compares with the same set last time.
class SetComparison {
  const SetComparison(this.text, {required this.isAhead});

  /// "2.5 kg and 1 rep more than last time".
  final String text;

  /// Nothing went down: the set matches or beats last time on both counts.
  final bool isAhead;

  @override
  bool operator ==(Object other) =>
      other is SetComparison && other.text == text && other.isAhead == isAhead;

  @override
  int get hashCode => Object.hash(text, isAhead);
}

/// How far a set goes past the best ever: "2.5 kg over your best", "15 s over
/// your best" held. Weights are in the displayed unit, named by [unit].
/// [about] is a best carried over from another gym's machine.
SetComparison compareWithBest({
  required double value,
  required double best,
  required String unit,
  bool timed = false,
  bool about = false,
}) {
  final by = value - best;
  final over = !timed
      ? '${formatDecimal(by)} $unit'
      : by < 60
      ? '${formatDecimal(by)} s'
      : formatDuration(by);
  return SetComparison(
    '${about ? '≈ ' : ''}$over over your best',
    isAhead: true,
  );
}

/// Compares a set with the one at its place last time. Weights are in the
/// displayed unit, named by [unit]. Null when both values are the same.
///
/// With [carryOverPercent] the set compared against is not real data but a
/// previous block's last performance scaled for this block, so the verdict
/// reads "than your last block at 80%" instead of "than last time".
SetComparison? compareWithLast({
  required double weight,
  required double reps,
  required double lastWeight,
  required double lastReps,
  required String unit,
  int? carryOverPercent,
  bool timed = false,
}) {
  final reference = carryOverPercent == null
      ? 'last time'
      : 'your last block at $carryOverPercent%';
  // Two decimals is all the fields hold: no float dust in the difference.
  double diff(double now, double last) =>
      ((now - last) * 100).roundToDouble() / 100;
  final byWeight = diff(weight, lastWeight);
  final byReps = diff(reps, lastReps);
  if (byWeight == 0 && byReps == 0) return null;

  final weightPart = '${formatDecimal(byWeight.abs())} $unit';
  // A timed set's reps are seconds: "15 s longer", "1:30 shorter".
  final repsPart = timed
      ? (byReps.abs() < 60
            ? '${formatDecimal(byReps.abs())} s'
            : formatDuration(byReps.abs()))
      : '${formatDecimal(byReps.abs())} ${byReps.abs() == 1 ? 'rep' : 'reps'}';
  final more = timed ? 'longer' : 'more';
  final fewer = timed ? 'shorter' : 'fewer';
  final String text;
  if (byReps == 0) {
    text = '$weightPart ${byWeight > 0 ? 'more' : 'less'} than $reference';
  } else if (byWeight == 0) {
    text = '$repsPart ${byReps > 0 ? more : fewer} than $reference';
  } else if (byWeight > 0 == byReps > 0) {
    text =
        '$weightPart and $repsPart ${byWeight > 0 ? 'more' : 'less'} '
        'than $reference';
  } else {
    text =
        '$weightPart ${byWeight > 0 ? 'more' : 'less'}, '
        '$repsPart ${byReps > 0 ? more : fewer} than $reference';
  }
  return SetComparison(text, isAhead: byWeight >= 0 && byReps >= 0);
}
