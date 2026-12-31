import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// The bottom bar's surface and the glow that slides over it: it grows out of
/// the current tab, stays under the finger from tab to tab, and once let go
/// settles on the picked tab and shrinks into its icon. The phone ticks as the
/// finger crosses onto another tab.
///
/// The glow is also what colors the tabs: whatever it covers is drawn in the
/// blue accent, so an icon turns blue just as far as the glow has crossed it,
/// and at rest the selected tab is blue. The bar inside must therefore have
/// no background of its own and draw every tab in its resting color.
///
/// A touch that starts on the tabs keeps its glow wherever the finger goes,
/// off the bar or the screen too, and letting go opens the tab the glow is on.
/// The bar picks the tab for a finger let go on one, which shows as a new
/// [index]; [onPick] is for every other place. A touch the system takes over
/// (the swipe home) picks nothing.
class TabGlow extends StatefulWidget {
  const TabGlow({
    super.key,
    required this.index,
    required this.length,
    required this.onPick,
    required this.decoration,
    required this.child,
    this.raised = const {},
  });

  /// The space the bar keeps around its row of tabs.
  static const double barPadding = 5;

  final int index;
  final int length;

  /// Opens the tab the glow was let go on, when the bar did not.
  final ValueChanged<int> onPick;

  /// The bar's background, under the glow.
  final Decoration decoration;

  /// How much higher than the others a tab draws its icon.
  final Map<int, double> raised;

  final Widget child;

  @override
  State<TabGlow> createState() => _TabGlowState();
}

class _TabGlowState extends State<TabGlow> with SingleTickerProviderStateMixin {
  late final _GlowMotion _motion = _GlowMotion(widget.index);
  late final Ticker _ticker = createTicker(_tick);
  Duration _lastTick = Duration.zero;
  int? _pointer;

  /// The tab the glow is held on, the one letting go opens.
  int _touched = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.reduced = Motion.reduced(context);
  }

  @override
  void didUpdateWidget(TabGlow old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _motion.select(widget.index);
    _run();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1000;
    _lastTick = elapsed;
    if (dt > 0) _motion.advance(dt);
    if (_motion.settled) _ticker.stop();
  }

  void _run() {
    if (_ticker.isActive) return;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  Rect get _row => (Offset.zero & context.size!).deflate(TabGlow.barPadding);

  /// Where a touch is along the tabs (0 is the middle of the first one),
  /// however far above or below them. Past either end it is on the last tab.
  double _tabAt(Offset position) {
    final row = _row;
    final tab = (position.dx - row.left) / row.width * widget.length - 0.5;
    return tab.clamp(0, widget.length - 1).toDouble();
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kPrimaryButton == 0) return;
    if (!_row.contains(event.localPosition)) return;
    final tab = _tabAt(event.localPosition);
    _pointer = event.pointer;
    _touched = tab.round();
    _motion.hold(tab);
    _run();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final tab = _tabAt(event.localPosition);
    final touched = tab.round();
    if (touched != _touched) Haptics.tick();
    _touched = touched;
    _motion.hold(tab);
    _run();
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final picked = _tabAt(event.localPosition).round();
    _motion.release(picked);
    _run();
    // A bar that picked this tab itself shows it as the new index by the next
    // frame. Picking it again would count as a second tap on it, which takes
    // its pages back to the first one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.index != picked) widget.onPick(picked);
    });
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _motion.release(widget.index);
    _run();
  }

  @override
  Widget build(BuildContext context) {
    final live = TrackerAccents.of(context).live;
    return RepaintBoundary(
      child: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: DecoratedBox(
          decoration: widget.decoration,
          child: CustomPaint(
            painter: _GlowPainter(
              motion: _motion,
              color: context.theme.colors.tint(live, 0.15),
              length: widget.length,
              raised: widget.raised,
            ),
            child: AnimatedBuilder(
              animation: _motion,
              builder: (context, child) => ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) => _colorUnderGlow(bounds, live),
                child: child,
              ),
              child: _GlowScope(
                motion: _motion,
                index: widget.index,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [live] where the glow is, nothing beside it.
  Shader _colorUnderGlow(Rect bounds, Color live) {
    final glow = _motion.colored(bounds.size, widget.length);
    final clear = live.withValues(alpha: 0);
    double stop(double x) => (x / bounds.width).clamp(0, 1);
    return LinearGradient(
      colors: [clear, live, live, clear],
      stops: [
        stop(glow.left - 0.5),
        stop(glow.left + 0.5),
        stop(glow.right - 0.5),
        stop(glow.right + 0.5),
      ],
    ).createShader(bounds);
  }
}

/// A tab's icon, which swells for a moment as the glow shrinks into it.
class TabGlowIcon extends StatelessWidget {
  const TabGlowIcon({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_GlowScope>()!;
    if (index != scope.index) return child;
    return AnimatedBuilder(
      animation: scope.motion,
      builder: (context, child) => Transform.scale(
        scale: 1 + scope.motion.swell * 0.13,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: child,
    );
  }
}

class _GlowScope extends InheritedWidget {
  const _GlowScope({
    required this.motion,
    required this.index,
    required super.child,
  });

  final _GlowMotion motion;
  final int index;

  @override
  bool updateShouldNotify(_GlowScope old) =>
      old.index != index || old.motion != motion;
}

/// Where the glow is and how much of it there is. Positions are in tabs, so
/// the bar's width does not matter, and times in milliseconds.
class _GlowMotion extends ChangeNotifier {
  _GlowMotion(int index) : _goal = index.toDouble(), _position = index + 0.0;

  static final double _enter = Motion.state.inMilliseconds.toDouble();
  static final double _exit = Motion.roomOut.inMilliseconds.toDouble();

  /// Critically damped, so the glow settles on a tab without passing it.
  static const double _stiffness = 0.00042;

  bool reduced = false;

  /// The touch, while one is on the tabs.
  double? _finger;

  /// The tab to settle on.
  double _goal;
  double _position;
  double _velocity = 0;

  /// What was left between the glow and the finger when it touched down,
  /// closed quickly from there.
  double _lag = 0;

  /// [_velocity], smoothed for the stretch.
  double _speed = 0;

  /// How much of the glow is there, 0 to 1.
  double _presence = 0;

  /// Whether it has been there in full, which a quick tap waits for before
  /// the glow leaves again.
  bool _whole = false;

  double swell = 0;

  bool get _arrived => (_position - _goal).abs() < 0.04;

  /// Settled under a finger only where the finger puts the glow: a finger
  /// that moves on after resting must start it again, though nothing has
  /// moved yet when its first frame asks.
  bool get settled {
    final finger = _finger;
    if (finger == null) {
      return _presence == 0 && swell < 0.004 && _position == _goal;
    }
    return _presence == 1 &&
        _position == _heldAt(finger) &&
        _lag.abs() < 0.001 &&
        _speed.abs() < 0.00001;
  }

  /// Where the glow sits under [finger].
  double _heldAt(double finger) => reduced ? finger : _catch(finger) + _lag;

  void hold(double finger) {
    if (_finger == null) {
      if (_presence == 0) _appear();
      _lag = _position - _catch(finger);
    }
    _finger = finger;
  }

  void release(int goal) {
    _finger = null;
    _goal = goal.toDouble();
  }

  /// A tab picked by the bar, or from anywhere else in the app.
  void select(int goal) {
    _goal = goal.toDouble();
    if (_finger != null || _arrived || _presence > 0) return;
    _appear();
  }

  /// Starts the glow growing. From here it grows in full even if the touch is
  /// gone before the next frame.
  void _appear() {
    _whole = false;
    _presence = double.minPositive;
  }

  /// The glow rests on each tab a little before it slips to the next one.
  static double _catch(double finger) {
    final tab = finger.roundToDouble();
    final d = finger - tab;
    return tab + d * (0.45 + 2.2 * d * d);
  }

  static double _ease(double from, double to, double tau, double dt) =>
      to + (from - to) * math.exp(-dt / tau);

  void advance(double dt) {
    final finger = _finger;
    if (reduced) {
      _position = finger ?? _goal;
      _presence = finger == null ? 0 : 1;
      _lag = _velocity = _speed = swell = 0;
      notifyListeners();
      return;
    }

    final before = _position;
    if (finger != null) {
      _lag = _ease(_lag, 0, 45, dt);
      _position = _heldAt(finger);
      _velocity = (_position - before) / dt;
    } else {
      final damping = 2 * math.sqrt(_stiffness);
      final steps = (math.min(dt, 1000) / 4).ceil();
      final step = math.min(dt, 1000) / steps;
      for (var i = 0; i < steps; i++) {
        final pull = -_stiffness * (_position - _goal) - damping * _velocity;
        _velocity += pull * step;
        _position += _velocity * step;
      }
      if ((_position - _goal).abs() < 0.002 && _velocity.abs() < 0.00003) {
        _position = _goal;
        _velocity = 0;
      }
    }
    _speed = _ease(_speed, _velocity, 55, dt);

    final leaving = finger == null && _whole && _arrived;
    if (finger != null || (!_whole && _presence > 0)) {
      _presence = math.min(1, _presence + dt / _enter);
      if (_presence == 1) _whole = true;
    } else if (leaving) {
      _presence = math.max(0, _presence - dt / _exit);
    }
    swell = _ease(
      swell,
      leaving ? math.sin(math.pi * (1 - _presence)) : 0,
      25,
      dt,
    );
    notifyListeners();
  }

  /// The glow at its full size in a bar of [size], longer and flatter the
  /// faster it goes, its front staying under the finger.
  Rect fullRect(Size size, int length) {
    final tab = (size.width - 2 * TabGlow.barPadding) / length;
    final stretch = (_speed * tab * 16).clamp(-26.0, 26.0);
    return Rect.fromCenter(
      center: Offset(
        TabGlow.barPadding + tab * (_position + 0.5) - stretch / 2,
        size.height / 2,
      ),
      width: math.min(tab - 6, size.height * 1.45) + stretch.abs(),
      height: size.height - 6 - stretch.abs() * 0.22,
    );
  }

  /// What the glow colors: its own width between two tabs, and all of a tab
  /// it is on, so the glow shrinking into the icon leaves the label blue.
  Rect colored(Size size, int length) {
    final full = fullRect(size, length);
    final away = (_position - _position.round()).abs();
    final onTab = math.max(0.0, 1 - away * 5);
    return Rect.fromCenter(
      center: full.center,
      width: _iconGlow + (full.width - _iconGlow) * math.max(_grown, onTab),
      height: full.height,
    );
  }

  /// What is drawn of it: at the icon while it comes and goes, else in full.
  Rect rect(Size size, int length, Map<int, double> raised) {
    final low = _position.floor();
    double rise(int tab) => raised[tab] ?? 0;
    final iconRise =
        rise(low) + (rise(low + 1) - rise(low)) * (_position - low);
    final full = fullRect(size, length);
    final atIcon = Rect.fromCenter(
      // The tab's own padding and half an icon under the bar's padding.
      center: Offset(full.center.dx, TabGlow.barPadding + 17 - iconRise),
      width: _iconGlow,
      height: _iconGlow,
    );
    return Rect.lerp(atIcon, full, _grown)!;
  }

  /// The size the glow grows from and shrinks to, behind an icon.
  static const double _iconGlow = 26;

  double get _grown => _presence * _presence * (3 - 2 * _presence);

  double get opacity => math.min(1, _presence * 1.9);
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({
    required this.motion,
    required this.color,
    required this.length,
    required this.raised,
  }) : super(repaint: motion);

  final _GlowMotion motion;
  final Color color;
  final int length;
  final Map<int, double> raised;

  @override
  void paint(Canvas canvas, Size size) {
    if (motion.opacity == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        motion.rect(size, length, raised),
        const Radius.circular(15),
      ),
      Paint()..color = color.withValues(alpha: color.a * motion.opacity),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.motion != motion ||
      old.color != color ||
      old.length != length ||
      old.raised != raised;
}
