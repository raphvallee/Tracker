import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// One choice of a [SegmentedControl]: its value, what it is called and,
/// when that is short for something, what a screen reader says.
class Segment<T> {
  const Segment(this.value, this.label, {this.semantics});

  final T value;
  final String label;
  final String? semantics;
}

/// Two to five choices in one muted track; the picked one sits raised on it,
/// and slides over when another is picked. A [value] none of them has leaves
/// the track without a raised one. A tap on the picked one answers too.
///
/// A finger can also slide the raised one along, as on iOS: it follows, and
/// the choice is made on letting go. The slide is the control's own, so it
/// never swipes the page back.
///
/// Content a finger drags elsewhere can drive the raised one instead, with
/// [position]: it follows that drag 1:1, settling onto [value] when the
/// drag lands.
class SegmentedControl<T> extends StatefulWidget {
  const SegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChange,
    this.height = minTarget,
    this.minLabelScale,
    this.position,
  });

  final List<Segment<T>> segments;
  final T value;
  final ValueChanged<T> onChange;

  /// Where the raised one sits, as a segment index (2.4 is between the
  /// third and fourth), while something else is dragged. Null lets [value]
  /// place it, sliding as usual.
  final double? position;

  /// How tall the track looks. A shorter one still answers on [minTarget].
  final double height;

  /// How far a label too long for its segment may shrink before it is cut
  /// ("B Dumbbell Bul..."), for labels nobody chose the length of. Null
  /// shrinks it as far as it takes.
  final double? minLabelScale;

  /// The smallest height a finger gets.
  static const double minTarget = 44;

  @override
  State<SegmentedControl<T>> createState() => _SegmentedControlState<T>();
}

class _SegmentedControlState<T> extends State<SegmentedControl<T>> {
  static const double _inset = 3;

  /// Where the raised one sits, as a segment index; it fades out in place
  /// when nothing is picked.
  double _at = 0;

  /// The segment under the finger while it slides.
  int? _sliding;

  int get _picked => widget.segments.indexWhere((s) => s.value == widget.value);

  void _press(T value) {
    if (value != widget.value) Haptics.tick();
    widget.onChange(value);
  }

  void _slideTo(Offset position) {
    final count = widget.segments.length;
    final share = position.dx / context.size!.width;
    final along = Directionality.of(context) == TextDirection.rtl
        ? 1 - share
        : share;
    final at = (along * count).floor().clamp(0, count - 1);
    if (at == _sliding) return;
    final from = _sliding ?? _picked;
    setState(() => _sliding = at);
    if (at != from) Haptics.tick();
  }

  void _endSlide() {
    final at = _sliding;
    if (at == null) return;
    setState(() => _sliding = null);
    final value = widget.segments[at].value;
    if (value != widget.value) widget.onChange(value);
  }

  /// Large text shrinks to its segment.
  Widget _label(Segment<T> segment) {
    final minScale = widget.minLabelScale;
    if (minScale == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(segment.label, maxLines: 1),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth / minScale,
            ),
            child: Text(
              segment.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final segments = widget.segments;
    final position = widget.position;
    final picked =
        _sliding ??
        (position != null
            ? position.round().clamp(0, segments.length - 1)
            : _picked);
    _at =
        position?.clamp(0.0, (segments.length - 1).toDouble()) ??
        (picked >= 0 ? picked.toDouble() : _at);
    // Driven by a drag: no slide of its own, it is already following.
    final duration = position != null
        ? Duration.zero
        : Motion.of(context, Motion.state);
    return GestureDetector(
      onHorizontalDragStart: (details) => _slideTo(details.localPosition),
      onHorizontalDragUpdate: (details) => _slideTo(details.localPosition),
      onHorizontalDragEnd: (_) => _endSlide(),
      onHorizontalDragCancel: () {
        if (_sliding != null) setState(() => _sliding = null);
      },
      child: SizedBox(
        height: math.max(widget.height, SegmentedControl.minTarget),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Container(
              height: widget.height,
              padding: const EdgeInsets.all(_inset),
              decoration: BoxDecoration(
                color: theme.colors.muted,
                borderRadius: BorderRadius.circular(9),
              ),
              child: AnimatedAlign(
                duration: duration,
                curve: Motion.enter,
                alignment: AlignmentDirectional(
                  -1 + 2 * _at / (segments.length - 1),
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / segments.length,
                  heightFactor: 1,
                  child: AnimatedOpacity(
                    duration: duration,
                    curve: Motion.enter,
                    opacity: picked < 0 ? 0 : 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        // Raised: the page's white in light mode, a lighter step
                        // of the track in dark mode (the page's black would sink).
                        color: theme.colors.brightness == Brightness.dark
                            ? Color.alphaBlend(
                                theme.colors.tint(theme.colors.foreground, 0.1),
                                theme.colors.muted,
                              )
                            : theme.colors.background,
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Over the track's full height and more, so each is easy to hit.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _inset),
              child: Row(
                children: <Widget>[
                  for (final (i, segment) in segments.indexed)
                    Expanded(
                      child: FTappable(
                        semanticsLabel: segment.semantics ?? segment.label,
                        excludeSemantics: true,
                        selected: i == picked,
                        onPress: () => _press(segment.value),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: duration,
                            curve: Motion.enter,
                            style: theme.typography.body.sm.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: i == picked
                                  ? theme.colors.foreground
                                  : theme.colors.mutedForeground,
                            ),
                            child: _label(segment),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
