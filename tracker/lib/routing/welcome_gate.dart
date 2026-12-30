import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:tracker/data/services/welcome.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/welcome/widgets/welcome_page.dart';

/// Covers the app with the [WelcomePage] while the guide is due.
class WelcomeGate extends StatefulWidget {
  const WelcomeGate({super.key, required this.welcome, required this.child});

  /// Null where nobody is welcomed: a test, or a launch in test mode.
  final Welcome? welcome;
  final Widget child;

  @override
  State<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends State<WelcomeGate> {
  Route<void>? _page;

  @override
  void initState() {
    super.initState();
    if (widget.welcome?.due ?? false) {
      // Behind the launch screen, so it is there from the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  void _show() {
    if (!mounted) return;
    final page = _page = slideRoute<void>(
      context,
      WelcomePage(onLeave: _leave),
      atOnce: true,
    );
    unawaited(Navigator.of(context).push(page));
  }

  void _leave() {
    unawaited(widget.welcome!.finish());
    final page = _page;
    _page = null;
    if (page == null || !page.isActive) return;
    page.isCurrent
        ? Navigator.of(context).pop()
        : Navigator.of(context).removeRoute(page);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
