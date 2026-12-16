import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// The grip that reorders a row of a [ReorderableListView]. The whole box
/// takes the touch, not the icon alone, so a thumb that lands beside the
/// icon still lifts the row.
class DragGrip extends StatelessWidget {
  const DragGrip({super.key, required this.index});

  /// The row's place in the list.
  final int index;

  /// Its width and least height: past the 44 pt Apple asks of a touch target
  /// and the 48 dp Android does.
  static const size = 48.0;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    // The listener only hears touches its child takes: the fill takes them
    // all, an icon in an empty box would leave the room around it dead.
    child: ColoredBox(
      color: Colors.transparent,
      child: SizedBox(
        width: size,
        height: size,
        child: Icon(
          FLucideIcons.gripVertical,
          size: 22,
          color: context.theme.colors.mutedForeground,
        ),
      ),
    ),
  );
}
