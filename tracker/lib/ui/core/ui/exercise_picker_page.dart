import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/no_exercises.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/stepped_rows.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';

/// Picks one exercise of the whole library, by name or muscle group; pops
/// it, or nothing when left. Everything that asks for an exercise uses it.
class ExercisePickerPage extends StatefulWidget {
  const ExercisePickerPage({
    super.key,
    this.selectedId,
    this.taken = const {},
    this.takenNote = '',
  });

  /// The title of every page that asks for an exercise.
  static const title = 'Choose an exercise';

  /// The exercise in use now, ticked in the list.
  final int? selectedId;

  /// The exercises that cannot be picked again: greyed, with [takenNote]
  /// ("Already in this workout") under the name.
  final Set<int> taken;
  final String takenNote;

  @override
  State<ExercisePickerPage> createState() => _ExercisePickerPageState();
}

class _ExercisePickerPageState extends State<ExercisePickerPage>
    with DataRefresh {
  /// Every exercise, ordered and searched as the Exercises tab does.
  ExerciseLibrary _library = ExerciseLibrary(
    exercises: const [],
    now: DateTime.now(),
  );
  final _search = TextEditingController();
  String _query = '';
  MuscleGroup? _group;
  bool _loaded = false;

  /// The page's parts and rows, as last built.
  final KeptParts _kept = KeptParts();

  /// The rows built frame by frame as the page opens or its list changes.
  List<int> _steps = const [];

  /// The least room a row takes, and what is over the first one.
  static const double _rowHeight = 48;
  static const double _overRows = 200;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static int _rowsIn(double height) =>
      math.max(1, ((height - _overRows) / _rowHeight).ceil());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
      if (OpeningFrames.isFirst(context)) {
        _steps = [4, _rowsIn(mediaNow(context).size.height)];
      }
    }
  }

  /// Shows other exercises: the rows over the keyboard at once, the ones
  /// under it a frame later.
  void _show(VoidCallback change) {
    final media = mediaNow(context);
    setState(() {
      change();
      _steps = [
        _rowsIn(media.size.height - media.viewInsets.bottom),
        _rowsIn(media.size.height),
      ];
    });
  }

  void _onSearch(TextEditingValue value) {
    final query = value.text.trim();
    // Also told when only the caret moved.
    if (query != _query) _show(() => _query = query);
  }

  /// Read at once, so the page slides in with its list.
  void _load() => _library = ExerciseLibrary(
    exercises: [...?RepositoryScope.maybeOf(context)?.exercises.getAllSync()],
    now: DateTime.now(),
  );

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
  ];

  @override
  Future<void> refreshData() async => setState(_load);

  /// Adds the exercise the library lacks and picks it.
  Future<void> _addNew() async {
    final added = await openNewExercise(context, search: _query);
    if (added != null && mounted) closeOwnRoute(context, added);
  }

  static bool _inGroup(Exercise exercise, MuscleGroup group) => exercise
      .primaryMuscle
      .any((muscle) => Muscle.muscleToGroup[muscle] == group);

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final shown = [
      for (final exercise in _library.search(_query))
        if (group == null || _inGroup(exercise, group)) exercise,
    ];
    final places = {for (final (i, e) in shown.indexed) e.id: i};
    Widget chip(String label, MuscleGroup? value) => _kept.part(
      ('chip', value),
      [group == value],
      () => FButton(
        variant: group == value ? .secondary : .outline,
        size: .sm,
        mainAxisSize: .min,
        onPress: () => _show(() => _group = _group == value ? null : value),
        child: Text(label),
      ),
    );
    return CustomScrollView(
      slivers: <Widget>[
        _kept.part(
          'bar',
          const [],
          () => CustomAppBar(context, title: ExercisePickerPage.title),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _kept.part(
                    'search',
                    const [],
                    () => Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onFocusChange: (focused) {
                        if (focused) _library.prepareSearch();
                      },
                      child: FTextField(
                        hint: 'Search exercises',
                        control: FTextFieldControl.managed(
                          controller: _search,
                          onChange: _onSearch,
                        ),
                        textInputAction: TextInputAction.search,
                        prefixBuilder: (context, style, variants) =>
                            FTextField.prefixIconBuilder(
                              context,
                              style,
                              variants,
                              const AppIcon(FLucideIcons.search),
                            ),
                        clearable: (value) => value.text.isNotEmpty,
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
                        if (_library.exercises.any(
                          (exercise) => _inGroup(exercise, group),
                        ))
                          chip(muscleGroupLabel(group), group),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (shown.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            sliver: SliverToBoxAdapter(
              child: MaxWidth(
                child: _library.isEmpty
                    ? NoExercises.yet(onNew: _addNew)
                    : NoExercises.match(
                        within: group == null ? null : muscleGroupLabel(group),
                        onClear: _search.clear,
                        onNew: _addNew,
                      ),
              ),
            ),
          )
        else
          SteppedRows(
            run: (_query, _group),
            steps: _steps,
            count: shown.length,
            builder: (context, count) => SliverList.builder(
              itemCount: count,
              findChildIndexCallback: (key) =>
                  key is ValueKey<int> ? places[key.value] : null,
              itemBuilder: (context, index) => _row(
                shown[index],
                ExerciseLibrary.machineFoundBy(_query, shown[index]),
              ),
            ),
          ),
        const KeyboardRoom(),
      ],
    );
  }

  /// Kept by its exercise: one read again is another object. [foundBy] is
  /// the machine it was found by, when its name does not say why it is here.
  Widget _row(Exercise exercise, String? foundBy) {
    final taken = widget.taken.contains(exercise.id);
    return _kept.part(
      ('row', exercise.id),
      [
        identityHashCode(exercise),
        exercise.id == widget.selectedId,
        taken,
        foundBy,
      ],
      () => MaxWidth(
        key: ValueKey<int>(exercise.id),
        child: FItem(
          prefix: exercise.id == widget.selectedId
              ? const AppIcon(FLucideIcons.check, size: 18)
              : null,
          title: Text(
            exercise.title,
            style: taken
                ? TextStyle(color: context.theme.colors.mutedForeground)
                : null,
          ),
          subtitle: Text(
            taken
                ? widget.takenNote
                : foundBy != null
                ? 'Has $foundBy'
                : exercise.primaryMuscle.map(muscleLabel).join(', '),
            overflow: TextOverflow.ellipsis,
          ),
          onPress: taken ? null : () => closeOwnRoute(context, exercise),
        ),
      ),
    );
  }
}
