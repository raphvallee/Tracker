import 'dart:async';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTheme;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// Fades the whole app from one [look] to the next. A theme that changes color
/// by color builds everything on the screen again on every frame of the way, so
/// the app takes the new one at once, under a picture of the old one, and the
/// picture fades out over it: the same colors at every moment, and nothing is
/// built again as they change.
///
/// The picture stays whole for the few frames in which every [HeldLook] in view
/// takes the new look, one in each.
class LookFade extends StatefulWidget {
  const LookFade({super.key, required this.look, required this.child});

  final Object look;
  final Widget child;

  @override
  State<LookFade> createState() => _LookFadeState();
}

class _LookFadeState extends State<LookFade>
    with SingleTickerProviderStateMixin {
  final _picture = GlobalKey();
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: Motion.look)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _render?.uncover();
        });

  _RenderLookFade? get _render =>
      _picture.currentContext?.findRenderObject() as _RenderLookFade?;

  @override
  void didUpdateWidget(LookFade old) {
    super.didUpdateWidget(old);
    if (widget.look == old.look) return;
    // The last frame is still there, in the old look: this one has only begun.
    if (!(_render?.cover(MediaQuery.devicePixelRatioOf(context)) ?? false)) {
      return;
    }
    _fade.value = 0;
    if (_HeldLookState._covered) return;
    _HeldLookState._covered = true;
    SchedulerBinding.instance.addPostFrameCallback(_changeNext);
  }

  void _changeNext(Duration _) {
    if (!mounted) return;
    if (_HeldLookState._changeNextSeen()) {
      SchedulerBinding.instance.addPostFrameCallback(_changeNext);
      return;
    }
    _HeldLookState._covered = false;
    if (Motion.reduced(context)) {
      _fade.value = 1;
    } else {
      _fade.forward();
    }
  }

  @override
  void dispose() {
    _HeldLookState._covered = false;
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LookPicture(
    key: _picture,
    fade: _fade,
    child: RepaintBoundary(child: widget.child),
  );
}

class _LookPicture extends SingleChildRenderObjectWidget {
  const _LookPicture({super.key, required this.fade, required super.child});

  final Animation<double> fade;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLookFade(fade);
}

class _RenderLookFade extends RenderProxyBox {
  _RenderLookFade(this.fade);

  final Animation<double> fade;
  ui.Image? _picture;
  Size? _pictureSize;

  @override
  bool get isRepaintBoundary => true;

  /// Covers the app with a picture of what the last frame showed. False when
  /// there is none.
  bool cover(double pixelRatio) {
    final shown = layer;
    if (shown is! OffsetLayer || !hasSize || size.isEmpty) return false;
    final ui.Image picture;
    try {
      picture = shown.toImageSync(Offset.zero & size, pixelRatio: pixelRatio);
    } on Exception {
      return false;
    }
    _picture?.dispose();
    _picture = picture;
    _pictureSize = size;
    markNeedsPaint();
    return true;
  }

  void uncover() {
    if (_picture == null) return;
    _picture!.dispose();
    _picture = null;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    fade.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    fade.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _picture?.dispose();
    super.dispose();
  }

  @override
  void performLayout() {
    super.performLayout();
    // The screen turned: the picture is of another one.
    if (_pictureSize != size) uncover();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final picture = _picture;
    if (picture == null) return;
    context.canvas.drawImageRect(
      picture,
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
      offset & size,
      Paint()..color = Color.fromRGBO(0, 0, 0, 1 - fade.value),
    );
  }
}

/// Keeps a change of the theme or of a [DisplaySetting] from a page nobody
/// sees: a hidden tab, or a page under the one shown, keeps the look it has
/// until the change is over, then takes the new one in a frame of its own.
/// Shown before that, it takes it at once.
///
/// What is in view takes a new theme in a frame of its own too, while
/// [LookFade] covers it: a page with parts that each take a while to build
/// wraps each in one.
class HeldLook extends StatefulWidget {
  const HeldLook({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  State<HeldLook> createState() => _HeldLookState();
}

/// What themes set for the widgets under them.
typedef _Look = ({
  FThemeData forui,
  ThemeData material,
  IconThemeData icons,
  DefaultTextStyle text,
});

class _HeldLookState extends State<HeldLook> {
  /// Longer than the theme takes to fade in.
  static const _after = Duration(milliseconds: 300);

  /// The pages that are behind, which catch up one frame each.
  static final Set<_HeldLookState> _behind = {};
  static Timer? _catchUp;

  /// Whether [LookFade] covers the app now, and the ones in view that have yet
  /// to take the new theme under it.
  static bool _covered = false;
  static final Set<_HeldLookState> _covering = {};

  /// Has the next one in view take the new theme; false when all have.
  static bool _changeNextSeen() {
    if (_covering.isEmpty) return false;
    final state = _covering.first;
    _covering.remove(state);
    state.setState(() => state._look = null);
    return true;
  }

  _Look? _look;
  SettingsState? _settings;

  /// What was built with [_look]: given again as it is, nothing under it
  /// builds again.
  Widget? _built;

  /// The page in [_look]. A [Theme] reads the Cupertino theme and the
  /// selection style above it and hands a new Cupertino theme down each time
  /// they change, which builds every navigator and scroll view under it: it
  /// gets the ones of its own look, right above it.
  Widget _inLook(BuildContext context, _Look look) {
    final selection = DefaultSelectionStyle.of(context);
    return CupertinoTheme(
      data: CupertinoTheme.of(context),
      child: DefaultSelectionStyle(
        selectionColor: selection.selectionColor,
        cursorColor: selection.cursorColor,
        mouseCursor: selection.mouseCursor,
        child: Theme(
          data: look.material,
          child: FBasicTheme(
            data: look.forui,
            child: IconTheme(
              data: look.icons,
              child: look.text.wrap(context, widget.child),
            ),
          ),
        ),
      ),
    );
  }

  static void _nextIn(Duration time) {
    _catchUp?.cancel();
    _catchUp = _behind.isEmpty ? null : Timer(time, _next);
  }

  static void _next() {
    // Keep these frames out of animations: nobody sees the page anyway.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      _nextIn(_after);
      return;
    }
    final state = _behind.first;
    _behind.remove(state);
    state.setState(() => state._look = null);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _nextIn(Duration.zero),
    );
  }

  @override
  void didUpdateWidget(HeldLook old) {
    super.didUpdateWidget(old);
    if (!identical(old.child, widget.child)) _built = null;
  }

  void _caughtUp() {
    _covering.remove(this);
    _behind.remove(this);
    if (_behind.isEmpty) _catchUp?.cancel();
  }

  @override
  void dispose() {
    _caughtUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Look now = (
      forui: context.theme,
      material: Theme.of(context),
      icons: IconTheme.of(context),
      text: DefaultTextStyle.of(context),
    );
    final settings = SettingsScope.shownOf(context);
    final kept = _look;
    if (!widget.hidden && _covered && kept != null && kept.forui != now.forui) {
      _covering.add(this);
    } else if (!widget.hidden || kept == null) {
      if (kept != now) _built = null;
      _look = now;
      _settings = settings;
      _caughtUp();
    } else if (kept.forui != now.forui ||
        !SettingsScope.same(_settings, settings)) {
      _behind.add(this);
      _nextIn(_after);
    }
    final built = _built ??= _inLook(context, _look!);
    final shown = _settings;
    return shown == null ? built : SettingsScope.held(shown, child: built);
  }
}
