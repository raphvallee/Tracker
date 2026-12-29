import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/toasts.dart';

/// Says that the device is full, shortly after the app has started.
class FullDeviceWarning extends StatefulWidget {
  const FullDeviceWarning({
    super.key,
    required this.isFull,
    required this.child,
  });

  /// Null where there is no device to ask, as in a test.
  final Future<bool> Function()? isFull;
  final Widget child;

  @override
  State<FullDeviceWarning> createState() => _FullDeviceWarningState();
}

class _FullDeviceWarningState extends State<FullDeviceWarning> {
  Timer? _started;

  @override
  void initState() {
    super.initState();
    if (widget.isFull case final isFull?) {
      // Once the app has saved what it does as it starts: see isDeviceFull.
      _started = Timer(const Duration(seconds: 1), () => _warn(isFull));
    }
  }

  @override
  void dispose() {
    _started?.cancel();
    super.dispose();
  }

  Future<void> _warn(Future<bool> Function() isFull) async {
    if (!await isFull() || !mounted) return;
    showFailureToast(
      context,
      'This device is full',
      description:
          'Tracker may not work as it should, and changes may not be saved. '
          'Free some space.',
      duration: const Duration(seconds: 8),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
