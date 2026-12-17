import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';

/// What a gym has: the whole library by equipment, a switch per exercise.
/// Each one is saved as it is flipped.
class GymEquipmentPage extends StatefulWidget {
  const GymEquipmentPage({super.key, required this.gymId});

  final int gymId;

  @override
  State<GymEquipmentPage> createState() => _GymEquipmentPageState();
}

class _GymEquipmentPageState extends State<GymEquipmentPage> {
  /// What a gym lacks is mostly its machines: they come first.
  static const _groups = <(Equipment, String)>[
    (Equipment.machine, 'Machines'),
    (Equipment.cable, 'Cables'),
    (Equipment.barbell, 'Barbells'),
    (Equipment.dumbbell, 'Dumbbells'),
    (Equipment.bodyweight, 'Bodyweight'),
  ];

  StreamSubscription<List<Gym>>? _subscription;
  Gym? _gym;
  List<Exercise> _library = const [];
  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscription != null) return;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    _show(repo.gyms.getAllSync());
    _subscription = repo.gyms.watchAll().listen(
      (gyms) => setState(() => _show(gyms)),
    );
    _library = repo.exercises.getAllSync()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  void _show(List<Gym> gyms) {
    for (final gym in gyms) {
      if (gym.id == widget.gymId) _gym = gym;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _set(Exercise exercise, {required bool available}) {
    unawaited(
      RepositoryScope.maybeOf(context)?.gyms.setExerciseAvailable(
        widget.gymId,
        exercise.id,
        available: available,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gym = _gym;
    final query = _query.trim().toLowerCase();
    final shown = [
      for (final exercise in _library)
        if (exercise.title.toLowerCase().contains(query)) exercise,
    ];
    return SettingsScaffold(
      title: gym?.name ?? '',
      sections: <Widget>[
        FTextField(
          hint: 'Search ${_library.length} exercises',
          control: FTextFieldControl.managed(
            onChange: (value) => setState(() => _query = value.text),
          ),
          prefixBuilder: (context, style, variants) =>
              FTextField.prefixIconBuilder(
                context,
                style,
                variants,
                const Icon(FLucideIcons.search),
              ),
        ),
        if (gym != null) ...[
          for (final (equipment, title) in _groups)
            if ([
                  for (final exercise in shown)
                    if (exercise.equipment.firstOrNull == equipment) exercise,
                ]
                case final group when group.isNotEmpty)
              SettingsSection(
                title: title,
                children: [for (final exercise in group) _item(gym, exercise)],
              ),
          if (shown.isEmpty && _library.isNotEmpty)
            Center(
              child: Text(
                'No exercise matches "${_query.trim()}"',
                style: context.theme.typography.body.sm.copyWith(
                  color: context.theme.colors.mutedForeground,
                ),
              ),
            ),
        ],
      ],
    );
  }

  SettingsSwitchItem _item(Gym gym, Exercise exercise) {
    final here = !gym.unavailableExercises.contains(exercise.id);
    return SettingsSwitchItem(
      key: ValueKey('here-${exercise.id}'),
      title: exercise.title,
      description: here ? setupNoteOf(gym, exercise.id) : 'Not here',
      value: here,
      onChanged: (value) => _set(exercise, available: value),
    );
  }
}
