import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/haptics.dart';

/// Where messages show: under a page's title bar, whose way back they would
/// cover.
const toastRoom = EdgeInsets.fromLTRB(20, 66, 20, 15);

/// Says what happened. What did not go through is a [showFailureToast]. A tap
/// puts it away.
FToasterEntry showToast(
  BuildContext context,
  String title, {
  String? description,
  Duration duration = const Duration(seconds: 4),
  Widget Function(BuildContext context, FToasterEntry entry)? suffixBuilder,
}) => showRawFToast(
  context: context,
  duration: duration,
  builder: (context, entry) => GestureDetector(
    onTap: entry.dismiss,
    child: FToast(
      title: Text(title),
      description: description == null ? null : Text(description),
      suffix: suffixBuilder?.call(context, entry),
    ),
  ),
);

/// Says what did not go through, an error or a refusal, and lets the hand
/// feel it: a caller adds no haptic of its own.
void showFailureToast(
  BuildContext context,
  String title, {
  String? description,
  Duration duration = const Duration(seconds: 4),
}) {
  Haptics.error();
  showToast(context, title, description: description, duration: duration);
}
