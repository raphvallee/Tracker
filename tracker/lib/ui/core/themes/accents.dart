import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/ui/core/themes/app_colors.dart';

/// The two accents layered on the neutral Forui theme, each with one job:
/// blue marks a live workout, the actions that start one and the selected
/// tab, amber marks split edits that are not saved yet.
class TrackerAccents {
  const TrackerAccents._({
    required this.live,
    required this.liveForeground,
    required this.liveSoft,
    required this.draft,
    required this.draftSoft,
    required this.draftInk,
    required this.draftLine,
  });

  /// Fills (Start, Log, checks), the timer and the current-set outline.
  final Color live;

  /// Text and icons on [live].
  final Color liveForeground;

  /// Background of logged set rows.
  final Color liveSoft;

  /// Dots and outlines of changed set chips.
  final Color draft;

  /// Background of "Edited" tags, changed chips and the unsaved strip.
  final Color draftSoft;

  /// Text on [draftSoft].
  final Color draftInk;

  /// Border of edited exercise blocks.
  final Color draftLine;

  static const _light = TrackerAccents._(
    live: Color(0xFF1E4FD6),
    liveForeground: Color(0xFFFFFFFF),
    liveSoft: Color(0xFFEBF0FD),
    draft: Color(0xFFD97706),
    draftSoft: Color(0xFFFEF3C7),
    draftInk: Color(0xFF92400E),
    draftLine: Color(0xFFF1CD83),
  );

  static const _dark = TrackerAccents._(
    live: Color(0xFF7096FF),
    liveForeground: Color(0xFF0A0A0A),
    liveSoft: Color(0xFF16213D),
    draft: Color(0xFFF59E0B),
    draftSoft: Color(0xFF3A2A0C),
    draftInk: Color(0xFFFCD34D),
    draftLine: Color(0xFF6B4E16),
  );

  /// [_light] and [_dark] while the phone asks for more contrast.
  static const _lightContrast = TrackerAccents._(
    live: Color(0xFF153CA8),
    liveForeground: Color(0xFFFFFFFF),
    liveSoft: Color(0xFFC9D8FB),
    draft: Color(0xFFA85B00),
    draftSoft: Color(0xFFFDE68A),
    draftInk: Color(0xFF6B2D08),
    draftLine: Color(0xFFA85B00),
  );

  static const _darkContrast = TrackerAccents._(
    live: Color(0xFFA3BCFF),
    liveForeground: Color(0xFF000000),
    liveSoft: Color(0xFF24407F),
    draft: Color(0xFFFBBF24),
    draftSoft: Color(0xFF5C4210),
    draftInk: Color(0xFFFDE68A),
    draftLine: Color(0xFFFBBF24),
  );

  static TrackerAccents of(BuildContext context) {
    final colors = context.theme.colors;
    return forBrightness(colors.brightness, highContrast: colors.highContrast);
  }

  static TrackerAccents forBrightness(
    Brightness brightness, {
    bool highContrast = false,
  }) => switch ((brightness, highContrast)) {
    (Brightness.light, false) => _light,
    (Brightness.light, true) => _lightContrast,
    (Brightness.dark, false) => _dark,
    (Brightness.dark, true) => _darkContrast,
  };
}
