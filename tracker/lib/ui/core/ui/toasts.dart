import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/ui/haptics.dart';

/// Says what happened. What did not go through is a [showFailureToast].
FToasterEntry showToast(
  BuildContext context,
  String title, {
  String? description,
  Duration duration = const Duration(seconds: 4),
  Widget Function(BuildContext context, FToasterEntry entry)? suffixBuilder,
}) => showFToast(
  context: context,
  title: Text(title),
  description: description == null ? null : Text(description),
  duration: duration,
  suffixBuilder: suffixBuilder,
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
