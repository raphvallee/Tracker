import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// [data] with lines set closer and the largest sizes less far above the
/// rest, for large text.
///
/// The type scale gives its larger sizes up to twice their height as a line,
/// which suits a title on one line. In large text every title wraps, and its
/// lines then stand a word's height apart.
///
/// A title at twice its size also takes the page from what it is the title
/// of. What needs to be larger to be read is the small text, so the two
/// largest sizes grow less: the order of the sizes stays, their distance
/// does not. Text sizes for accessibility do both for the same reasons.
FThemeData largeTextTheme(FThemeData data, {required bool touch}) {
  final typography = data.typography;
  return FThemeData(
    colors: data.colors,
    touch: touch,
    typography: typography.copyWith(
      display: _closer(typography.display),
      body: _closer(typography.body),
    ),
    icons: data.icons,
    style: data.style,
    hapticFeedback: data.hapticFeedback,
  );
}

FTypeface _closer(FTypeface face) => face.copyWith(
  sm: _line(face.sm, 1.3),
  md: _line(face.md, 1.3),
  lg: _line(face.lg, 1.25),
  xl: _line(face.xl, 1.2),
  xl2: _line(face.xl2, 1.2, size: 24),
  xl3: _line(face.xl3, 1.15, size: 27),
);

TextStyle _line(TextStyle style, double most, {double? size}) {
  final height = style.height;
  final fontSize = style.fontSize;
  return style.copyWith(
    height: height == null || height <= most ? null : most,
    fontSize: size == null || fontSize == null || fontSize <= size
        ? null
        : size,
  );
}
