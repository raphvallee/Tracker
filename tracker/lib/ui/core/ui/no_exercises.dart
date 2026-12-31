import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';

/// Stands in for a list of exercises with nothing in it: why, and the ways
/// on.
class NoExercises extends StatelessWidget {
  /// The library itself is empty.
  const NoExercises.yet({super.key, required this.onNew})
    : icon = FLucideIcons.personStanding,
      title = 'No exercises in your library yet',
      message =
          'Add the exercises you train. Each one keeps its own history '
          'and best sets.',
      onClear = null;

  /// A search found nothing, [within] a muscle group when one is picked.
  const NoExercises.match({
    super.key,
    String? within,
    required VoidCallback this.onClear,
    required this.onNew,
  }) : icon = FLucideIcons.searchX,
       title = within == null
           ? 'No exercises match'
           : 'No exercises match in $within',
       message =
           'Try another name, a muscle or a piece of equipment, or add '
           'it as a new exercise.';

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onClear;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      children: <Widget>[
        AppIcon(icon, size: 28, color: theme.colors.mutedForeground),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (onClear case final onClear?)
              FButton(
                variant: .outline,
                size: .sm,
                onPress: onClear,
                child: const Text('Clear search'),
              ),
            FButton(
              size: .sm,
              onPress: onNew,
              child: const Text('New exercise'),
            ),
          ],
        ),
      ],
    );
  }
}
