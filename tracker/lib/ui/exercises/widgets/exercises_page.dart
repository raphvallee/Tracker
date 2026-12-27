import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';
import 'package:tracker/ui/exercises/widgets/library_tiles.dart';
import 'package:tracker/ui/exercises/widgets/read_library.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// The Exercises tab: a search field over the library, then the library as
/// tiles by muscle, movement or equipment, or the exercises trained last.
class ExercisesPage extends StatefulWidget {
  const ExercisesPage({super.key, this.initialLibrary});

  /// The library to show before (or instead of, without a repository) the
  /// first read.
  final ExerciseLibrary? initialLibrary;

  @override
  State<ExercisesPage> createState() => _ExercisesPageState();
}

class _ExercisesPageState extends State<ExercisesPage>
    with DataRefresh, NewDay {
  late final ValueNotifier<ExerciseLibrary> _library = ValueNotifier(
    widget.initialLibrary ??
        ExerciseLibrary(exercises: const [], now: DateTime.now()),
  );
  final _query = TextEditingController();

  /// The text the page shows the results of.
  String _searched = '';

  /// The parts a letter typed does not change, as last built.
  final KeptParts _kept = KeptParts();
  final _tilesKey = GlobalKey<LibraryTilesState>();
  final List<StreamSubscription<void>> _settingsChanges = [];
  late bool _loaded = widget.initialLibrary != null;
  bool _failed = false;
  bool _started = false;
  int _reads = 0;

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.sessions.watchChanges(),
    repo.splits.watchChanges(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (RepositoryScope.maybeOf(context) == null) {
      _loaded = true;
      return;
    }
    // Making another split current changes what is in the split, and a new
    // (or undone) training block changes whose workouts count.
    if (SettingsCubit.maybeOf(context) case final settings?) {
      _settingsChanges.add(
        settings
            .changesOf((state) => (state.currentSplitId, state.blockStart))
            .listen((_) => markStale()),
      );
    }
    unawaited(refreshData());
  }

  /// Rows say how long ago an exercise was done: read again on a new day.
  @override
  void onNewDay() => markStale();

  @override
  void dispose() {
    for (final changes in _settingsChanges) {
      unawaited(changes.cancel());
    }
    _library.dispose();
    _query.dispose();
    super.dispose();
  }

  /// Reads the library, every workout and the splits again; a read
  /// overtaken by a newer one is dropped, failed or not.
  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final read = ++_reads;
    try {
      final library = await readExerciseLibrary(context, repo);
      if (!mounted || read != _reads) return;
      _library.value = library;
      setState(() {
        _loaded = true;
        _failed = false;
      });
    } catch (error, stack) {
      AppLog.error('exercises', error, stack);
      if (!mounted || read != _reads) return;
      setState(() => _failed = true);
    }
  }

  void _onSearch(TextEditingValue value) {
    // Also told when only the caret moved.
    if (value.text == _searched) return;
    final started = _searched.trim().isEmpty;
    setState(() => _searched = value.text);
    if (!started || _searched.trim().isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _tilesKey.currentState?.startOver(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = _library.value;
    final searching = _searched.trim().isNotEmpty;
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: 'Exercises',
          actionButton: (
            title: 'New',
            onPressed: () => openNewExercise(context),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          sliver: SliverToBoxAdapter(
            child: MaxWidth(
              child: _failed && library.isEmpty
                  ? LoadError(
                      message: 'Could not load your exercises.',
                      onRetry: refreshData,
                    )
                  : !_loaded
                  ? const SizedBox.shrink()
                  : library.isEmpty
                  ? const _EmptyLibrary()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (_failed) ...[
                          LoadError(
                            message: 'Could not refresh your exercises.',
                            onRetry: refreshData,
                          ),
                          const SizedBox(height: 12),
                        ],
                        Focus(
                          key: const ValueKey<String>('exercise-search'),
                          canRequestFocus: false,
                          skipTraversal: true,
                          onFocusChange: (focused) {
                            if (focused) library.prepareSearch();
                          },
                          child: FTextField(
                            control: FTextFieldControl.managed(
                              controller: _query,
                              onChange: _onSearch,
                            ),
                            hint:
                                'Search ${library.exercises.length} exercises',
                            textInputAction: TextInputAction.search,
                            prefixBuilder: (context, style, variants) =>
                                FTextField.prefixIconBuilder(
                                  context,
                                  style,
                                  variants,
                                  const Icon(FLucideIcons.search),
                                ),
                            clearable: (value) => value.text.isNotEmpty,
                          ),
                        ),
                        if (searching)
                          _SearchResults(
                            library: library,
                            query: _searched,
                            onClear: _query.clear,
                          ),
                        // Stays built under a search, so the first letter
                        // takes nothing down and clearing it builds nothing.
                        ExcludeFocus(
                          excluding: searching,
                          child: Offstage(
                            offstage: searching,
                            child: TickerMode(
                              enabled: !searching,
                              child: _kept.part(
                                'tiles',
                                [library],
                                () => LaterFrame(
                                  frames: 1,
                                  child: LibraryTiles(
                                    key: _tilesKey,
                                    source: _library,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (searching) const KeyboardRoom(),
      ],
    );
  }
}

/// What a search finds, names that match first; or what to do when it
/// finds nothing.
class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.library,
    required this.query,
    required this.onClear,
  });

  final ExerciseLibrary library;
  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final found = library.search(query);
    if (found.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 32),
        child: Column(
          children: <Widget>[
            Icon(
              FLucideIcons.searchX,
              size: 28,
              color: theme.colors.mutedForeground,
            ),
            const SizedBox(height: 10),
            Text(
              'No exercises match',
              style: theme.typography.body.md.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try another name, a muscle or a piece of equipment, or add '
              'it as a new exercise.',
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
                FButton(
                  variant: .outline,
                  size: .sm,
                  onPress: onClear,
                  child: const Text('Clear search'),
                ),
                FButton(
                  size: .sm,
                  onPress: () => openNewExercise(context),
                  child: const Text('New exercise'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            child: Text(
              found.length == 1 ? '1 exercise' : '${found.length} exercises',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
          ExerciseRows(
            library: library,
            exercises: found,
            run: query,
            search: query,
          ),
        ],
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: <Widget>[
          Icon(
            FLucideIcons.personStanding,
            size: 28,
            color: theme.colors.mutedForeground,
          ),
          const SizedBox(height: 10),
          Text(
            'No exercises in the library yet',
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Add the exercises you train. Each one keeps its own history '
            'and best sets.',
            textAlign: TextAlign.center,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 16),
          FButton(
            size: .sm,
            onPress: () => openNewExercise(context),
            child: const Text('New exercise'),
          ),
        ],
      ),
    );
  }
}
