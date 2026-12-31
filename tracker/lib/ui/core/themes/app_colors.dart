import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Forui's neutral colors. In light mode its grey for quiet text and its red
/// have too little contrast on anything but white, where text this small needs
/// 4.5:1. The grey had 4.35:1 on the muted fill and 4.16:1 on the blue one, the
/// red 3.99:1 on its own tint, which is what a delete button is.
final FColors lightColors = FColors.neutralLight.copyWith(
  mutedForeground: const Color(0xFF666666),
  destructive: const Color(0xFFCC0009),
  error: const Color(0xFFCC0009),
);

const FColors darkColors = FColors.neutralDark;

/// [lightColors] while the phone asks for more contrast: quiet text at 7:1 or
/// more, outlines at 3:1 or more, and fills that stand off the page.
final FColors lightContrastColors = FColors.neutralLight.copyWith(
  foreground: const Color(0xFF000000),
  primary: const Color(0xFF000000),
  primaryForeground: const Color(0xFFFFFFFF),
  secondary: const Color(0xFFDEDEDE),
  secondaryForeground: const Color(0xFF000000),
  muted: const Color(0xFFDEDEDE),
  mutedForeground: const Color(0xFF404040),
  destructive: const Color(0xFFB00008),
  destructiveForeground: const Color(0xFFFFFFFF),
  error: const Color(0xFFB00008),
  errorForeground: const Color(0xFFFFFFFF),
  border: const Color(0xFF767676),
);

/// [darkColors] while the phone asks for more contrast.
final FColors darkContrastColors = FColors.neutralDark.copyWith(
  foreground: const Color(0xFFFFFFFF),
  primary: const Color(0xFFFFFFFF),
  primaryForeground: const Color(0xFF000000),
  secondary: const Color(0xFF404040),
  secondaryForeground: const Color(0xFFFFFFFF),
  muted: const Color(0xFF404040),
  mutedForeground: const Color(0xFFD9D9D9),
  destructive: const Color(0xFFFF9C9E),
  destructiveForeground: const Color(0xFF000000),
  error: const Color(0xFFFF9C9E),
  errorForeground: const Color(0xFF000000),
  border: const Color(0xFF949494),
);

extension AppColors on FColors {
  /// Whether these are the ones for a phone that asks for more contrast.
  bool get highContrast =>
      identical(this, lightContrastColors) ||
      identical(this, darkContrastColors);

  /// [color] at [strength], from 0 to 1, for what a faint tint shows. Twice as
  /// strong with more contrast.
  Color tint(Color color, double strength) => color.withValues(
    alpha: highContrast ? math.min(1, 2 * strength) : strength,
  );
}
