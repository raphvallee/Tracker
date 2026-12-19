import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercises_layout.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented.dart';
import 'package:tracker/ui/exercises/widgets/read_library.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/exercises_preview.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';

/// A layout in full: what its short segment stands for, and one line on the
/// Settings page.
String exercisesLayoutLabel(ExercisesLayout layout) => switch (layout) {
  ExercisesLayout.rows => 'List of groups',
  ExercisesLayout.tiles => 'Tiles by muscle',
  ExercisesLayout.openTiles => 'Tiles that open',
};

/// How the picked layout reads; the preview shows what it looks like.
String _layoutNote(ExercisesLayout layout) => switch (layout) {
  ExercisesLayout.rows =>
    'A row per muscle group. The ring fills with how many of its exercises '
        'are in your split.',
  ExercisesLayout.tiles =>
    'A tile per group with a bar for each muscle, so one your split leaves '
        'out stands out.',
  ExercisesLayout.openTiles =>
    'A tile per muscle group. Tap one and its exercises open right below it.',
};

final _layoutSegments = <Segment<ExercisesLayout>>[
  for (final (layout, label) in const [
    (ExercisesLayout.rows, 'List'),
    (ExercisesLayout.tiles, 'Tiles'),
    (ExercisesLayout.openTiles, 'Open tiles'),
  ])
    Segment(layout, label, semantics: exercisesLayoutLabel(layout)),
];

/// How the Exercises tab is laid out, under the tab itself in small.
class ExercisesSettingsPage extends StatefulWidget {
  const ExercisesSettingsPage({super.key});

  @override
  State<ExercisesSettingsPage> createState() => _ExercisesSettingsPageState();
}

class _ExercisesSettingsPageState extends State<ExercisesSettingsPage>
    with DataRefresh {
  ValueNotifier<ExerciseLibrary>? _library;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // RepositoryScope is an inherited widget, so read it after initState.
    if (_started) return;
    _started = true;
    unawaited(_read());
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.sessions.watchChanges(),
    repo.splits.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _read();

  Future<void> _read() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    try {
      final library = await readExerciseLibrary(context, repo);
      if (!mounted) return;
      if (_library case final shown?) {
        shown.value = library;
      } else {
        setState(() => _library = ValueNotifier(library));
      }
    } catch (error, stack) {
      AppLog.error('settings', error, stack);
    }
  }

  @override
  void dispose() {
    _library?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => SettingsScaffold(
        title: 'Exercises tab',
        sections: <Widget>[
          ExercisesPreview(layout: state.exercisesLayout, library: _library),
          SettingsBlock(
            title: 'Layout',
            footer: _layoutNote(state.exercisesLayout),
            child: Segmented<ExercisesLayout>(
              segments: _layoutSegments,
              value: state.exercisesLayout,
              onChange: cubit.setExercisesLayout,
            ),
          ),
        ],
      ),
    );
  }
}
