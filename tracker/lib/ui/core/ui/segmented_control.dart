import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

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
///
/// In large text the choices that no longer fit side by side at a size worth
/// reading go on more rows: four as two by two, any others one under the
/// other. There a tap chooses, as a slide down the track would scroll the
/// page.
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

  /// The room a label keeps free on either side.
  static const double _labelInset = 4;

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

  /// How far the labels of a row may shrink in large text before the
  /// choices go on more rows instead.
  static const double _leastFit = 0.85;

  /// How wide the longest label is at the phone's text size.
  double _widest(BuildContext context, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context);
    var widest = 0.0;
    for (final segment in widget.segments) {
      final painter = TextPainter(
        text: TextSpan(
          text: segment.label,
          style: bold ? style.copyWith(fontWeight: FontWeight.bold) : style,
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  /// How many choices a row holds: all of them, unless large text asks for
  /// more rows.
  int _columns(BuildContext context, double width, double widest) {
    final count = widget.segments.length;
    if (!isTightOf(context)) return count;
    bool fits(int columns) =>
        (width / columns - 2 * _labelInset) / widest >= _leastFit;
    if (fits(count)) return count;
    return count == 4 && fits(2) ? 2 : 1;
  }

  /// The text size every label gets: large text shrinks all of them to what
  /// the longest one has room for. One size across the track, or a short
  /// label reads as more important than a long one.
  TextScaler _labelScaler(
    BuildContext context,
    TextStyle style,
    double room,
    double widest,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    if (widest <= room) return scaler;
    final size = style.fontSize ?? 13;
    final fit = math.max(room / widest, widget.minLabelScale ?? 0);
    return TextScaler.linear(scaler.scale(size) / size * fit);
  }

  /// A label that shrinks to its segment.
  Widget _fittedLabel(Segment<T> segment) {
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

  /// A label past [SegmentedControl.minLabelScale] is cut; any other still
  /// too long by a rounding shrinks the rest of the way.
  Widget _label(BuildContext context, Segment<T> segment, TextScaler scaler) {
    // With room to spare each label shrinks on its own, and only the one
    // that is too long.
    if (!isTightOf(context)) return _fittedLabel(segment);
    final text = Text(
      segment.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textScaler: scaler,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _labelInset),
      child: widget.minLabelScale != null
          ? text
          : FittedBox(fit: BoxFit.scaleDown, child: text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final segments = widget.segments;
    final count = segments.length;
    final position = widget.position;
    final picked =
        _sliding ??
        (position != null ? position.round().clamp(0, count - 1) : _picked);
    _at =
        position?.clamp(0.0, (count - 1).toDouble()) ??
        (picked >= 0 ? picked.toDouble() : _at);
    // Driven by a drag: no slide of its own, it is already following.
    final duration = position != null
        ? Duration.zero
        : Motion.of(context, Motion.state);
    final style = theme.typography.body.sm.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    final raised = AnimatedOpacity(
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
    );
    Widget choice(int i, TextScaler scaler) => FTappable(
      semanticsLabel: segments[i].semantics ?? segments[i].label,
      excludeSemantics: true,
      selected: i == picked,
      onPress: () => _press(segments[i].value),
      child: Center(
        child: AnimatedDefaultTextStyle(
          duration: duration,
          curve: Motion.enter,
          style: style.copyWith(
            color: i == picked
                ? theme.colors.foreground
                : theme.colors.mutedForeground,
          ),
          child: _label(context, segments[i], scaler),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final inner = constraints.maxWidth - 2 * _inset;
        final widest = _widest(context, style);
        final columns = _columns(context, inner, widest);
        final scaler = _labelScaler(
          context,
          style,
          inner / columns - 2 * _labelInset,
          widest,
        );
        if (columns < count) {
          return _rows(context, columns, inner, scaler, raised, choice);
        }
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
                      -1 + 2 * _at / (count - 1),
                      0,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: 1 / count,
                      heightFactor: 1,
                      child: raised,
                    ),
                  ),
                ),
                // Over the track's full height and more, so each is easy to
                // hit.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _inset),
                  child: Row(
                    children: <Widget>[
                      for (var i = 0; i < count; i++)
                        Expanded(child: choice(i, scaler)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The choices on rows of [columns], for large text.
  Widget _rows(
    BuildContext context,
    int columns,
    double inner,
    TextScaler scaler,
    Widget raised,
    Widget Function(int index, TextScaler scaler) choice,
  ) {
    final count = widget.segments.length;
    final rows = (count / columns).ceil();
    // A row is as tall as its text asks, and never less than a finger does.
    final rowHeight = math.max(
      SegmentedControl.minTarget,
      scaler.scale(13) * 1.3 + 14,
    );
    final width = inner / columns;
    Offset cell(int i) =>
        Offset((i % columns) * width, (i ~/ columns) * rowHeight);
    final from = _at.floor().clamp(0, count - 1);
    final to = _at.ceil().clamp(0, count - 1);
    final at = Offset.lerp(cell(from), cell(to), _at - from)!;
    return Container(
      height: rows * rowHeight + 2 * _inset,
      padding: const EdgeInsets.all(_inset),
      decoration: BoxDecoration(
        color: context.theme.colors.muted,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Stack(
        children: <Widget>[
          AnimatedPositionedDirectional(
            duration: widget.position != null
                ? Duration.zero
                : Motion.of(context, Motion.state),
            curve: Motion.enter,
            start: at.dx,
            top: at.dy,
            width: width,
            height: rowHeight,
            child: raised,
          ),
          for (var i = 0; i < count; i++)
            PositionedDirectional(
              start: cell(i).dx,
              top: cell(i).dy,
              width: width,
              height: rowHeight,
              child: choice(i, scaler),
            ),
        ],
      ),
    );
  }
}
