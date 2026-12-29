import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// The outlined box on top of a settings page that draws part of the app
/// smaller, as it looks with that page's settings. A picture only: nothing
/// in it answers a tap, takes the focus or is read beyond [label].
class PreviewFrame extends StatelessWidget {
  const PreviewFrame({
    super.key,
    required this.label,
    required this.zoom,
    required this.height,
    this.color,
    required this.child,
  });

  /// What the picture shows, for screen readers.
  final String label;

  /// The size [child] is drawn at: 0.5 is half as large as in the app.
  final double zoom;

  /// The room inside, at the app's own size.
  final double height;

  /// Behind [child]; the muted surface by default.
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    excludeSemantics: true,
    child: IgnorePointer(
      child: ExcludeFocus(
        child: Container(
          height: height * zoom,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: color ?? context.theme.colors.muted,
            borderRadius: BorderRadius.circular(14),
          ),
          // Over the child, whose surface may be the page's.
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: context.theme.colors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              child: SizedBox(
                width: constraints.maxWidth / zoom,
                height: height,
                // Drawn to a fixed size, like a picture.
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.noScaling,
                    padding: EdgeInsets.zero,
                    // The same on a phone on its side.
                    size: const Size(375, 812),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
