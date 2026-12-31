import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/rest_alerts.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/rest_picker.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/logging_preview.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/ui/workout/widgets/rest_time.dart';
import 'package:tracker/ui/workout/widgets/workout_dock.dart';

const restClockSegments = <Segment<RestClock>>[
  Segment(RestClock.stopwatch, 'Stopwatch'),
  Segment(RestClock.timer, 'Timer'),
];

/// What [clock] does once a set is logged.
String restClockNote(RestClock clock) => clock == RestClock.timer
    ? 'Counts down from your rest, buzzes at 0:00, then counts up.'
    : 'Counts up from the set you just logged.';

/// One line on the Settings page saying what runs after a set.
String restSummary(SettingsState state) => state.restClock == RestClock.timer
    ? 'Timer, ${restLabel(state.defaultRestSeconds)}'
    : 'Stopwatch';

/// What runs after a set is logged, under the rest clock itself.
class RestSettingsPage extends StatelessWidget {
  const RestSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return SettingsScaffold(
      title: 'Rest',
      sections: <Widget>[
        SettingsPart(
          select: (state) =>
              (state.unit, state.restClock, state.defaultRestSeconds),
          builder: (_, shown) => _RestPreview(
            unit: shown.$1,
            rest: shown.$2 == RestClock.timer
                ? Duration(seconds: shown.$3)
                : null,
          ),
        ),
        SettingsPart(
          select: (state) => state.restClock,
          builder: (_, clock) => SettingsBlock(
            title: 'Rest clock',
            footer: restClockNote(clock),
            child: SegmentedControl<RestClock>(
              segments: restClockSegments,
              value: clock,
              onChange: cubit.setRestClock,
            ),
          ),
        ),
        // Only the timer counts to a rest.
        SettingsPart(
          select: (state) => (state.restClock, state.defaultRestSeconds),
          builder: (_, shown) => AnimatedReveal(
            child: shown.$1 == RestClock.timer
                ? SettingsBlock(
                    title: 'Default rest',
                    footer:
                        'For exercises without a rest of their own. Give '
                        'an exercise its own rest in its split day.',
                    child: RestPicker(
                      seconds: shown.$2,
                      onChange: cubit.setDefaultRest,
                    ),
                  )
                : null,
          ),
        ),
        SettingsPart(
          select: (state) => state.restClock,
          builder: (_, clock) =>
              _RestNotification(shown: clock == RestClock.timer),
        ),
      ],
    );
  }
}

/// Whether the phone may say that a rest is over while it is locked. The phone
/// keeps this setting, so the row shows it and leads there: a second one in the
/// app could say On while nothing comes.
class _RestNotification extends StatefulWidget {
  const _RestNotification({required this.shown});

  final bool shown;

  @override
  State<_RestNotification> createState() => _RestNotificationState();
}

class _RestNotificationState extends State<_RestNotification> {
  static const _alerts = RestAlerts();

  late final AppLifecycleListener _resume;

  /// Null until read, and where there are no such notifications.
  RestAlertAccess? _access;

  @override
  void initState() {
    super.initState();
    // Back from the phone's settings.
    _resume = AppLifecycleListener(onResume: () => _read(_alerts.access()));
    _read(_alerts.access());
  }

  @override
  void dispose() {
    _resume.dispose();
    super.dispose();
  }

  Future<void> _read(Future<RestAlertAccess?> reading) async {
    final access = await reading;
    if (mounted) setState(() => _access = access);
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    return AnimatedReveal(
      child: widget.shown && access != null
          ? SettingsSection(
              footer:
                  'Says that your rest is over while the phone is locked or '
                  'shows another app.',
              children: [
                SettingsValueItem(
                  title: 'Notification',
                  value: access == .allowed ? 'On' : 'Off',
                  onPress: () => access == .unasked
                      ? _read(_alerts.ask())
                      : _alerts.openSettings(),
                ),
              ],
            )
          : null,
    );
  }
}

/// A set just logged over the workout's dock, with the real rest clock
/// running. Log starts it again, as it would in a workout; nothing is saved.
class _RestPreview extends StatefulWidget {
  const _RestPreview({required this.unit, required this.rest});

  final WeightUnit unit;

  /// What the timer counts down from; null for the stopwatch.
  final Duration? rest;

  @override
  State<_RestPreview> createState() => _RestPreviewState();
}

class _RestPreviewState extends State<_RestPreview> {
  /// A little into a rest, so the timer shows some of it gone.
  late DateTime _since = DateTime.now().subtract(const Duration(seconds: 36));

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accents = TrackerAccents.of(context);
    final set = previewSetLabel(widget.unit);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colors.muted,
        borderRadius: BorderRadius.circular(14),
      ),
      // Over the dock, whose surface is the page's.
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: theme.colors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: accents.liveSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                const SetBadge(label: '2', warmup: false, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    set,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: accents.live,
                    shape: BoxShape.circle,
                  ),
                  child: AppIcon(
                    FLucideIcons.check,
                    size: 15,
                    color: accents.liveForeground,
                  ),
                ),
              ],
            ),
          ),
          WorkoutDock(
            leading: RestTime(since: _since, rest: widget.rest),
            child: AccentButton(
              large: true,
              label: 'Log $set',
              onPress: () => setState(() => _since = DateTime.now()),
            ),
          ),
        ],
      ),
    );
  }
}
