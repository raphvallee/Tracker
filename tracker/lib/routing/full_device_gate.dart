import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:tracker/data/services/device_space.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/full_device_page.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// Covers the app with [FullDevicePage] when it starts on a full device. Once
/// opened anyway, a strip over every page says that nothing is being saved,
/// until there is room.
class FullDeviceGate extends StatefulWidget {
  const FullDeviceGate({super.key, required this.space, required this.child});

  /// Null where there is no device to ask, as in a test.
  final DeviceSpace? space;
  final Widget child;

  @override
  State<FullDeviceGate> createState() => _FullDeviceGateState();
}

class _FullDeviceGateState extends State<FullDeviceGate> {
  late final AppLifecycleListener _resume;
  Timer? _resumed;
  Route<void>? _page;

  @override
  void initState() {
    super.initState();
    widget.space?.addListener(_changed);
    // Back from making room. The page looks again by itself.
    _resume = AppLifecycleListener(
      onResume: () {
        if (_page != null || !(widget.space?.full ?? false)) return;
        _resumed?.cancel();
        // After what the app saves as it comes back: see DeviceSpace.check.
        _resumed = Timer(const Duration(seconds: 1), widget.space!.check);
      },
    );
    if (widget.space case DeviceSpace(full: true, openedAnyway: false)) {
      // Behind the launch screen, so it is there from the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(atOnce: true));
    }
  }

  @override
  void dispose() {
    widget.space?.removeListener(_changed);
    _resume.dispose();
    _resumed?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (widget.space!.full) return;
    _close();
    context.read<WorkoutCubit>().retryKeeping();
  }

  void _show({bool atOnce = false}) {
    if (!mounted || _page != null) return;
    final space = widget.space!;
    final still = Motion.reduced(context);
    final page = _page = PageRouteBuilder<void>(
      transitionDuration: atOnce || still ? Duration.zero : Motion.panelIn,
      reverseTransitionDuration: still ? Duration.zero : Motion.panelOut,
      pageBuilder: (_, _, _) => FullDevicePage(
        onCheck: space.check,
        onOpen: () {
          space.openAnyway();
          _close();
        },
      ),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: animation.drive(
          Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).chain(CurveTween(curve: Motion.enter)),
        ),
        child: child,
      ),
    );
    unawaited(Navigator.of(context).push(page));
  }

  void _close() {
    final page = _page;
    _page = null;
    if (page == null || !page.isActive) return;
    page.isCurrent
        ? Navigator.of(context).pop()
        : Navigator.of(context).removeRoute(page);
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    if (space == null) return widget.child;
    final shown = space.full && space.openedAnyway;
    // One tree with and without the strip: the app under it keeps its state.
    return Column(
      children: <Widget>[
        shown
            ? MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: _Strip(onPress: _show),
              )
            : const SizedBox.shrink(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: shown,
            // The tabs' navigators hide what is drawn before them from a screen
            // reader, up to here: that would be the strip.
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: widget.child,
            ),
          ),
        ),
      ],
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({required this.onPress});

  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final dark = theme.colors.brightness == Brightness.dark;
    final text = theme.typography.body.sm.copyWith(
      color: theme.colors.background,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: FTappable(
        onPress: onPress,
        child: Container(
          color: theme.colors.foreground,
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: <Widget>[
                Expanded(child: Text('Nothing is being saved', style: text)),
                const SizedBox(width: 12),
                Text(
                  'Fix',
                  style: text.copyWith(
                    // On the ink of the other theme.
                    color: TrackerAccents.forBrightness(
                      dark ? Brightness.light : Brightness.dark,
                      highContrast: theme.colors.highContrast,
                    ).live,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
