import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

/// One line of text that scrolls sideways when it does not fit, fading at
/// the side that hides more of it. Key it by [text] where the text can change,
/// so a new one starts at its beginning.
class SwipeableText extends StatefulWidget {
  const SwipeableText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  State<SwipeableText> createState() => _SwipeableTextState();
}

class _SwipeableTextState extends State<SwipeableText> {
  static const double _fade = 24;

  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Read while painting, when the text's width is known. Each fade grows
  /// with what is hidden on its side, so neither pops in.
  Shader _edges(Rect bounds) {
    final position = _controller.position;
    final width = math.max(bounds.width, 1);
    double stop(double hidden) =>
        (hidden.clamp(0, _fade) / width).clamp(0, 0.5).toDouble();
    return LinearGradient(
      colors: const <Color>[
        Colors.transparent,
        Colors.black,
        Colors.black,
        Colors.transparent,
      ],
      stops: <double>[
        0,
        stop(position.extentBefore),
        1 - stop(position.extentAfter),
        1,
      ],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        // A new closure per build: the mask repaints as the text scrolls.
        shaderCallback: (bounds) => _edges(bounds),
        child: child,
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          scrollbars: false,
          dragDevices: PointerDeviceKind.values.toSet(),
        ),
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ),
    );
  }
}
