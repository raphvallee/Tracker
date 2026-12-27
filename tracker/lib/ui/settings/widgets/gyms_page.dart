import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/ui/workout/widgets/gym_picker.dart';

/// Effective reps in [scale]'s words: what a rated set counts as.
String effectiveRepsExample(EffortScale scale) => scale == EffortScale.rpe
    ? '8 reps at RPE 7 count as 11'
    : '8 reps with 3 in reserve count as 11';

/// The gyms trained at, what each does to a machine's weight, and how
/// machines are compared.
class GymsPage extends StatefulWidget {
  const GymsPage({super.key});

  @override
  State<GymsPage> createState() => _GymsPageState();
}

class _GymsPageState extends State<GymsPage> {
  StreamSubscription<void>? _subscription;
  List<Gym> _gyms = const [];
  Set<int> _exerciseIds = const {};
  bool _hasSessions = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // RepositoryScope is an inherited widget, so read it after initState.
    // The first read is synchronous, so the page opens with its gyms.
    if (_subscription != null) return;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    _read(repo);
    _hasSessions = repo.sessions.getStartTimesSync().isNotEmpty;
    _subscription = repo.gyms.watchChanges().listen(
      (_) => setState(() => _read(repo)),
    );
  }

  void _read(TrackerRepository repo) {
    _gyms = repo.gyms.getAllSync();
    _exerciseIds = {for (final e in repo.exercises.getAllSync()) e.id};
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _addGym() async {
    final repo = RepositoryScope.maybeOf(context);
    final gyms = _gyms;
    final nextOrder = gyms.isEmpty
        ? 0
        : gyms.map((g) => g.order).reduce((a, b) => a > b ? a : b) + 1;
    await editGymSheet(
      context,
      title: 'New gym',
      initial: Gym(name: '', order: nextOrder, isPrimary: gyms.isEmpty),
      getExistingGyms: repo?.gyms.getAll,
      save: repo?.gyms.put,
    );
  }

  Future<void> _editGym(Gym gym) async {
    final repo = RepositoryScope.maybeOf(context);
    final library = await repo?.exercises.getAll() ?? const [];
    if (!mounted) return;
    final edit = await editGymSheet(
      context,
      title: 'Edit gym',
      initial: gym,
      getExistingGyms: repo?.gyms.getAll,
      save: repo?.gyms.put,
      missing: [
        for (final exercise in library)
          if (gym.unavailableExercises.contains(exercise.id)) exercise,
      ],
      actions: {
        if (!gym.isPrimary) GymAction.makeHome,
        if (!gym.isPrimary && _hasSessions) GymAction.estimate,
        GymAction.delete,
      },
      // Every other gym is compared with the home gym, so it only goes once
      // another one has taken its place, or when it is the last one.
      keepReason: gym.isPrimary && _gyms.length > 1
          ? 'Make another gym your home gym first'
          : null,
    );
    if (edit == null || repo == null) return;
    if (edit.action == GymAction.delete) return _deleteGym(gym);
    if (!mounted) return;
    switch (edit.action) {
      case GymAction.makeHome:
        await tryWrite(context, 'gym-home', () => _makeHome(edit.gym));
      case GymAction.estimate:
        await tryWrite(context, 'gym-estimate', () => _estimate(edit.gym));
      case GymAction.delete || null:
        break;
    }
  }

  /// Makes [gym] the baseline: every factor is measured against it from
  /// now on, then worked out again.
  Future<void> _makeHome(Gym gym) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null || !mounted) return;
    final effectiveReps = countsEffectiveReps(context);
    await repo.gyms.updateAll((gyms) => rebasedOn(gyms, gym.id));
    await refreshGymFactors(repo, effectiveReps: effectiveReps);
  }

  Future<void> _estimate(Gym gym) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final effectiveReps = countsEffectiveReps(context);
    if (await repo.gyms.getPrimary() == null) {
      _snack('Make one of your gyms the home gym first.');
      return;
    }
    await refreshGymFactors(repo, effectiveReps: effectiveReps);
    final fresh = await repo.gyms.getById(gym.id);
    final count =
        fresh?.perExerciseMultipliers
            .where((row) => row.estimate != null)
            .length ??
        0;
    _snack(
      count == 0
          ? 'No machine or cable workouts here to compare yet.'
          : 'Estimated ${plural('machine', count)}.',
    );
  }

  Future<void> _deleteGym(Gym gym) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    if (!mounted) return;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Delete ${gym.name}?',
      message:
          'Past workouts keep their logged weights and reps. Its machine '
          'and cable workouts leave graphs and suggestions.',
      confirmLabel: 'Delete gym',
      cancelLabel: 'Keep gym',
      tone: ConfirmTone.destructive,
    );
    if (!confirmed || !mounted) return;
    await tryWrite(
      context,
      'gym-delete',
      () => repo.gyms.delete(gym.id),
      message: 'Could not delete the gym.',
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    showFToast(
      context: context,
      title: Text(message),
      duration: const Duration(seconds: 2),
    );
  }

  /// Turns effective reps on or off, then works the gyms' machine factors
  /// out again the new way, in the background.
  void _setEffectiveReps(bool value) {
    context.read<SettingsCubit>().setEffectiveReps(value);
    final repo = RepositoryScope.maybeOf(context);
    if (repo != null) unawaited(_refreshFactors(repo, value));
  }

  Future<void> _refreshFactors(
    TrackerRepository repo,
    bool effectiveReps,
  ) async {
    try {
      await refreshGymFactors(repo, effectiveReps: effectiveReps);
    } catch (error, stackTrace) {
      AppLog.error('settings-gym-factors', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => SettingsScaffold(
        title: 'Gyms',
        sections: <Widget>[
          SettingsBlock(
            footer:
                'Each machine and cable is measured on its own, from your '
                'workouts at both gyms or set by hand: two gyms\' machines '
                'share no single ratio. Plates and dumbbells weigh the same '
                'everywhere.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final gym in _gyms) ...[
                  _GymCard(
                    key: ValueKey<int>(gym.id),
                    gym: gym,
                    exerciseIds: _exerciseIds,
                    onPress: () => _editGym(gym),
                  ),
                  const SizedBox(height: 10),
                ],
                _AddGym(onPress: _addGym),
              ],
            ),
          ),
          SettingsSection(
            title: 'Comparing machines',
            footer:
                'Used for how machines here compare with your home gym, and '
                'for the sets after one rated very easy or taken to failure.',
            children: [
              SettingsSwitchItem(
                title: 'Effective reps',
                description:
                    'Count the reps left in a rated set: '
                    '${effectiveRepsExample(state.effortScale)}',
                value: state.effectiveReps,
                onChanged: _setEffectiveReps,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A gym: whether it is home, how many of its machines are measured
/// against home, and what it does not have.
class _GymCard extends StatelessWidget {
  const _GymCard({
    super.key,
    required this.gym,
    required this.exerciseIds,
    required this.onPress,
  });

  final Gym gym;

  /// The library: rows of an exercise no longer in it are not counted.
  final Set<int> exerciseIds;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final measured = gym.perExerciseMultipliers
        .where((row) => exerciseIds.contains(row.exerciseId))
        .length;
    final missing = gym.unavailableExercises.where(exerciseIds.contains).length;
    return ItemCard(
      divider: .full,
      children: <FItem>[
        FItem(
          prefix: Icon(
            gym.isPrimary ? FLucideIcons.house : FLucideIcons.mapPin,
          ),
          title: Text(gym.name),
          subtitle: wrappingText(
            [
              gym.isPrimary
                  ? 'Home gym, others compare to it'
                  : measured == 0
                  ? 'No machines measured yet'
                  : '${plural('machine', measured)} measured',
              if (missing > 0) '${plural('exercise', missing)} not here',
            ].join('. '),
          ),
          suffix: const Icon(FLucideIcons.chevronRight),
          onPress: onPress,
        ),
      ],
    );
  }
}

/// The dashed row that adds a gym, last in the list.
class _AddGym extends StatelessWidget {
  const _AddGym({required this.onPress});

  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FTappable(
      onPress: onPress,
      builder: (context, states, child) => AnimatedOpacity(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        opacity: states.contains(FTappableVariant.pressed) ? 0.6 : 1,
        child: child,
      ),
      child: CustomPaint(
        painter: DashedOutline(
          color: theme.colors.border,
          radius: 12,
          width: 1.5,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(FLucideIcons.plus, size: 18),
              const SizedBox(width: 8),
              Text(
                'Add a gym',
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
