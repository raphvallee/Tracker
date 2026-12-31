import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart'
    show SystemNavigator, SystemUiOverlayStyle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/models/workout_split_templates.dart';
import 'package:tracker/domain/services/backup.dart' show BackupException;
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/rest_settings_page.dart';
import 'package:tracker/ui/settings/widgets/restore_backup.dart';
import 'package:tracker/ui/splits/widgets/new_split_sheet.dart';
import 'package:tracker/ui/welcome/widgets/lifter.dart';
import 'package:tracker/ui/welcome/widgets/lifter_moves.dart';
import 'package:tracker/ui/welcome/widgets/welcome_parts.dart';
import 'package:tracker/ui/workout/widgets/rest_time.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

enum _Step { hi, unit, press, rest, plan, loaded }

/// The one step the dock has now, and a quiet way around it.
typedef _Dock = ({
  String label,
  VoidCallback? onPress,
  bool live,
  bool starts,
  (String, VoidCallback)? quiet,
});

/// Says hi on the first open, asks what the app cannot guess, and lets a
/// first set be logged, for practice. Every answer puts a plate on the bar,
/// until it does not move.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, required this.onLeave});

  /// Takes the page away. The tab it leads to is there by then.
  final VoidCallback onLeave;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final LifterMotion _lifter = LifterMotion(this, LifterMoves.offStage);

  _Step _step = _Step.hi;

  /// The unit has a default, which is not an answer.
  bool _unitChosen = false;

  /// The practice set, its weight in the chosen unit. Never saved.
  double _weight = 0;
  int _reps = 0;
  DateTime _loggedAt = DateTime.now();

  WelcomePlan? _plan;
  MovementSplitTemplate _template = movementSplitTemplates.first;

  /// How often the full bar stayed down.
  int _failures = 0;

  /// A backup is read, or the split is made on the way out.
  bool _busy = false;

  /// A double tap is one step: the second tap would find the next one under
  /// the same button.
  Timer? _stepped;

  static const int _mostReps = 99;

  static const _refusals = [
    'Nope.',
    'Still no.',
    'Nice try.',
    'Not stuck.',
    'Really?',
    'Next year.',
  ];

  /// From these reps on.
  static const _remarks = [
    (15, 'Go log it.'),
    (12, 'Still going?'),
    (10, 'Show-off.'),
    (8, 'Solid.'),
    (5, 'Good set.'),
    (3, 'Easy.'),
    (2, 'Two.'),
    (1, 'One.'),
  ];

  WeightUnit get _unit => weightUnitOf(context);

  LifterNumbers get _numbers {
    final (bar, plate) = _unit == WeightUnit.kilograms ? (20, 20) : (45, 45);
    return LifterNumbers(
      bar: bar,
      plate: plate,
      unit: _unit.symbol,
      reps: _step.index < _Step.press.index ? null : _reps,
      low: _step == _Step.press,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    // Not behind the launch screen, where nobody sees them walk in.
    final binding = WidgetsBinding.instance;
    if (!binding.sendFramesToEngine) {
      await binding.waitUntilFirstFrameRasterized;
    }
    if (mounted) _play(onward: true);
  }

  @override
  void dispose() {
    _stepped?.cancel();
    _lifter.dispose();
    super.dispose();
  }

  void _goTo(_Step step) {
    final onward = step.index > _step.index;
    setState(() {
      _step = step;
      if (onward && step == _Step.press) _reps = 0;
      if (step == _Step.loaded) _failures = 0;
    });
    _play(onward: onward);
  }

  void _next() => _goTo(_Step.values[_step.index + 1]);

  void _back() {
    if (_busy) return;
    if (_step == _Step.hi) {
      // Leaves the app, not the guide: it is there the next time too.
      SystemNavigator.pop();
    } else {
      _goTo(_Step.values[_step.index - 1]);
    }
  }

  /// The lifter does what the step says. Going back, or without motion, they
  /// only end up where it leaves them.
  void _play({required bool onward}) {
    if (_step == _Step.press) {
      _remark();
    } else {
      _lifter.say('');
    }
    final plates = _unitChosen ? 1 : 0;
    final end = switch (_step) {
      _Step.hi => LifterMoves.hi,
      _Step.unit => LifterMoves.wondering(plates),
      _Step.press => LifterMoves.ready,
      _Step.rest => LifterMoves.resting,
      _Step.plan => LifterMoves.wondering(3),
      _Step.loaded => LifterMoves.gaveUp,
    };
    if (Motion.reduced(context)) {
      _lifter.jumpTo(end);
      if (_step == _Step.loaded) _fail();
      return;
    }
    if (_step == _Step.hi) {
      return _lifter.play(onward ? LifterMoves.walkIn() : LifterMoves.wave());
    }
    if (!onward) return _lifter.play([LifterMove(end, 340)]);
    _lifter.play(switch (_step) {
      _Step.hi || _Step.unit => LifterMoves.liftEmpty(_lifter, plates),
      _Step.press => LifterMoves.toChest(),
      _Step.rest => LifterMoves.rest(),
      _Step.plan => LifterMoves.liftHeavy(_lifter),
      _Step.loaded => _pull(arriving: true),
    });
  }

  List<LifterMove> _pull({required bool arriving}) => LifterMoves.failToLift(
    arriving: arriving,
    onFail: _fail,
    onRested: () => _lifter.say('Try again?', asks: true),
  );

  void _fail() {
    Haptics.error();
    final last = _refusals.length - 1;
    _lifter.say(_refusals[_failures < last ? _failures : last]);
    setState(() => _failures++);
  }

  void _tryAgain() {
    if (_failures == 0) return;
    if (Motion.reduced(context)) return _fail();
    _lifter
      ..say('')
      ..play(_pull(arriving: false));
  }

  void _chooseUnit(WeightUnit unit) {
    if (_unitChosen && unit == _unit) return;
    context.read<SettingsCubit>().setUnit(unit);
    Haptics.drop();
    setState(() {
      _unitChosen = true;
      _weight = unit == WeightUnit.kilograms ? 60 : 135;
    });
    _lifter.say('');
    if (Motion.reduced(context)) {
      _lifter.jumpTo(LifterMoves.wondering(1));
    } else {
      _lifter.play(LifterMoves.changePlate(_lifter.scene));
    }
  }

  void _stepWeight(int direction) {
    final weight = (_weight + direction * _unit.weightStep).clamp(
      0.0,
      _unit.heavyWeightThreshold,
    );
    if (weight == _weight) return;
    Haptics.tick();
    setState(() => _weight = weight);
  }

  void _stepReps(int direction) {
    if (direction > 0) return _rep();
    if (_reps == 0) return;
    Haptics.tick();
    setState(() => _reps--);
    _remark();
  }

  void _rep() {
    if (_reps == _mostReps) return;
    Haptics.tick();
    setState(() => _reps++);
    _remark();
    if (!Motion.reduced(context)) _lifter.play(LifterMoves.rep(_reps));
  }

  void _remark() {
    for (final (from, remark) in _remarks) {
      if (_reps >= from) return _lifter.say(remark);
    }
    _lifter.say('Tap here', asks: true);
  }

  void _log() {
    Haptics.success();
    _loggedAt = DateTime.now();
    _next();
  }

  Future<void> _restore() async {
    final wants = await showConfirmSheet(
      context,
      title: 'Welcome back',
      message:
          'Choose your backup file. Your workouts, splits and settings come '
          'back as they were.',
      confirmLabel: 'Choose a file',
      cancelLabel: 'Not now',
    );
    if (!wants || !mounted) return;
    setState(() => _busy = true);
    try {
      final backup = await pickBackup();
      if (backup == null || !mounted) return;
      await replaceWithBackup(context, backup);
      if (mounted) widget.onLeave();
    } on BackupException catch (error) {
      if (!mounted) return;
      showFailureToast(
        context,
        'Could not restore.',
        description: error.message,
      );
    } catch (error, stackTrace) {
      AppLog.error('welcome-restore', error, stackTrace);
      if (mounted) showFailureToast(context, 'Could not restore.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Goes on to the app with [plan], and right into it when it [starts].
  Future<void> _leave(WelcomePlan? plan, {bool starts = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    // Still there once this page is gone.
    final app = Navigator.of(context).context;
    WorkoutSplit? split;
    if (plan == WelcomePlan.template) {
      final made = await tryWrite(context, 'welcome-split', () async {
        final repo = RepositoryScope.of(context);
        final id = await createSplit(
          repo,
          title: _template.title,
          days: _template.createDays(defaultSetTargetOf(context)),
        );
        split = await repo.splits.getById(id);
      }, message: 'Could not create the split.');
      if (!mounted) return;
      if (!made) return setState(() => _busy = false);
    }
    final names = starts && plan == WelcomePlan.own;
    HomePageSingleton().changeTab(
      names ? TabName.splits : TabName.currentWorkout,
    );
    if (split case final split? when starts) {
      await startSplitDay(context, split: split, dayIndex: 0, names: const {});
    } else if (starts && !names) {
      await startFreeWorkout(context);
    }
    // The tab is whole before it is uncovered.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    widget.onLeave();
    if (names && app.mounted) unawaited(showNewSplitSheet(app));
  }

  VoidCallback? _once(VoidCallback? act) => act == null || _busy
      ? null
      : () {
          if (_stepped?.isActive ?? false) return;
          _stepped = Timer(kDoubleTapTimeout, () {});
          act();
        };

  _Dock _dock(RestClock clock) {
    final numbers = _numbers;
    final unit = numbers.unit;
    _Dock step(
      String label,
      VoidCallback? onPress, {
      bool live = false,
      bool starts = false,
      (String, VoidCallback)? quiet,
    }) => (
      label: label,
      onPress: _once(onPress),
      live: live,
      starts: starts,
      quiet: quiet,
    );
    return switch (_step) {
      _Step.hi => step(
        'Lift the empty bar',
        _next,
        quiet: ('I have a backup', _restore),
      ),
      _Step.unit when !_unitChosen => step('Choose a plate', null),
      _Step.unit => step(
        'Lift ${numbers.bar + 2 * numbers.plate} $unit',
        _next,
      ),
      _Step.press when _reps == 0 => step('Do one rep first', null),
      _Step.press => step(
        'Log ${formatDecimal(_weight)} $unit × $_reps',
        _log,
        live: true,
      ),
      _Step.rest => step(
        clock == RestClock.timer ? 'Use the timer' : 'Use the stopwatch',
        _next,
      ),
      _Step.plan => switch (_plan) {
        null => step('Choose one', null),
        WelcomePlan.own => step('Plan my own split', _next),
        WelcomePlan.template => step('Use ${_template.title}', _next),
        WelcomePlan.none => step('Go without a plan', _next),
      },
      _Step.loaded => step(
        switch (_plan) {
          WelcomePlan.own => 'Name my split',
          WelcomePlan.template => 'Start ${_template.days.first.$1}',
          _ => 'Start free workout',
        },
        () => _leave(_plan, starts: true),
        live: _plan != WelcomePlan.own,
        starts: _plan != WelcomePlan.own,
        quiet: ('Look around first', () => _leave(_plan)),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: context.theme.colors.systemOverlayStyle,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, room) => Column(
              children: <Widget>[
                SizedBox(
                  height: _stageHeight(context, room.biggest),
                  child: _stage(),
                ),
                Expanded(
                  child: AnimatedSwap(
                    fills: true,
                    child: SingleChildScrollView(
                      key: ValueKey((_step, _failures > 0)),
                      padding: const EdgeInsets.only(top: 14, bottom: 8),
                      child: _column(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _words(context),
                        ),
                      ),
                    ),
                  ),
                ),
                // The buttons stay in view, and leave room to read the rest.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: maxPinnedTextScaleOf(context),
                  child: _column(_actions()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The drawing grows with a wide screen and gives way on a low one, or to
  /// large text: a choice under the fold is one nobody knows of.
  static double _stageHeight(BuildContext context, Size room) {
    final text = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final wide = (room.width / LifterFigure.width).clamp(1.0, 1.25);
    final low = (room.height - 410 * text) / LifterFigure.height;
    return LifterFigure.height * low.clamp(0.5, wide);
  }

  static Widget _column(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: child,
      ),
    ),
  );

  Widget _stage() {
    final theme = context.theme;
    final colors = theme.colors;
    final figure = LifterFigure(
      motion: _lifter,
      numbers: _numbers,
      ink: colors.foreground,
      background: colors.background,
      faint: faintOf(context),
      muted: colors.mutedForeground,
      accent: TrackerAccents.of(context).live,
      text: theme.typography.body.md,
    );
    final (label, onPress) = switch (_step) {
      _Step.press => ('Do a rep, $_reps done', _rep),
      _Step.loaded => ('Try to lift it again', _tryAgain),
      _ => (null, null),
    };
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Semantics(
            excludeSemantics: onPress == null,
            child: FTappable.static(
              semanticsLabel: label,
              onPress: onPress,
              child: figure,
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 4,
          right: 4,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: maxPinnedTextScaleOf(context),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                _Shown(
                  when: _step != _Step.hi,
                  child: AppIconButton(
                    icon: FLucideIcons.chevronLeft,
                    tooltip: 'Back',
                    onPress: _back,
                  ),
                ),
                _Shown(
                  when: _step != _Step.loaded,
                  child: AppButton.quiet(
                    label: 'Skip',
                    onPress: () => _leave(null),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions() => BlocSelector<SettingsCubit, SettingsState, RestClock>(
    selector: (settings) => settings.restClock,
    builder: (context, clock) {
      final colors = context.theme.colors;
      final (:label, :onPress, :live, :starts, :quiet) = _dock(clock);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 8),
          AccentButton(
            large: true,
            label: label,
            labelKey: (_step, onPress != null, _plan),
            prefix: starts ? FLucideIcons.play : null,
            fill: live ? null : colors.primary,
            ink: live ? null : colors.primaryForeground,
            onPress: onPress,
          ),
          AnimatedReveal(
            child: quiet == null
                ? null
                : Center(
                    child: AppButton.quiet(
                      label: quiet.$1,
                      onPress: _busy ? null : quiet.$2,
                    ),
                  ),
          ),
          const SizedBox(height: 12),
        ],
      );
    },
  );

  List<Widget> _words(BuildContext context) {
    final theme = context.theme;
    final text = theme.typography.body.md.copyWith(fontSize: 16, height: 1.42);
    final quiet = theme.typography.body.md.copyWith(
      fontSize: 14,
      color: theme.colors.mutedForeground,
      height: 1.42,
    );
    final full = '${_numbers.full} ${_numbers.unit}';
    return switch (_step) {
      _Step.hi => [
        const WelcomeHeadline('Hi.\nStart light.', large: true),
        const SizedBox(height: 14),
        Text(
          "That's you, and that's an empty bar. Every answer puts a plate on "
          'it.',
          style: text,
        ),
        const SizedBox(height: 10),
        Text(
          'No account. What you log stays on this device unless you export or '
          'share it.',
          style: quiet,
        ),
      ],
      _Step.unit => [
        const WelcomeHeadline('What do your\nplates say?'),
        const SizedBox(height: 22),
        PlateChoice(chosen: _unitChosen ? _unit : null, onChoose: _chooseUnit),
        const SizedBox(height: 14),
        Text(
          'Change it later and every weight converts.',
          textAlign: TextAlign.center,
          style: quiet,
        ),
      ],
      _Step.press => [
        const WelcomeHeadline('Now press it.'),
        const SizedBox(height: 14),
        Text(
          'Tap yourself, once per rep. Only practice, nothing is saved.',
          style: text,
        ),
        const SizedBox(height: 18),
        PracticeSet(
          weight: _weight,
          unit: _unit,
          reps: _reps,
          onWeight: _stepWeight,
          onReps: _stepReps,
        ),
      ],
      _Step.rest => [
        const WelcomeHeadline('Logged.\nNow breathe.'),
        const SizedBox(height: 14),
        Text(
          'The clock started by itself. Which way should it run?',
          style: text,
        ),
        const SizedBox(height: 14),
        _RestChoice(since: _loggedAt, note: quiet),
      ],
      _Step.plan => [
        const WelcomeHeadline('Got a plan?'),
        const SizedBox(height: 16),
        PlanChoice(
          chosen: _plan,
          template: _template,
          onChoose: (plan) {
            if (plan != _plan) Haptics.tick();
            setState(() => _plan = plan);
          },
          onTemplate: (template) {
            if (template != _template) Haptics.tick();
            setState(() => _template = template);
          },
        ),
      ],
      _Step.loaded when _failures == 0 => [
        const WelcomeHeadline('Loaded.', large: true),
        const SizedBox(height: 14),
        Text('$full. Go on, then.', style: text),
      ],
      _Step.loaded => [
        const WelcomeHeadline('Not today.', large: true),
        const SizedBox(height: 14),
        Text(
          '$full can wait. Add a little each time, and Tracker draws the way '
          'there.',
          style: text,
        ),
        const SizedBox(height: 18),
        LongWay(goal: full),
      ],
    };
  }
}

/// The rest clock since the practice set, and which way it runs.
class _RestChoice extends StatelessWidget {
  const _RestChoice({required this.since, required this.note});

  final DateTime since;
  final TextStyle note;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<SettingsCubit, SettingsState>(
        buildWhen: (a, b) => a.restClock != b.restClock,
        builder: (context, settings) {
          final rest = timerDefaultRest(settings);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                // Large as it is, and the choice under it has to be seen.
                child: MediaQuery.withNoTextScaling(
                  child: RestTime(
                    since: since,
                    rest: rest == null ? null : Duration(seconds: rest),
                    compact: true,
                    style: const TextStyle(
                      fontSize: 64,
                      height: 1,
                      letterSpacing: -2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedControl<RestClock>(
                segments: restClockSegments,
                value: settings.restClock,
                onChange: context.read<SettingsCubit>().setRestClock,
              ),
              const SizedBox(height: 10),
              Text(restClockNote(settings.restClock), style: note),
            ],
          );
        },
      );
}

/// [child], there or not. It keeps its room, so what is beside it stays put.
class _Shown extends StatelessWidget {
  const _Shown({required this.when, required this.child});

  final bool when;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: !when,
    child: IgnorePointer(
      ignoring: !when,
      child: ExcludeSemantics(
        excluding: !when,
        child: AnimatedOpacity(
          opacity: when ? 1 : 0,
          duration: Motion.of(context, Motion.state),
          curve: Motion.enter,
          child: child,
        ),
      ),
    ),
  );
}
