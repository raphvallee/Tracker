import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/personal_best.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// Builds with what [exerciseId] has to beat for a PR in the running
/// workout: null until it is read, and when there is nothing to beat.
class WithPersonalBest extends StatefulWidget {
  const WithPersonalBest({
    super.key,
    required this.exerciseId,
    required this.builder,
  });

  final int exerciseId;
  final Widget Function(BuildContext context, ExerciseBests? bests) builder;

  @override
  State<WithPersonalBest> createState() => _WithPersonalBestState();
}

class _WithPersonalBestState extends State<WithPersonalBest> with DataRefresh {
  ExerciseBests? _best;

  /// What [_best] was last read for.
  (int, int?, DateTime?, WeightUnit)? _readFor;

  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.sessions.watchChanges(),
    repo.exercises.watchChanges(),
    repo.gyms.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    final key = _readFor;
    final start = key?.$3;
    if (repo == null || key == null || start == null) return;
    final id = widget.exerciseId;
    final bests = await readPersonalBests(
      repo,
      [id],
      before: start,
      gymId: key.$2,
      unit: key.$4,
    );
    if (mounted && _readFor == key) setState(() => _best = bests[id]);
  }

  @override
  Widget build(BuildContext context) {
    final (gymId, start) = context.select(
      (WorkoutCubit cubit) => (cubit.state.gymId, cubit.state.startTime),
    );
    final key = (widget.exerciseId, gymId, start, weightUnitOf(context));
    if (_readFor != key) {
      if (_readFor?.$1 != widget.exerciseId) _best = null;
      _readFor = key;
      unawaited(refreshData());
    }
    return widget.builder(context, _best);
  }
}

/// The disc a logged set and a finished exercise are ticked with. A PR has
/// its name in place of the tick, [record] of the way there, and swaps its
/// colors [lit] of the way as the row around it fills in.
class LoggedMark extends StatelessWidget {
  const LoggedMark({
    super.key,
    required this.size,
    this.record = 0,
    this.lit = 0,
  });

  final double size;
  final double record;
  final double lit;

  @override
  Widget build(BuildContext context) {
    final accents = TrackerAccents.of(context);
    final ink = Color.lerp(accents.liveForeground, accents.live, lit)!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color.lerp(accents.live, accents.liveForeground, lit),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (record < 1)
            Icon(
              FLucideIcons.check,
              size: size * 0.58,
              color: ink.withValues(alpha: ink.a * (1 - record)),
            ),
          if (record > 0)
            RecordWord(
              size: size,
              color: ink.withValues(alpha: ink.a * record),
            ),
        ],
      ),
    );
  }
}
