import 'package:flutter/widgets.dart';

/// An icon that grows with the phone's text size, though not as far: beside
/// words twice the size it still reads, and leaves them their room. Every
/// icon of the app is one, so that none stays a dot beside large text.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });

  final IconData? icon;

  /// Its size at the normal text size. Null takes the [IconTheme]'s.
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// How far an icon grows.
  static const double maxScale = 1.5;

  /// How much larger than drawn an icon is in this text size.
  static double scaleOf(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(1.0, maxScale);

  /// [size] as large text draws it, for the room kept around an icon.
  static double sizeOf(BuildContext context, double size) =>
      size * scaleOf(context);

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: sizeOf(context, size ?? IconTheme.of(context).size ?? 24),
    color: color,
    semanticLabel: semanticLabel,
  );
}
