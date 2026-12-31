import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';
import 'package:tracker/ui/core/themes/material_theme_bridge.dart';

/// The app's light and dark look: Forui's theme and the Material one made from
/// it. Made once: making them takes longer than a frame has.
class AppThemes {
  AppThemes._(this.light, this.dark)
    : materialLight = light.toCustomMaterialTheme(),
      materialDark = dark.toCustomMaterialTheme();

  final FThemeData light;
  final FThemeData dark;
  final ThemeData materialLight;
  final ThemeData materialDark;

  static AppThemes _normal({required bool touch}) => AppThemes._(
    _theme(lightColors, touch: touch),
    _theme(darkColors, touch: touch),
  );

  static AppThemes _contrast({required bool touch}) => AppThemes._(
    _theme(lightContrastColors, touch: touch),
    _theme(darkContrastColors, touch: touch),
  );

  // Each is only made when it is asked for.
  static final _touch = _normal(touch: true);
  static final _desktop = _normal(touch: false);
  static final _touchContrast = _contrast(touch: true);
  static final _desktopContrast = _contrast(touch: false);

  /// The ones of this platform. [highContrast] is the phone's own setting
  /// (Increase Contrast on iOS, contrast on Android), which has no copy in the
  /// app.
  static AppThemes platform({required bool highContrast}) {
    final touch = const <TargetPlatform>{
      .android,
      .iOS,
      .fuchsia,
    }.contains(defaultTargetPlatform);
    return switch ((touch, highContrast)) {
      (true, false) => _touch,
      (true, true) => _touchContrast,
      (false, false) => _desktop,
      (false, true) => _desktopContrast,
    };
  }

  /// [platform], with the setting as it is now: [context] builds again when it
  /// changes.
  static AppThemes platformOf(BuildContext context) =>
      platform(highContrast: MediaQuery.highContrastOf(context));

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
