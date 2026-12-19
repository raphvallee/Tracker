import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';

class ExercisePickerPage extends StatefulWidget {
  const ExercisePickerPage({super.key});

  @override
  State<ExercisePickerPage> createState() => _ExercisePickerPageState();
}

class _ExercisePickerPageState extends State<ExercisePickerPage>
    with DataRefresh {
  List<Exercise> _all = const [];
  String _query = '';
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
    final list = await repo?.exercises.getAll() ?? const <Exercise>[];
    if (!mounted) return;
    setState(() => _all = list);
  }

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
  ];

  @override
  Future<void> refreshData() => _load();

  @override
  Widget build(BuildContext context) {
    final shown = _query.isEmpty
        ? _all
        : _all.where((e) => e.title.toLowerCase().contains(_query)).toList();
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: 'Pick exercise'),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: MaxWidth(
              child: FTextField(
                hint: 'Search exercises...',
                control: FTextFieldControl.managed(
                  onChange: (value) =>
                      setState(() => _query = value.text.trim().toLowerCase()),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(bottom: keyboardClearanceOf(context)),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final e = shown[index];
              return MaxWidth(
                child: FItem(
                  title: Text(e.title),
                  subtitle: Text(
                    e.primaryMuscle.map((m) => m.scientificName).join(', '),
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPress: () => Navigator.of(context).pop(e),
                ),
              );
            }, childCount: shown.length),
          ),
        ),
      ],
    );
  }
}
