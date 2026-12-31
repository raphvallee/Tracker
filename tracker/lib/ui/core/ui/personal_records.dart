import 'dart:async';
import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// Every PR of the past workouts, for the pages that show them. Wrapped
/// around the app: worked out once from the whole history, training blocks
/// or not, after the first frame, and again when a workout, an exercise, a
/// gym or the weight unit changes. Until then, and without a repository,
/// there are none, so no page waits for it.
class PersonalRecordsScope extends StatefulWidget {
  const PersonalRecordsScope({super.key, required this.child});

  final Widget child;

  @override
  State<PersonalRecordsScope> createState() => _PersonalRecordsScopeState();
}

class _PersonalRecordsScopeState extends State<PersonalRecordsScope>
    with DataRefresh {
  PersonalRecords _records = PersonalRecords.none;
  WeightUnit? _unit;

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final unit = weightUnitOf(context);
    if (unit == _unit) return;
    _unit = unit;
    // The whole history is read: not before the app is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) markStale();
    });
  }

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    final unit = _unit;
    if (repo == null || unit == null) return;
    final (sessions, exercises, gyms) = await (
      repo.sessions.getAll(),
      repo.exercises.getAll(),
      repo.gyms.getAll(),
    ).wait;
    if (!mounted) return;
    final records = PersonalRecords.of(
      sessions,
      exercises: exercises,
      gyms: gyms,
      unit: unit,
    );
    setState(() => _records = records);
  }

  @override
  Widget build(BuildContext context) =>
      _InheritedRecords(records: _records, child: widget.child);
}

class _InheritedRecords extends InheritedWidget {
  const _InheritedRecords({required this.records, required super.child});

  final PersonalRecords records;

  @override
  bool updateShouldNotify(_InheritedRecords oldWidget) =>
      !identical(records, oldWidget.records);
}

/// The PRs of every past workout; [context] builds again when they change.
PersonalRecords personalRecordsOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_InheritedRecords>()?.records ??
    PersonalRecords.none;

/// What each of [exerciseIds] has to beat for a PR in a workout started at
/// [before]: its best in the workouts before it, training blocks or not, as
/// it reads at gym [gymId]. Exercises without one are left out. A saved
/// workout never counts for itself: [exceptSessionId].
Future<Map<int, ExerciseBests>> readPersonalBests(
  TrackerRepository repo,
  Iterable<int> exerciseIds, {
  required DateTime before,
  required int? gymId,
  required WeightUnit unit,
  int? exceptSessionId,
}) async {
  final ids = exerciseIds.toSet();
  if (ids.isEmpty) return const {};
  final (logged, gyms, exercises) = await (
    repo.sessions.getLoggingBefore(ids, before),
    repo.gyms.getAll(),
    Future.wait(ids.map(repo.exercises.getById)),
  ).wait;
  final sessions = [
    for (final session in logged)
      if (session.id != exceptSessionId) session,
  ];
  return {
    for (final exercise in exercises)
      if (exercise != null)
        exercise.id: ?personalBestsOf(
          exercise,
          sessions,
          gyms: gyms,
          gymId: gymId,
          unit: unit,
        ),
  };
}

/// The best a PR beat, as it reads next to it: "100 kg", "≈ 100 kg" from
/// another gym's machine, "1:30" held. Without [symbol] the unit is left to
/// the column it stands in.
String personalBestLabel(
  BuildContext context,
  PersonalBest best, {
  bool symbol = true,
}) =>
    '${best.converted ? '≈ ' : ''}'
    '${best.timed
        ? formatDuration(best.value)
        : symbol
        ? formatWeight(context, best.value)
        : formatDecimal(displayWeightOf(context, best.value))}';

/// How much a PR beat the best before it by: "+2.5 kg", "+0:15" held.
String recordGainLabel(BuildContext context, PersonalRecord record) =>
    '${record.beaten.converted ? '≈ ' : ''}+'
    '${record.beaten.timed ? formatDuration(record.gain) : formatWeight(context, record.gain)}';

/// "PR" as it is written in a disc of [size].
class RecordWord extends StatelessWidget {
  const RecordWord({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    'PR',
    maxLines: 1,
    // Part of the mark, like the tick it stands in for.
    textScaler: TextScaler.noScaling,
    style: context.theme.typography.body.xs3.copyWith(
      fontSize: math.max(11, size * 0.42),
      height: 1,
      fontWeight: FontWeight.w800,
      color: color,
    ),
  );
}

/// The disc right after a past set that was a PR, in ink like everything
/// finished. [inverted] on a row filled with ink.
class RecordMark extends StatelessWidget {
  const RecordMark({super.key, this.size = 22, this.inverted = false});

  final double size;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final size = AppIcon.sizeOf(context, this.size);
    final (disc, word) = inverted
        ? (colors.background, colors.foreground)
        : (colors.foreground, colors.background);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: disc),
      child: RecordWord(size: size, color: word),
    );
  }
}

/// A workout's name with how many PRs it had right after it: "2 PRs".
/// Nothing is added without any.
class NameWithRecords extends StatelessWidget {
  const NameWithRecords({
    super.key,
    required this.name,
    required this.sessionId,
    this.style,
    this.maxLines = 1,
  });

  final String name;
  final int sessionId;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final count = personalRecordsOf(context).inSession(sessionId).length;
    final text = Text(
      name,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (count == 0) return text;
    final theme = context.theme;
    return Row(
      children: <Widget>[
        Flexible(child: text),
        const SizedBox(width: 7),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colors.foreground,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            plural('PR', count),
            maxLines: 1,
            style: theme.typography.body.xs3.copyWith(
              fontSize: 11,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: theme.colors.background,
            ),
          ),
        ),
      ],
    );
  }
}
