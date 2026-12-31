import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/material_theme_bridge.dart';

/// Forui's neutral colors. In light mode its grey for quiet text and its red
/// have too little contrast on anything but white, where text this small needs
/// 4.5:1. The grey had 4.35:1 on the muted fill and 4.16:1 on the blue one, the
/// red 3.99:1 on its own tint, which is what a delete button is.
final _lightColors = FColors.neutralLight.copyWith(
  mutedForeground: const Color(0xFF666666),
  destructive: const Color(0xFFCC0009),
  error: const Color(0xFFCC0009),
);

/// The app's light and dark look: Forui's theme and the Material one made from
/// it. Made once: making them takes longer than a frame has.
class AppThemes {
  AppThemes._(this.light, this.dark)
    : materialLight = light.toCustomMaterialTheme(),
      materialDark = dark.toCustomMaterialTheme();

  factory AppThemes._made({required bool touch}) => AppThemes._(
    _theme(_lightColors, touch: touch),
    _theme(FColors.neutralDark, touch: touch),
  );

  final FThemeData light;
  final FThemeData dark;
  final ThemeData materialLight;
  final ThemeData materialDark;

  static final _touch = AppThemes._made(touch: true);
  static final _desktop = AppThemes._made(touch: false);

  /// The ones of this platform.
  static AppThemes get platform =>
      const <TargetPlatform>{
        .android,
        .iOS,
        .fuchsia,
      }.contains(defaultTargetPlatform)
      ? _touch
      : _desktop;

  static FThemeData _theme(FColors colors, {required bool touch}) {
    final typography = FTypography.inherit(colors: colors, touch: touch);
    final body = typography.body;
    return strengthenNavLabels(
      FThemeData(
        colors: colors,
        touch: touch,
        // Forui's smallest text is 10 for touch and 8 for a mouse. Apple asks
        // for 11 on a phone and 10 on a Mac.
        typography: typography.copyWith(
          body: body.copyWith(
            xs3: body.xs3.copyWith(fontSize: touch ? 11 : 10),
          ),
        ),
      ),
    );
  }

  FThemeData of(Brightness brightness) =>
      brightness == Brightness.light ? light : dark;
}
