// Widget-only: no Isar. The restore and persistence flows that need a real
// database each live in their own file (docs/internals/14_isar-tests.md).

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/history/widgets/session_detail_page.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

import '../../../testing/test_helpers.dart';

final _start = DateTime(DateTime.now().year, 1, 5, 18, 4);

WorkoutSession _push() => WorkoutSession(
  title: 'Push',
  startTime: _start,
  endTime: _start.add(const Duration(hours: 1, minutes: 12)),
  gymId: 3,
  sets: [
    WorkoutSet(
      exerciseId: 1,
      weight: 40,
      reps: 10,
      type: SetType.warmup,
      order: 0,
    ),
    WorkoutSet(exerciseId: 1, weight: 80, reps: 8, order: 1, rpe: 8),
    WorkoutSet(exerciseId: 2, weight: 50, reps: 8, order: 2),
    WorkoutSet(exerciseId: 1, weight: 80, reps: 7, order: 3, rpe: 9),
  ],
);

void main() {
  group('SessionDetailPage', () {
    testWidgets('weights and effort follow the chosen unit and scale', (
      tester,
    ) async {
      await pumpApp(tester, unit: WeightUnit.pounds);
      tester
          .element(find.byType(MyApp))
          .read<SettingsCubit>()
          .setEffortScale(EffortScale.rir);
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => SessionDetailPage(session: _push()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RIR 2'), findsOneWidget);
      expect(find.text('RIR 1'), findsOneWidget);
      expect(find.text('lb'), findsNWidgets(4));
      expect(find.textContaining('lb lifted'), findsOneWidget);
    });
  });
}
