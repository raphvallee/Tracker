import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_env.dart';
import 'package:tracker/data/services/build_info.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/test_mode_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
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

const _themeSegments = <Segment<AppTheme>>[
  Segment(AppTheme.system, 'System', semantics: 'Follow the device'),
  Segment(AppTheme.light, 'Light'),
  Segment(AppTheme.dark, 'Dark'),
];

const _timeSegments = <Segment<TimeFormat>>[
  Segment(TimeFormat.system, 'System', semantics: 'Follow the device'),
  Segment(TimeFormat.twentyFourHour, '24h', semantics: '24-hour'),
  Segment(TimeFormat.twelveHour, '12h', semantics: '12-hour'),
];

/// The two orders as today's date, written each way: no name says it better.
List<Segment<DateOrder>> _dateSegments() {
  final today = DateTime.now();
  String written({required bool monthFirst}) => dayMonthLabel(
    today,
    DateTimeFormat(hour24: false, monthFirst: monthFirst),
  );
  return [
    const Segment(DateOrder.system, 'System', semantics: 'Follow the device'),
    Segment(
      DateOrder.dayFirst,
      written(monthFirst: false),
      semantics: 'Day first',
    ),
    Segment(
      DateOrder.monthFirst,
      written(monthFirst: true),
      semantics: 'Month first',
    ),
  ];
}

/// The settings home. What moves as you train is on top: the training block
/// and the gym. Then what a workout uses, what plans one, and the app's data
/// last. A setting that stands alone is changed right here; a page opens
/// only for a group of them.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with NewDay {
  /// The block tile counts weeks up to today, and the date choices are
  /// today's date.
  @override
  void onNewDay() => setState(() {});

  StreamSubscription<void>? _gymsSubscription;
  List<Gym> _gyms = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // RepositoryScope is an inherited widget, so read it after initState.
    // The first read is synchronous so the tile never shows "no gyms".
    if (_gymsSubscription != null) return;
    final gyms = RepositoryScope.maybeOf(context)?.gyms;
    if (gyms == null) return;
    _gyms = gyms.getAllSync();
    _gymsSubscription = gyms.watchChanges().listen(
      (_) => setState(() => _gyms = gyms.getAllSync()),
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
      allowInstructions: false,
    );
    if (result?.target case final target?) cubit.setDefaultSetTarget(target);
  }

  Widget _tiles(TrainingBlock? block) {
    final home = startGymOf(_gyms, null);
    final others = _gyms.length - 1;
    final blockTile = _Tile(
      label: 'Training block',
      icon: FLucideIcons.flag,
      value: block == null
          ? 'All workouts'
          : 'Week ${weeksIntoBlock(block.start, DateTime.now())}',
      detail: block == null
          ? 'No block started'
          : block.name ?? 'Current block',
      onPress: () => pushTo(context, const TrainingBlockPage()),
    );
    final gymTile = _Tile(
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
    );
    // Half the width cuts "All workouts" in large text: one over the other.
    if (isTightOf(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          IntrinsicHeight(child: blockTile),
          const SizedBox(height: 10),
          IntrinsicHeight(child: gymTile),
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: blockTile),
          const SizedBox(width: 10),
          Expanded(child: gymTile),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return SettingsScaffold(
      title: 'Settings',
      sections: <Widget>[
        SettingsPart(
          select: (state) => state.currentBlock,
          builder: (_, block) => _tiles(block),
        ),
        SettingsSection(
          title: 'During a workout',
          children: [
            SettingsPart(
              select: loggingSummary,
              builder: (_, summary) => SettingsLinkItem(
                icon: FLucideIcons.dumbbell,
                title: 'Logging sets',
                summary: summary,
                onPress: () => pushTo(context, const LoggingSettingsPage()),
              ),
            ),
            SettingsPart(
              select: restSummary,
              builder: (_, summary) => SettingsLinkItem(
                icon: FLucideIcons.timer,
                title: 'Rest',
                summary: summary,
                onPress: () => pushTo(context, const RestSettingsPage()),
              ),
            ),
            SettingsPart(
              select: (state) => state.unit,
              builder: (_, unit) => SettingsSegmentItem<WeightUnit>(
                title: 'Weight unit',
                segments: _unitSegments,
                value: unit,
                onChanged: cubit.setUnit,
              ),
            ),
          ],
        ),
        SettingsSection(
          title: 'Splits',
          children: [
            SettingsPart(
              select: (state) => defaultSetTarget(state).description,
              builder: (_, target) => SettingsValueItem(
                title: 'New exercises start at',
                value: target,
                onPress: () => _editTarget(cubit.state),
              ),
            ),
          ],
        ),
        SettingsSection(
          title: 'Appearance',
          children: [
            SettingsPart(
              select: (state) => state.theme,
              builder: (_, theme) => SettingsSegmentItem<AppTheme>(
                title: 'Theme',
                segments: _themeSegments,
                value: theme,
                onChanged: cubit.setTheme,
                width: 200,
              ),
            ),
            SettingsPart(
              select: (state) => state.timeFormat,
              builder: (_, format) => SettingsSegmentItem<TimeFormat>(
                title: 'Time',
                segments: _timeSegments,
                value: format,
                onChanged: cubit.setTimeFormat,
                width: 200,
              ),
            ),
            SettingsPart(
              select: (state) => state.dateOrder,
              builder: (_, order) => SettingsSegmentItem<DateOrder>(
                title: 'Date',
                segments: _dateSegments(),
                value: order,
                onChanged: cubit.setDateOrder,
                width: 200,
              ),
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
        if (TestModeScope.maybeOf(context) case final testMode?
            when !isProd || testMode.enabled)
          SettingsSection(
            title: 'Testing',
            children: [
              SettingsSwitchItem(
                title: 'Test mode',
                value: testMode.enabled,
                onChanged: (on) => unawaited(testMode.setEnabled(on)),
              ),
              if (testMode.enabled)
                FItem(
                  prefix: const AppIcon(FLucideIcons.rotateCcw),
                  title: const NameText('Reset sample data'),
                  enabled: !testMode.busy,
                  onPress: () => unawaited(testMode.reset()),
                ),
            ],
          ),
        const _BuildFooter(),
      ],
    );
  }
}

/// Which build this is: the version over the commit it was made from and
/// when that commit was made. A hold copies the full commit hash. Five taps
/// turn test mode on, even in a production build, where its switch stays
/// hidden until test mode is on.
class _BuildFooter extends StatefulWidget {
  const _BuildFooter();

  @override
  State<_BuildFooter> createState() => _BuildFooterState();
}

class _BuildFooterState extends State<_BuildFooter> {
  int _taps = 0;

  void _tap(TestModeScope? testMode) {
    if (testMode == null || testMode.enabled || testMode.busy) return;
    if (++_taps < 5) return;
    _taps = 0;
    unawaited(testMode.setEnabled(true));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final style = theme.typography.body.xs.copyWith(
      color: muted,
      height: 1.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final commit = shortCommit;
    final date = commitDate;
    final source = commit == null
        ? 'Local build'
        : date == null
        ? commit
        : '$commit · ${dateTimeLabel(date, dateFormatOf(context))}';
    final footer = Column(
      children: <Widget>[
        Text(
          appVersion.isEmpty ? 'Tracker' : 'Tracker $appVersion',
          style: style.copyWith(fontWeight: FontWeight.w600),
        ),
        Text(source, style: style),
      ],
    );
    final testMode = TestModeScope.maybeOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: testMode == null || testMode.enabled || testMode.busy
          ? null
          : () => _tap(testMode),
      onLongPress: commit == null
          ? null
          : () async {
              await Clipboard.setData(const ClipboardData(text: gitCommit));
              if (!context.mounted) return;
              showToast(
                context,
                'Copied',
                description: 'The full commit hash is on the clipboard.',
                duration: const Duration(seconds: 5),
              );
            },
      child: footer,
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
                AppIcon(icon, size: 16, color: theme.colors.foreground),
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
