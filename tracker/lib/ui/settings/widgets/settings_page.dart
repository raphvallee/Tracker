import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_env.dart';
import 'package:tracker/domain/models/exercises_layout.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented.dart';
import 'package:tracker/ui/core/ui/test_mode_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/data_settings_page.dart';
import 'package:tracker/ui/settings/widgets/gyms_page.dart';
import 'package:tracker/ui/settings/widgets/logging_settings_page.dart';
import 'package:tracker/ui/settings/widgets/rest_settings_page.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/ui/settings/widgets/training_block_page.dart';
import 'package:tracker/ui/splits/widgets/set_target_sheet.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

const _unitSegments = <Segment<WeightUnit>>[
  Segment(WeightUnit.kilograms, 'kg', semantics: 'Kilograms'),
  Segment(WeightUnit.pounds, 'lb', semantics: 'Pounds'),
];

const exercisesLayoutOptions = <SettingOption<ExercisesLayout>>[
  SettingOption(
    ExercisesLayout.rows,
    'List of groups',
    'Recently trained on top, then a row per muscle group with a ring for '
        'how many of its exercises are in your split, then a row per day of '
        'your split.',
  ),
  SettingOption(
    ExercisesLayout.tiles,
    'Tiles by muscle',
    'A tile per group with a bar for each muscle, so one your split leaves '
        'out stands out. Sort by muscle, split day, equipment or recent.',
  ),
  SettingOption(
    ExercisesLayout.openTiles,
    'Tiles that open',
    'Recently trained on top, then a tile per muscle group or split day '
        'that opens its exercises right below it, without leaving the page.',
  ),
];

/// The settings home. What moves as you train is on top: the training block
/// and the gym. Then what a workout uses, what plans one, and the app's data
/// last. A setting that stands alone is changed right here; a page opens
/// only for a group of them.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  StreamSubscription<List<Gym>>? _gymsSubscription;
  List<Gym> _gyms = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // RepositoryScope is an inherited widget, so read it after initState.
    // The first read is synchronous so the tile never shows "no gyms" while
    // the watcher's first event is on its way.
    if (_gymsSubscription != null) return;
    final gyms = RepositoryScope.maybeOf(context)?.gyms;
    if (gyms == null) return;
    _gyms = gyms.getAllSync();
    _gymsSubscription = gyms.watchAll().listen(
      (all) => setState(() => _gyms = all),
    );
  }

  @override
  void dispose() {
    _gymsSubscription?.cancel();
    super.dispose();
  }

  Future<void> _editTarget(SettingsState state) async {
    final cubit = context.read<SettingsCubit>();
    final result = await showSetTargetSheet(
      context,
      title: 'New exercises start at',
      subtitle:
          'For exercises you add to a split day. Each set you add after the '
          'first copies the one before.',
      sets: [defaultSetTarget(state)],
      index: 0,
      allowWarmup: false,
      saveOnClose: true,
    );
    if (result?.target case final target?) cubit.setDefaultSetTarget(target);
  }

  Widget _tiles(SettingsState state) {
    final block = state.currentBlock;
    final home = startGymOf(_gyms, null);
    final others = _gyms.length - 1;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _Tile(
              label: 'Training block',
              icon: FLucideIcons.flag,
              value: block == null
                  ? 'All workouts'
                  : 'Week ${weeksIntoBlock(block.start, DateTime.now())}',
              detail: block == null
                  ? 'No block started'
                  : block.name ?? 'Current block',
              onPress: () => pushTo(context, const TrainingBlockPage()),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Tile(
              label: home == null ? 'Gyms' : 'Home gym',
              icon: FLucideIcons.house,
              value: home?.name ?? 'None yet',
              detail: switch (others) {
                < 0 => 'Add where you train',
                0 => 'Your only gym',
                1 => 'and 1 other gym',
                _ => 'and $others other gyms',
              },
              onPress: () => pushTo(context, const GymsPage()),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => SettingsScaffold(
        title: 'Settings',
        sections: <Widget>[
          _tiles(state),
          SettingsSection(
            title: 'During a workout',
            children: [
              SettingsLinkItem(
                icon: FLucideIcons.dumbbell,
                title: 'Logging sets',
                summary: loggingSummary(state),
                onPress: () => pushTo(context, const LoggingSettingsPage()),
              ),
              SettingsLinkItem(
                icon: FLucideIcons.timer,
                title: 'Rest',
                summary: restSummary(state),
                onPress: () => pushTo(context, const RestSettingsPage()),
              ),
              SettingsSegmentItem<WeightUnit>(
                title: 'Weight unit',
                segments: _unitSegments,
                value: state.unit,
                onChanged: cubit.setUnit,
              ),
            ],
          ),
          SettingsSection(
            title: 'Splits and exercises',
            children: [
              SettingsValueItem(
                title: 'New exercises start at',
                value: defaultSetTarget(state).description,
                onPress: () => _editTarget(state),
              ),
              SettingsChoiceItem<ExercisesLayout>(
                title: 'Exercises tab',
                options: exercisesLayoutOptions,
                value: state.exercisesLayout,
                onChanged: cubit.setExercisesLayout,
                sheetNote:
                    'Rings and bars count the exercises your current split '
                    'plans, on any of its days.',
              ),
            ],
          ),
          SettingsSection(
            children: [
              SettingsLinkItem(
                icon: FLucideIcons.hardDrive,
                title: 'Backup and export',
                onPress: () => pushTo(context, const DataSettingsPage()),
              ),
            ],
          ),
          if (!isProd)
            if (TestModeScope.maybeOf(context) case final testMode?)
              SettingsSection(
                title: 'Testing',
                footer: testMode.enabled
                    ? 'Nothing done in test mode is kept: it starts over on '
                          'every launch. Turn it off to get your own data back.'
                    : 'Your own workouts, splits and settings are kept aside, '
                          'untouched, while test mode is on.',
                children: [
                  SettingsSwitchItem(
                    title: 'Test mode',
                    description:
                        'Fourteen months of sample workouts, two splits, '
                        'two gyms and graphs, in a throwaway database',
                    value: testMode.enabled,
                    onChanged: (on) => unawaited(testMode.setEnabled(on)),
                  ),
                  if (testMode.enabled)
                    FItem(
                      prefix: const Icon(FLucideIcons.rotateCcw),
                      title: const Text('Reset sample data'),
                      subtitle: const Text('Start over from the full history'),
                      enabled: !testMode.busy,
                      onPress: () => unawaited(testMode.reset()),
                    ),
                ],
              ),
        ],
      ),
    );
  }
}

/// Half the page's width: what is current now, over the page behind it.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.icon,
    required this.value,
    required this.detail,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final String value;
  final String detail;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    return FTappable(
      semanticsLabel: '$label, $value, $detail',
      excludeSemantics: true,
      onPress: onPress,
      builder: (context, states, child) => AnimatedOpacity(
        duration: Motion.of(context, Motion.press),
        curve: Motion.enter,
        opacity: states.contains(FTappableVariant.pressed) ? 0.75 : 1,
        child: child,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
        decoration: BoxDecoration(
          color: theme.colors.card,
          border: Border.all(color: theme.colors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
                Icon(icon, size: 16, color: theme.colors.foreground),
              ],
            ),
            const SizedBox(height: 20),
            const Spacer(),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ],
        ),
      ),
    );
  }
}
