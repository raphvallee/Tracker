import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';
import 'package:tracker/ui/exercises/widgets/movement_weights_page.dart';

/// A group of the library on a page of its own: its exercises, under the
/// drawn movement when it is one. It follows the library while it is open, so an exercise edited from it shows its new name on return.
class ExerciseListPage extends StatelessWidget {
  const ExerciseListPage({
    super.key,
    required this.title,
    required this.library,
    required this.select,
    this.movement,
  });

  final String title;
  final ValueListenable<ExerciseLibrary> library;

  /// The exercises this page lists, from the library as it is now.
  final List<Exercise> Function(ExerciseLibrary library) select;

  /// The movement every exercise here does, drawn on top with what it works.
  final MovementPattern? movement;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: library,
    builder: (context, library, _) {
      final theme = context.theme;
      final exercises = select(library);
      final inSplit = exercises.where(library.inSplit).length;
      final quiet = theme.typography.body.xs.copyWith(
        color: theme.colors.mutedForeground,
      );
      return CustomScrollView(
        slivers: <Widget>[
          CustomAppBar(context, title: title),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            sliver: SliverToBoxAdapter(
              child: MaxWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (movement case final movement?) ...[
                      _MovementHeader(movement),
                      if (exercises.any(convertsAcrossGyms))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: ItemCard(
                            children: <FItem>[
                              FItem(
                                prefix: const AppIcon(
                                  FLucideIcons.arrowRightLeft,
                                ),
                                title: const NameText('Convert a weight'),
                                subtitle: const NameText(
                                  'From one machine to the others',
                                ),
                                suffix: const AppIcon(
                                  FLucideIcons.chevronRight,
                                ),
                                onPress: () => pushTo<void>(
                                  context,
                                  MovementWeightsPage(movement: movement),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (exercises.isNotEmpty && library.split != null) ...[
                      Text(
                        '${exerciseCount(exercises.length)}, '
                        '${inSplit == 0 ? 'none' : inSplit} in your split',
                        style: quiet,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (exercises.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Text(
                          'No exercises here any more.',
                          textAlign: TextAlign.center,
                          style: theme.typography.body.sm.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      )
                    else
                      ExerciseRows(library: library, exercises: exercises),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// A movement drawn large beside the muscles it works.
class _MovementHeader extends StatelessWidget {
  const _MovementHeader(this.movement);

  final MovementPattern movement;

  static String _names(List<Muscle> muscles) => andList([
    for (final muscle in muscles) muscleLabel(muscle).toLowerCase(),
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: <Widget>[
          MovementFigure(movement, size: 96),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Works ${_names(movement.primary)}',
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                if (movement.secondary.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Also ${_names(movement.secondary)}',
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The group with [key] in [grouping], as the library is now.
List<Exercise> groupExercises(
  ExerciseLibrary library,
  ExerciseGrouping grouping,
  String key,
) {
  for (final group in library.groupsBy(grouping)) {
    if (group.key == key) return group.exercises;
  }
  return const [];
}

/// Opens [group]'s exercises on a page of their own.
void openGroup(
  BuildContext context,
  ValueListenable<ExerciseLibrary> source,
  ExerciseGrouping grouping,
  LibraryGroup group,
) => pushTo(
  context,
  ExerciseListPage(
    title: group.title,
    library: source,
    select: (library) => groupExercises(library, grouping, group.key),
    movement: group.movement,
  ),
);
