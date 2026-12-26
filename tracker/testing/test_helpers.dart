import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/main.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

import 'fakes/in_memory_storage.dart';

/// The screenshot sweeps and capture scenarios render many frames, so they run
/// past the limit of `test/flutter_test_config.dart`.
const screenshotTimeout = Timeout(Duration(minutes: 10));

Future<void> initIsarCore() async {
  await Isar.initializeIsarCore(
    libraries: {
      Abi.windowsX64: 'test/assets/isar_windows_x64.dll',
      Abi.linuxX64: 'test/assets/libisar_linux_x64.so',
      // The vendored dylib is a universal binary (x64 + arm64), so both macOS
      // ABIs point at the same file. Without an arm64 entry, isar_community
      // falls back to a bare `libisar_macos_arm64.dylib` lookup and fails
      // (Apple Silicon Macs and arm64 CI runners).
      Abi.macosX64: 'test/assets/libisar_macos.dylib',
      Abi.macosArm64: 'test/assets/libisar_macos.dylib',
    },
  );
}

/// Open a throwaway Isar DB (no path_provider) in a temp directory.
///
/// [name] labels both the temp directory and the Isar instance; multiple
/// instances can coexist in one process only with distinct names.
Future<Isar> openTestIsar(
  List<CollectionSchema<dynamic>> schemas, {
  String name = 'isar_test',
}) async {
  final dir = Directory.systemTemp.createTempSync(name);
  return Isar.open([...schemas, IdMarkSchema], directory: dir.path, name: name);
}

/// Awaits [io], a test's own database call, while the app stays pumped. Use it
/// for every one made once the app is on screen, never a bare
/// `tester.runAsync(() => repo...)`: an Isar transaction holds one of libisar's
/// workers (one per CPU) until Dart commits it, and the app's transactions only
/// get there between pumps. With every worker held, a call awaited inside
/// `runAsync` waits for pumps that cannot come (docs/internals/14_isar-tests.md).
Future<T> runWithApp<T>(WidgetTester tester, Future<T> Function() io) async {
  Future<T>? result;
  var done = false;
  await tester.runAsync(() async {
    result = io()..whenComplete(() => done = true).ignore();
  });
  for (var round = 0; round < 500 && !done; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  if (!done) fail('the database call did not finish');
  return (await tester.runAsync(() => result!)) as T;
}

Finder fButtonByTooltip(String tooltip) => find.byWidgetPredicate(
  (w) => w is FButton && w.semanticsTooltip == tooltip,
);

Future<WorkoutCubit> pumpApp(
  WidgetTester tester, {
  WeightUnit unit = WeightUnit.kilograms,
}) async {
  // Every pumped HydratedCubit (WorkoutCubit/SettingsCubit) reads storage at
  // construction; ensure it is initialized even when the caller's file doesn't.
  HydratedBloc.storage = InMemoryStorage();
  final cubit = WorkoutCubit();
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<WorkoutCubit>(create: (_) => cubit, lazy: false),
        BlocProvider<SettingsCubit>(
          create: (_) => SettingsCubit()..setUnit(unit),
          lazy: false,
        ),
        BlocProvider<SplitDraftsCubit>(
          create: (_) => SplitDraftsCubit(),
          lazy: false,
        ),
      ],
      child: const MyApp(),
    ),
  );
  await tester.pumpAndSettle();
  return cubit;
}

Future<WorkoutCubit> pumpAppPage(
  WidgetTester tester,
  Widget page, {
  WeightUnit unit = WeightUnit.kilograms,
}) async {
  final cubit = await pumpApp(tester, unit: unit);
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
  await tester.pumpAndSettle();
  return cubit;
}

Future<void> waitFor(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue, reason: 'Timed out waiting for condition');
}
