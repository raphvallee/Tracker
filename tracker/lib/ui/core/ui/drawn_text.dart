import 'package:flutter/widgets.dart';

/// [style] as a [Text] would show it here: bold while the phone asks for bold
/// text. For what a [TextPainter] measures or draws, which does not know.
TextStyle drawnTextStyle(BuildContext context, TextStyle style) =>
    MediaQuery.boldTextOf(context)
    ? style.copyWith(fontWeight: FontWeight.bold)
    : style;
