import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';

/// Picks one exercise of the whole library, by name or muscle group; pops
/// it, or nothing when left. Everything that asks for an exercise uses it.
class ExercisePickerPage extends StatefulWidget {
  const ExercisePickerPage({super.key, this.selectedId});

  /// The title of every page that asks for an exercise.
  static const title = 'Choose an exercise';

  /// The exercise in use now, ticked in the list.
  final int? selectedId;

  @override
  State<ExercisePickerPage> createState() => _ExercisePickerPageState();
}

class _ExercisePickerPageState extends State<ExercisePickerPage>
    with DataRefresh {
  /// Every exercise, A to Z.
  List<Exercise> _all = const [];
  String _query = '';
  MuscleGroup? _group;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final repo = RepositoryScope.maybeOf(context);
    final list = [...?await repo?.exercises.getAll()]
      ..sort((a, b) => a.title.compareTo(b.title));
    if (!mounted) return;
    setState(() => _all = list);
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _load();

  static bool _inGroup(Exercise exercise, MuscleGroup group) => exercise
      .primaryMuscle
      .any((muscle) => Muscle.muscleToGroup[muscle] == group);

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final shown = [
      for (final exercise in _all)
        if ((group == null || _inGroup(exercise, group)) &&
            exercise.title.toLowerCase().contains(_query))
          exercise,
    ];
    Widget chip(String label, MuscleGroup? value) => FButton(
      variant: group == value ? .secondary : .outline,
      size: .sm,
      mainAxisSize: .min,
      onPress: () => setState(() => _group = group == value ? null : value),
      child: Text(label),
    );
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: ExercisePickerPage.title),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  FTextField(
                    hint: 'Search exercises',
                    control: FTextFieldControl.managed(
                      onChange: (value) => setState(
                        () => _query = value.text.trim().toLowerCase(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      chip('All', null),
                      for (final group in muscleGroupOrder)
                        if (_all.any((exercise) => _inGroup(exercise, group)))
                          chip(muscleGroupLabel(group), group),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(bottom: keyboardClearanceOf(context)),
          sliver: SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final exercise = shown[index];
              return MaxWidth(
                child: FItem(
                  prefix: exercise.id == widget.selectedId
                      ? const Icon(FLucideIcons.check, size: 18)
                      : null,
                  title: Text(exercise.title),
                  subtitle: Text(
                    exercise.primaryMuscle
                        .map((muscle) => muscle.scientificName)
                        .join(', '),
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPress: () => Navigator.of(context).pop(exercise),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
