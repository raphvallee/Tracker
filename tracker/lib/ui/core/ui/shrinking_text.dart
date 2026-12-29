import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The most text grows where several columns share one line: past it a narrow
/// phone cuts names and numbers short.
const maxRowTextScale = 1.6;

/// One line that gives back what large text added before it is cut short, for
/// a place that cannot grow with it.
class ShrinkingText extends StatelessWidget {
  const ShrinkingText(
    this.text, {
    super.key,
    this.style,
    this.alignment = AlignmentDirectional.centerStart,
  });

  final String text;
  final TextStyle? style;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: constraints.maxWidth * math.max(1.0, scale),
          ),
          child: line,
        ),
      ),
    );
  }
}
