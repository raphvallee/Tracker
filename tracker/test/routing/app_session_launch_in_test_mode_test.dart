// A launch in test mode. One Isar-backed case per file
// (docs/internals/14_isar-tests.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/sample_data.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/routing/app_session.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/test_mode_scope.dart';

import '../../testing/fakes/in_memory_storage.dart';
import '../../testing/test_helpers.dart';

const _schemas = [
  ExerciseSchema,
  GymSchema,
  WorkoutSplitSchema,
  WorkoutSessionSchema,
];

void main() {
  setUpAll(initIsarCore);

  testWidgets('a launch in test mode opens the real database only on leaving', (
    tester,
  ) async {
    final docs = Directory.systemTemp.createTempSync('test_mode_launch');
    late TrackerRepository real;
    late (TrackerRepository, SampleData) sandbox;
    await tester.runAsync(() async {
      real = TrackerRepository(
        await openTestIsar(_schemas, name: 'isar_launch_real'),
      );
      final repo = TrackerRepository(
        await openTestIsar(_schemas, name: 'isar_launch_sandbox'),
      );
      sandbox = (repo, await seedSampleData(repo));
    });
    final storage = InMemoryStorage();
    HydratedBloc.storage = storage;
    var opened = 0;

    await tester.pumpWidget(
      AppSession(
        openRepository: () async {
          opened++;
          return real;
        },
        storage: storage,
        documentsPath: docs.path,
        sandbox: sandbox,
        app: const MaterialApp(home: Scaffold()),
      ),
    );
    BuildContext probe() => tester.element(find.byType(Scaffold));
    expect(RepositoryScope.maybeOf(probe()), same(sandbox.$1));
    expect(opened, 0);

    await tester.runAsync(
      () => TestModeScope.maybeOf(probe())!.setEnabled(false),
    );
    await tester.pump();
    expect(opened, 1);
    expect(RepositoryScope.maybeOf(probe()), same(real));
    expect(HydratedBloc.storage, same(storage));
  });
}
