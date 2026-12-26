import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// A finished workout in one line, in every list of workouts:
/// "1 h 11 min · 8 sets · 2,352 kg lifted · Hotel gym". The gym comes last:
/// its name is what a narrow screen may cut.
class SessionFactsLine extends StatelessWidget {
  const SessionFactsLine({super.key, required this.session, this.gymName});

  final WorkoutSession session;
  final String? gymName;

  static const double lineHeight = 1.3;

  static TextStyle styleOf(FThemeData theme) =>
      theme.typography.body.xs.copyWith(
        color: theme.colors.mutedForeground,
        height: lineHeight,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  @override
  Widget build(BuildContext context) {
    final facts = SessionFacts(
      sets: session.sets,
      timed:
          RepositoryScope.maybeOf(context)?.exercises
              .getTimedSync(session.sets.map((set) => set.exerciseId)) ??
          const {},
      start: session.startTime,
      end: session.endTime,
    );
    return Text(
      [
        if (facts.length case final length?) lengthLabel(length),
        plural('set', facts.workingSets),
        ?liftedLabel(context, facts.volume),
        ?gymName,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: styleOf(context.theme),
    );
  }
}
