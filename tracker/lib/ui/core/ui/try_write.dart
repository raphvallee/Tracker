import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/data/services/app_log.dart';

/// Runs [write], or logs why it failed and tells the person with [message].
/// False when it failed: keep what was typed and stay.
Future<bool> tryWrite(
  BuildContext context,
  String tag,
  Future<void> Function() write, {
  String message = 'Could not save the changes.',
}) async {
  try {
    await write();
    return true;
  } catch (error, stackTrace) {
    AppLog.error(tag, error, stackTrace);
    if (context.mounted) {
      showFToast(
        context: context,
        title: Text(message),
        duration: const Duration(seconds: 4),
      );
    }
    return false;
  }
}
