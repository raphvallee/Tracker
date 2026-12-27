import 'package:flutter/widgets.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// The effort scale Settings picked: sets store RPE, the UI shows this.
EffortScale effortScaleOf(BuildContext context) =>
    settingsOf(context, DisplaySetting.effortScale)?.effortScale ??
    EffortScale.rpe;

/// A stored RPE on [scale], as a bare number: "8", "2", or "5+" for five or
/// more reps in reserve.
String formatEffort(EffortScale scale, double rpe) => isOpenRir(scale, rpe)
    ? '${EffortScale.openRir}+'
    : formatDecimal(scale.fromRpe(rpe));

/// Whether a stored RPE falls in the RIR scale's last, open step ("5+").
bool isOpenRir(EffortScale scale, double rpe) =>
    scale == EffortScale.rir && scale.fromRpe(rpe) >= EffortScale.openRir;

/// "RPE 8", "RIR 2".
String effortLabel(EffortScale scale, double rpe) =>
    '${scale.label} ${formatEffort(scale, rpe)}';

/// What a set rated [rpe] holds after the value [picked] (as RPE) is tapped,
/// on the strip or in the sheet: picking the marked value clears it, but one
/// that only reads the same, as RIR 7 under "5+", is kept.
double? ratingAfterPick(EffortScale scale, double? rpe, double picked) {
  if (rpe == null || formatEffort(scale, rpe) != formatEffort(scale, picked)) {
    return picked;
  }
  return rpe == picked ? null : rpe;
}
