import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_env.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/db.dart';
import 'package:tracker/data/services/sample_data.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/data/services/test_mode.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/routing/app_session.dart';
import 'package:tracker/routing/home_page.dart';
import 'package:tracker/ui/core/themes/material_theme_bridge.dart';
import 'package:tracker/ui/core/ui/held_look.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/test_mode_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/widgets/incoming_splits.dart';
import 'package:window_size/window_size.dart';

Future<void> main() async {
  return runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      AppLog.error('flutter', details.exception, details.stack);
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      AppLog.error('platform', error, stack);
      return true;
    };
    ErrorWidget.builder = (details) {
      AppLog.error('widget', details.exception, details.stack);
      return _ErrorFallback(details: details);
    };

    await _bootstrap();
  }, (error, stack) => AppLog.error('zone', error, stack));
}

/// The saved state once opened. It holds a lock on its file, so another try
/// must reuse it: opening it again fails on Windows.
HydratedStorage? _storage;

/// Set while the app starts, and for good once it has: a second tap on Retry
/// must not start it again, or put [StartupError] over it.
bool _starting = false;

Future<void> _bootstrap() async {
  if (_starting) return;
  _starting = true;
  // While the files are opened, which this does not wait for.
  scheduleMicrotask(warmUpLaunch);
  final String documentsPath;
  final HydratedStorage storage;
  final Isar isar;
  try {
    documentsPath = (await getApplicationDocumentsDirectory()).path;
    // First, so that a failed open is in the log file.
    AppLog.init(documentsPath);
    storage = _storage ??= await HydratedStorage.build(
      storageDirectory: HydratedStorageDirectory(documentsPath),
    );
    HydratedBloc.storage = storage;
    isar = await DbInstance.getIsar();
  } catch (error, stackTrace) {
    AppLog.error('startup', error, stackTrace);
    // Nothing is deleted or reset: what cannot be opened stays for later.
    _starting = false;
    runApp(const StartupError(onRetry: _bootstrap));
    return;
  }

  // Make the shell available immediately.
  // First-run seeding runs after the first frame, so a slow write cannot delay
  // the initial UI or prevent startup when seeding fails.
  final repository = TrackerRepository(isar);

  // Test mode starts every launch on fresh sample data.
  (TrackerRepository, SampleData)? sandbox;
  if (TestMode.isOn(documentsPath)) {
    try {
      sandbox = await TestMode.openSandbox();
    } catch (error, stackTrace) {
      AppLog.error('test-mode', error, stackTrace);
    }
  }

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    setWindowTitle("Tracker");
    setWindowMinSize(Size(320, 568));
  }

  // The first screen takes a few frames to build; the launch screen stays until
  // the last of them, and none of them waits for the display.
  final binding = WidgetsBinding.instance..deferFirstFrame();
  runApp(
    AppSession(
      repository: repository,
      storage: storage,
      documentsPath: documentsPath,
      sandbox: sandbox,
      app: const MyApp(),
    ),
  );
  for (var frame = 2; frame < HomePage.launchFrames; frame++) {
    await binding.endOfFrame;
    binding.scheduleWarmUpFrame();
  }
  await binding.endOfFrame;
  binding.allowFirstFrame();

  binding.addPostFrameCallback((_) {
    unawaited(_seedExercises(repository, storage));
  });
}

/// Makes the themes and loads the fonts, in every weight the first screen has,
/// which its frames would otherwise do: together that takes longer than all the
/// rest of them.
void warmUpLaunch() {
  final text = _platformThemes.light.typography.body.md;
  const icon = FLucideIcons.house;
  for (final (text, style) in [
    ('Feed', text),
    for (final weight in const [
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ])
      ('Feed', text.copyWith(fontWeight: weight)),
    (
      String.fromCharCode(icon.codePoint),
      TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage),
    ),
  ]) {
    TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )
      ..layout()
      ..dispose();
  }
}

Future<void> _seedExercises(
  TrackerRepository repository,
  Storage storage, {
  int attempt = 0,
}) async {
  try {
    await seedExercisesIfNeeded(repository);
    await addNewSeedExercises(repository, storage);
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'tracker startup',
        context: ErrorDescription(
          'seeding the exercise library (attempt ${attempt + 1})',
        ),
      ),
    );
    if (attempt == 0) {
      await Future<void>.delayed(const Duration(seconds: 1));
      await _seedExercises(repository, storage, attempt: 1);
    }
  }
}

/// The app's light and dark look: Forui's theme and the Material one made from
/// it. Made once: making them takes longer than a frame has.
typedef _Themes = ({
  FThemeData light,
  FThemeData dark,
  ThemeData materialLight,
  ThemeData materialDark,
});

_Themes _themesOf(FThemeData light, FThemeData dark) {
  final (navLight, navDark) = (
    strengthenNavLabels(light),
    strengthenNavLabels(dark),
  );
  return (
    light: navLight,
    dark: navDark,
    materialLight: navLight.toCustomMaterialTheme(),
    materialDark: navDark.toCustomMaterialTheme(),
  );
}

final _touchThemes = _themesOf(
  FTheme.neutral.light.touch,
  FTheme.neutral.dark.touch,
);
final _desktopThemes = _themesOf(
  FTheme.neutral.light.desktop,
  FTheme.neutral.dark.desktop,
);

_Themes get _platformThemes =>
    const <TargetPlatform>{
      .android,
      .iOS,
      .fuchsia,
    }.contains(defaultTargetPlatform)
    ? _touchThemes
    : _desktopThemes;

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themes = _platformThemes;
    final theme = context.select<SettingsCubit, AppTheme>(
      (cubit) => cubit.state.theme,
    );

    return SettingsScope(
      child: PersonalRecordsScope(
        child: MaterialApp(
          supportedLocales: FLocalizations.supportedLocales,
          localizationsDelegates: const [
            ...FLocalizations.localizationsDelegates,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // resizeToAvoidBottomInset: false, do not shrink the whole app for the
          // on-screen keyboard (Forui FScaffold defaults to true, which pushed the
          // entire shell, bottom nav included, up onto the keyboard). Pages pad
          // their scrollable content by the keyboard inset instead; see
          // ui/core/ui/keyboard_inset.dart.
          home: const FScaffold(
            resizeToAvoidBottomInset: false,
            childPad: false,
            child: IncomingSplits(child: HomePage()),
          ),
          theme: themes.materialLight,
          darkTheme: themes.materialDark,
          builder: (context, child) => GestureDetector(
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: LookFade(
              look: Theme.brightnessOf(context),
              child: FBasicTheme(
                data: Theme.brightnessOf(context) == Brightness.light
                    ? themes.light
                    : themes.dark,
                child: TestModeBanner(
                  child: KeyboardReveal(
                    child: FToaster(child: FTooltipGroup(child: child!)),
                  ),
                ),
              ),
            ),
          ),
          // LookFade does it.
          themeAnimationStyle: AnimationStyle.noAnimation,
          themeMode: switch (theme) {
            AppTheme.system => ThemeMode.system,
            AppTheme.light => ThemeMode.light,
            AppTheme.dark => ThemeMode.dark,
          },
          debugShowCheckedModeBanner: false,
        ),
      ),
    );
  }
}

/// Shown in place of the app when its data cannot be opened.
class StartupError extends StatelessWidget {
  const StartupError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: _platformThemes.materialLight,
    darkTheme: _platformThemes.materialDark,
    debugShowCheckedModeBanner: false,
    home: Builder(
      builder: (context) {
        final theme = Theme.brightnessOf(context) == Brightness.light
            ? _platformThemes.light
            : _platformThemes.dark;
        return FTheme(
          data: theme,
          child: ColoredBox(
            color: theme.colors.background,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: LoadError(
                      message:
                          'Tracker could not open your data. Nothing was '
                          'deleted. Try again, or restart your device. '
                          'Uninstalling the app would erase your workouts.',
                      onRetry: onRetry,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ErrorFallback extends StatelessWidget {
  const _ErrorFallback({required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    if (!isProd) return ErrorWidget(details.exception);
    return const ColoredBox(
      color: Color(0xFF1B1B1F),
      child: Center(child: Text('Something went wrong.')),
    );
  }
}
