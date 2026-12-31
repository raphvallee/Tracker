import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show SystemNavigator, SystemUiOverlayStyle;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/full_device_figure.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

/// Fills the screen when the device has no room left, in the dark look of the
/// app whatever the theme is: nobody should log a workout that is not kept and
/// find out later.
class FullDevicePage extends StatefulWidget {
  const FullDevicePage({super.key, required this.onCheck, this.onOpen});

  /// Looks for room again, and returns whether the device is still full. What
  /// shows this takes it away when it is not.
  final Future<bool> Function() onCheck;

  /// Uses the app without anything being saved. Null when it cannot open: the
  /// database needs room for that too.
  final VoidCallback? onOpen;

  @override
  State<FullDevicePage> createState() => _FullDevicePageState();
}

class _FullDevicePageState extends State<FullDevicePage>
    with SingleTickerProviderStateMixin {
  FColors get _colors =>
      MediaQuery.highContrastOf(context) ? darkContrastColors : darkColors;
  Color get _primary => TrackerAccents.forBrightness(
    Brightness.dark,
    highContrast: _colors.highContrast,
  ).live;

  /// Long, as nothing else on the page can be done before it is read.
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..addListener(_feelLanding);
  late final AppLifecycleListener _resume;
  Timer? _resumed;

  bool _checking = false;
  bool _stillFull = false;

  @override
  void initState() {
    super.initState();
    _resume = AppLifecycleListener(
      onResume: () {
        _resumed?.cancel();
        // After what the app saves as it comes back: see DeviceSpace.check.
        _resumed = Timer(const Duration(seconds: 1), _check);
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    // Not behind the launch screen, where nobody sees it.
    final binding = WidgetsBinding.instance;
    if (!binding.sendFramesToEngine) {
      await binding.waitUntilFirstFrameRasterized;
    }
    if (mounted) _play(from: 0);
  }

  /// Plays from [from] to the end. Felt as the plate hits the floor.
  void _play({required double from}) {
    if (Motion.reduced(context)) {
      _motion.value = 1;
      Haptics.error();
      return;
    }
    _landed = false;
    unawaited(_motion.forward(from: from));
  }

  bool _landed = true;

  void _feelLanding() {
    if (_landed || _motion.value < FullDeviceFigure.lands) return;
    _landed = true;
    Haptics.error();
  }

  Future<void> _check() async {
    if (_checking || !mounted) return;
    _checking = true;
    final full = await widget.onCheck();
    _checking = false;
    if (!mounted || !full) return;
    setState(() => _stillFull = true);
    _play(from: FullDeviceFigure.falls);
  }

  @override
  void dispose() {
    _resumed?.cancel();
    _resume.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = context.theme.typography.body;
    final text = body.md.copyWith(color: _colors.foreground, height: 1.42);
    final quiet = body.sm.copyWith(
      color: _colors.mutedForeground,
      height: 1.42,
    );
    final size = MediaQuery.sizeOf(context);
    final (device, way) = _device(size);
    final onOpen = widget.onOpen;
    // Large text needs the screen for the words: the figure is small, and
    // what is safe is read with the rest instead of over the buttons.
    final tight = isTightOf(context);
    final safe = Semantics(
      liveRegion: true,
      child: Text(
        _stillFull
            ? 'Still full. Make more room.'
            : 'Your past workouts are safe.',
        style: _stillFull
            ? quiet.copyWith(color: _primary, fontWeight: FontWeight.w600)
            : quiet,
        textAlign: tight ? TextAlign.start : TextAlign.center,
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Headline(motion: _motion, ink: _colors.foreground, accent: _primary),
        const SizedBox(height: 16),
        Text(
          onOpen == null
              ? '$device is so full that Tracker cannot open your workouts. '
                    'Make room first.'
              : '$device is full. Log a set now and it is gone when Tracker '
                    'closes. No history. No PR. Nothing.',
          style: text,
        ),
        const SizedBox(height: 14),
        Text(
          'Make room',
          style: body.sm.copyWith(
            color: _colors.foreground,
            fontWeight: FontWeight.w600,
            height: 1.42,
          ),
        ),
        Text(way, style: quiet),
        const SizedBox(height: 16),
        if (tight) ...[safe, const SizedBox(height: 16)],
      ],
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (!tight) ...[safe, const SizedBox(height: 12)],
        AccentButton(
          large: true,
          label: 'I made room, check again',
          fill: _colors.foreground,
          ink: _colors.background,
          onPress: _check,
        ),
        if (onOpen != null)
          FTappable(
            onPress: onOpen,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              child: Text(
                'Open anyway, save nothing',
                style: quiet.copyWith(fontWeight: FontWeight.w500),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          const SizedBox(height: 16),
      ],
    );
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: child,
        ),
      ),
    );
    return PopScope(
      canPop: false,
      // Going back leaves the app. It never opens it.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ColoredBox(
          color: _colors.background,
          child: SafeArea(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: <Widget>[
                        const SizedBox(height: 8),
                        FullDeviceFigure(
                          motion: _motion,
                          height: tight
                              ? 96
                              : ((size.height - 340) * 0.5).clamp(96, 240),
                          ink: _colors.foreground,
                          faint: Color.alphaBlend(
                            _colors.tint(_colors.mutedForeground, 0.35),
                            _colors.background,
                          ),
                          lost: _primary,
                        ),
                        const SizedBox(height: 24),
                        column(words),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // The buttons stay in view, and leave room to read the rest.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: maxPinnedTextScaleOf(context),
                  child: column(actions),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// What to call the device, and where it says what takes up its room.
  static (String, String) _device(Size size) {
    final phone = size.shortestSide < 600;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => (
        phone ? 'Your phone' : 'Your iPad',
        // ignore: tracker_lints/sentence_case, as iOS writes it
        'Settings › General › ${phone ? 'iPhone' : 'iPad'} Storage',
      ),
      TargetPlatform.android => (
        phone ? 'Your phone' : 'Your tablet',
        // ignore: tracker_lints/sentence_case, as Android writes it
        'Settings › Storage',
      ),
      TargetPlatform.macOS => (
        // ignore: tracker_lints/sentence_case, a name
        'Your Mac',
        // ignore: tracker_lints/sentence_case, as macOS writes it
        'System Settings › General › Storage',
      ),
      TargetPlatform.windows => ('Your PC', 'Settings › System › Storage'),
      _ => ('Your computer', 'Delete files you no longer need.'),
    };
  }
}

/// Comes down as the last plate lands. As wide as the page lets it be, so the
/// largest text size does not push the rest off the screen.
class _Headline extends StatelessWidget {
  const _Headline({
    required this.motion,
    required this.ink,
    required this.accent,
  });

  final Animation<double> motion;
  final Color ink;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final arrives = motion.drive(
      CurveTween(
        curve: const Interval(
          FullDeviceFigure.falls,
          FullDeviceFigure.lands,
          curve: Curves.easeInCubic,
        ),
      ),
    );
    return Semantics(
      header: true,
      label: 'Nothing will be saved.',
      excludeSemantics: true,
      child: FadeTransition(
        opacity: arrives,
        child: ScaleTransition(
          alignment: Alignment.centerLeft,
          scale: Tween<double>(begin: 1.12, end: 1).animate(arrives),
          child: SizedBox(
            width: double.infinity,
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Nothing',
                      style: TextStyle(color: accent),
                    ),
                    const TextSpan(text: ' will\nbe saved.'),
                  ],
                ),
                textScaler: TextScaler.noScaling,
                style: context.theme.typography.body.md.copyWith(
                  color: ink,
                  fontSize: 60,
                  height: 0.98,
                  letterSpacing: -2.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
