import 'package:flutter/foundation.dart' show listEquals;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/muscle.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/domain/services/muscle_week.dart';
import 'package:tracker/domain/services/split_rotation.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/analytics/view_models/analytics_data.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/muscle_map.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// The body, filled in with what the last 7 days trained and in blue with what
/// the running workout does, then in words, a tap on a muscle telling its own.
/// Without a workout running, the split's next day comes under it.
class TrainedWeek extends StatefulWidget {
  const TrainedWeek({
    super.key,
    required this.data,
    required this.splits,
    required this.blockStart,
    required this.now,
  });

  /// Every workout, or null until they are read: the body is then drawn
  /// without any, so that nothing moves as they arrive.
  final AnalyticsData? data;

  /// In saved order.
  final List<WorkoutSplit> splits;

  /// Where the split's next day is counted from. The body ignores it: muscles
  /// do not rest because a new block started.
  final DateTime? blockStart;
  final DateTime now;

  @override
  State<TrainedWeek> createState() => _TrainedWeekState();
}

class _TrainedWeekState extends State<TrainedWeek> {
  /// From this many sets on, a muscle is drawn in full ink.
  static const _many = 6;

  Muscle? _picked;

  late MuscleWeek _week;
  late List<WorkoutSession> _blockSessions;
  late List<SplitDayVisit> _visits;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(TrainedWeek old) {
    super.didUpdateWidget(old);
    if (!identical(widget.data, old.data) ||
        widget.blockStart != old.blockStart ||
        !DateUtils.isSameDay(widget.now, old.now)) {
      _read();
    }
  }

  void _read() {
    final data = widget.data;
    final start = widget.blockStart;
    final sessions = data?.sessions ?? const <WorkoutSession>[];
    _week = MuscleWeek(
      sessions: sessions,
      exercises: data?.byId ?? const {},
      now: widget.now,
    );
    _blockSessions = [
      for (final session in sessions)
        if (start == null || !session.startTime.isBefore(start)) session,
    ];
    _visits = splitVisitsOf(_blockSessions);
  }

  @override
  Widget build(BuildContext context) =>
      WhenSeen<WorkoutCubit, WorkoutState, _Running?>(
        select: _Running.of,
        builder: (context, running) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _map(running),
            if (widget.data != null) ...[
              if (_week.sets.isNotEmpty || running != null) ...[
                const SizedBox(height: 12),
                _Key(running: running != null),
              ],
              const SizedBox(height: 16),
              // Room for most of what a muscle says, so that little moves
              // from one to the next.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 72),
                child: AnimatedSwap(
                  child: KeyedSubtree(
                    key: ValueKey(_picked),
                    child: _words(running),
                  ),
                ),
              ),
              if (running == null) _next(),
            ],
          ],
        ),
      );

  Widget _map(_Running? running) {
    final now = _now(running);
    return MuscleMap(
      // Another one once the workouts are read: what a page opens with does
      // not fade in.
      key: ValueKey(widget.data != null),
      widest: 142,
      inks: {
        for (final MapEntry(key: muscle, value: sets) in _week.sets.entries)
          muscle: sets.total < _many ? .half : .full,
        for (final muscle in now.keys) muscle: .live,
      },
      selected: {?_picked},
      ringed: _picked,
      valueOf: (muscle) =>
          _count((_week.sets[muscle]?.total ?? 0) + (now[muscle] ?? 0)),
      onPress: (muscle) =>
          setState(() => _picked = _picked == muscle ? null : muscle),
    );
  }

  /// How many sets the running workout did for each muscle.
  Map<Muscle, int> _now(_Running? running) {
    final sets = <Muscle, int>{};
    for (final id in running?.logged ?? const <int>[]) {
      for (final muscle in _musclesOf(id, null).toSet()) {
        sets[muscle] = (sets[muscle] ?? 0) + 1;
      }
    }
    return sets;
  }

  Iterable<Muscle> _musclesOf(int? exerciseId, MovementPattern? pattern) =>
      musclesOfRow(widget.data?.byId ?? const {}, exerciseId, pattern);

  static String _count(int sets) => sets == 0 ? 'no sets' : plural('set', sets);

  static String _parts(Iterable<BodyPart> parts) =>
      listed([for (final part in parts) part.label]);

  static String _sentence(String words) =>
      '${words[0].toUpperCase()}${words.substring(1)}';

  Widget _words(_Running? running) {
    final (:title, :detail, :live) = switch (_picked) {
      final muscle? => _ofMuscle(muscle, running),
      null when running != null => _ofRunning(running),
      null => _ofWeek(),
    };
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          title,
          style: theme.typography.body.lg.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.3,
            color: live ? TrackerAccents.of(context).live : null,
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 3),
          Text(
            detail,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }

  _Words _ofWeek() {
    const hint = 'Tap a muscle to see its sets';
    final sessions = widget.data!.sessions;
    if (sessions.isEmpty) {
      return (
        title: 'Nothing trained yet. Muscles fill in as you log sets.',
        detail: null,
        live: false,
      );
    }
    final without = _week.without;
    if (_week.parts.isEmpty) {
      final last = sessions
          .map((session) => session.startTime)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      return (
        title: 'Nothing trained in the last 7 days.',
        detail: 'Last workout ${agoLabel(last, now: widget.now)}',
        live: false,
      );
    }
    // With most of the body missing, what was trained is the shorter list.
    if (without.length > 3) {
      final parts = _parts(BodyPart.values.where(_week.parts.containsKey));
      return (title: 'You trained $parts.', detail: hint, live: false);
    }
    return (
      title:
          '${_sentence(_parts(_week.most))} got the most sets. '
          '${without.isEmpty ? 'Everything got some.' : 'None for ${listed([for (final part in without) part.label], last: 'or')}.'}',
      detail: hint,
      live: false,
    );
  }

  _Words _ofRunning(_Running running) {
    final done = bodyPartsOf([
      for (final id in running.logged) ..._musclesOf(id, null),
    ]);
    final toCome = bodyPartsOf([
      for (final row in running.plan)
        if (!running.logged.contains(row.exerciseId))
          ..._musclesOf(row.exerciseId, row.pattern),
    ]).difference(done);
    return (
      title: done.isEmpty
          ? 'No sets in this workout yet.'
          : '${_sentence(_parts(done))} so far in this workout.',
      detail: toCome.isEmpty ? null : '${_sentence(_parts(toCome))} to come',
      live: true,
    );
  }

  _Words _ofMuscle(Muscle muscle, _Running? running) {
    final name = muscleLabel(muscle);
    final sets = _week.sets[muscle];
    final now = _now(running)[muscle];
    if (now != null) {
      return (
        title: '$name, ${plural('set', now)} in this workout',
        detail: sets == null ? null : '${sets.total} more in the last 7 days',
        live: true,
      );
    }
    if (sets != null) {
      return (
        title: '$name, ${plural('set', sets.total)}',
        detail: '${_exercises(sets)}, ${_days(sets.days)}',
        live: false,
      );
    }
    final helped = _week.helped[muscle];
    final last = _week.lastTrained[muscle];
    return (
      title: '$name, no sets',
      detail: helped != null
          ? 'Helped with ${_exercises(helped)}'
          : last == null
          ? 'Not trained yet'
          : 'Last trained ${agoLabel(last, now: widget.now)}',
      live: false,
    );
  }

  /// "4 of Bench Press and 3 of Dips", the most first; one alone by its name.
  String _exercises(MuscleSets sets) {
    if (sets.byExercise.length == 1) {
      return widget.data!.exerciseName(sets.byExercise.keys.single);
    }
    final byMost = sets.byExercise.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    const shown = 3;
    final rest = byMost.skip(shown).fold(0, (sum, entry) => sum + entry.value);
    return listed([
      for (final MapEntry(key: id, :value) in byMost.take(shown))
        '$value of ${widget.data!.exerciseName(id)}',
      if (rest > 0) '$rest more',
    ]);
  }

  /// "yesterday", "on Monday", "on Thursday, Monday and today".
  String _days(Set<DateTime> days) {
    final names = [
      for (final day in days.toList()..sort())
        switch (agoLabel(day, now: widget.now)) {
          final near && ('today' || 'yesterday') => near,
          _ => 'on ${weekdayName(day)}',
        },
    ];
    // Said once, before the first of them.
    return listed([
      names.first,
      for (final name in names.skip(1)) name.replaceFirst('on ', ''),
    ]);
  }

  Widget _next() {
    Widget builder(int? currentSplitId) {
      final next = upNext(
        widget.splits,
        _visits,
        currentSplitId: currentSplitId,
      );
      final day = next?.day;
      final parts = bodyPartsOf([
        for (final row in day?.exercises ?? const <ExerciseItem>[])
          ..._musclesOf(row.exerciseId, row.pattern),
      ]);
      return _Next(
        title: day != null
            ? '${day.title} is ${_blockSessions.isEmpty ? 'first' : 'next'}'
            : next == null
            ? 'No split yet'
            : '${next.split.title} has no days yet',
        detail: day == null
            ? 'You can train without one'
            : parts.isEmpty
            ? null
            : _sentence(_parts(parts)),
      );
    }

    if (SettingsCubit.maybeOf(context) == null) return builder(null);
    return WhenSeen<SettingsCubit, SettingsState, int?>(
      select: (settings) => settings.currentSplitId,
      builder: (context, currentSplitId) => builder(currentSplitId),
    );
  }
}

typedef _Words = ({String title, String? detail, bool live});

/// What the page shows of the running workout, by value: its state is a new
/// one after every key typed.
class _Running {
  const _Running({required this.logged, required this.plan});

  static _Running? of(WorkoutState state) => !state.isInProgress
      ? null
      : _Running(
          logged: [
            for (final set in state.sets)
              if (!set.isWarmup) set.exerciseId,
          ],
          plan: [
            for (final row in state.plan)
              (exerciseId: row.exerciseId, pattern: row.pattern),
          ],
        );

  /// The exercise of each working set.
  final List<int> logged;
  final List<({int exerciseId, MovementPattern? pattern})> plan;

  @override
  bool operator ==(Object other) =>
      other is _Running &&
      listEquals(logged, other.logged) &&
      listEquals(plan, other.plan);

  @override
  int get hashCode => Object.hash(Object.hashAll(logged), Object.hashAll(plan));
}

/// What the inks of the body stand for.
class _Key extends StatelessWidget {
  const _Key({required this.running});

  final bool running;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ExcludeSemantics(
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 16,
        runSpacing: 4,
        children: <Widget>[
          for (final (ink, label) in <(MuscleInk, String)>[
            if (running) (.live, 'This workout'),
            (.full, '${_TrainedWeekState._many} sets or more'),
            (.half, '1 to ${_TrainedWeekState._many - 1}'),
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: ink.of(context),
                    borderRadius: BorderRadius.circular(3.5),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: theme.typography.body.xs.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The day that is up next, and the way to the tab it starts in.
class _Next extends StatelessWidget {
  const _Next({required this.title, required this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                      height: 1.4,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AppButton.secondary(
            label: 'Open',
            wide: false,
            onPress: () =>
                HomePageSingleton().changeTab(TabName.currentWorkout),
          ),
        ],
      ),
    );
  }
}
