import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:forui/forui.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_env.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/db.dart';
import 'package:tracker/data/services/device_dates.dart';
import 'package:tracker/data/services/device_space.dart';
import 'package:tracker/data/services/sample_data.dart';
import 'package:tracker/data/services/saved_state.dart';
import 'package:tracker/data/services/seed.dart';
import 'package:tracker/data/services/test_mode.dart';
import 'package:tracker/data/services/welcome.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/routing/app_session.dart';
import 'package:tracker/routing/full_device_gate.dart';
import 'package:tracker/routing/home_page.dart';
import 'package:tracker/routing/welcome_gate.dart';
import 'package:tracker/ui/core/themes/large_text_theme.dart';
import 'package:tracker/ui/core/themes/material_theme_bridge.dart';
import 'package:tracker/ui/core/ui/bounce_scroll.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/full_device_page.dart';
import 'package:tracker/ui/core/ui/held_look.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/second_tap_guard.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/test_mode_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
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
    Bloc.observer = const _CubitErrors();

    await _bootstrap();
  }, (error, stack) => AppLog.error('zone', error, stack));
}

/// A saved state that could not be written, on a full disk for one, is
/// reported here and nowhere else.
class _CubitErrors extends BlocObserver {
  const _CubitErrors();

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    AppLog.error('cubit', error, stackTrace);
    super.onError(bloc, error, stackTrace);
  }
}

/// The saved state once opened. It holds a lock on its file, so another try
/// must reuse it: opening it again fails on Windows.
HydratedStorage? _storage;

/// Whether there is room, once the app has looked: another try looks again.
DeviceSpace? _space;

/// Set while the app starts, and for good once it has: a second tap on Retry
/// must not start it again, or put [StartupError] over it.
bool _starting = false;

Future<void> _bootstrap() async {
  if (_starting) return;
  _starting = true;
  // While the files are opened, which this does not wait for.
  scheduleMicrotask(warmUpLaunch);
  final deviceDates = const DeviceDates().read();
  final String documentsPath;
  final HydratedStorage storage;
  final TrackerRepository? repository;
  final Welcome? welcome;
  (TrackerRepository, SampleData)? sandbox;
  try {
    documentsPath = (await getApplicationDocumentsDirectory()).path;
    // First, so that a failed open is in the log file.
    AppLog.init(documentsPath);
    // Before anything is saved, which it may never do at the same time.
    await (_space ??= DeviceSpace(documentsPath)).check();
    storage = _storage ??= await openSavedState(documentsPath);
    HydratedBloc.storage = storage;

    // Test mode starts every launch on fresh sample data.
    if (TestMode.isOn(documentsPath)) {
      try {
        sandbox = await TestMode.openSandbox();
      } catch (error, stackTrace) {
        AppLog.error('test-mode', error, stackTrace);
      }
    }

    // Open the single Isar instance and make the shell available immediately.
    // First-run seeding runs after the first frame, so a slow write cannot
    // delay the initial UI or prevent startup when seeding fails. Test mode
    // leaves the real database closed until it is left.
    repository = sandbox == null ? await _openRepository() : null;
    // A full device has a page of its own, and keeps nothing the guide asks.
    welcome = repository == null || _space!.full
        ? null
        : await Welcome.of(repository, storage);
  } catch (error, stackTrace) {
    AppLog.error('startup', error, stackTrace);
    // Nothing is deleted or reset: what cannot be opened stays for later.
    _starting = false;
    runApp(StartupError(onRetry: _bootstrap, full: _space?.full ?? false));
    return;
  }

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    setWindowTitle("Tracker");
    setWindowMinSize(Size(320, 568));
  }

  // Asked for first, so it is here by now; without it the scope asks again.
  final dates = await deviceDates
      .then<DeviceDateFormat?>((format) => format)
      .timeout(const Duration(milliseconds: 100), onTimeout: () => null);

  // The first screen takes a few frames to build; the launch screen stays until
  // the last of them, and none of them waits for the display.
  final binding = WidgetsBinding.instance..deferFirstFrame();
  runApp(
    DeviceDatesScope(
      initial: dates,
      child: AppSession(
        repository: repository,
        openRepository: () async {
          final repository = await _openRepository();
          await _seedExercises(repository, storage);
          return repository;
        },
        storage: storage,
        documentsPath: documentsPath,
        sandbox: sandbox,
        app: MyApp(space: _space, welcome: welcome),
      ),
    ),
  );
  for (var frame = 2; frame < HomePage.launchFrames; frame++) {
    await binding.endOfFrame;
    binding.scheduleWarmUpFrame();
  }
  await binding.endOfFrame;
  binding.allowFirstFrame();

  if (repository case final repository?) {
    binding.addPostFrameCallback((_) {
      unawaited(_seedExercises(repository, storage));
    });
  }
}

Future<TrackerRepository> _openRepository() async =>
    TrackerRepository(await DbInstance.getIsar());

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
  bool touch,
});

_Themes _themesOf(FThemeData light, FThemeData dark, {required bool touch}) {
  final (navLight, navDark) = (
    strengthenNavLabels(light),
    strengthenNavLabels(dark),
  );
  return (
    light: navLight,
    dark: navDark,
    materialLight: navLight.toCustomMaterialTheme(),
    materialDark: navDark.toCustomMaterialTheme(),
    touch: touch,
  );
}

final _touchThemes = _themesOf(
  FTheme.neutral.light.touch,
  FTheme.neutral.dark.touch,
  touch: true,
);
final _desktopThemes = _themesOf(
  FTheme.neutral.light.desktop,
  FTheme.neutral.dark.desktop,
  touch: false,
);

/// The looks of large text, made the first time it is on.
final Map<(bool, Brightness), FThemeData> _largeTextThemes = {};

/// The look of the app here: [themes] in the phone's brightness, with lines
/// set closer in large text.
FThemeData _themeOf(BuildContext context, _Themes themes) {
  final brightness = Theme.brightnessOf(context);
  final data = brightness == Brightness.light ? themes.light : themes.dark;
  if (!isTightOf(context)) return data;
  return _largeTextThemes[(themes.touch, brightness)] ??= strengthenNavLabels(
    largeTextTheme(data, touch: themes.touch),
  );
}

_Themes get _platformThemes =>
    const <TargetPlatform>{
      .android,
      .iOS,
      .fuchsia,
    }.contains(defaultTargetPlatform)
    ? _touchThemes
    : _desktopThemes;

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.space, this.welcome});

  /// See [FullDeviceGate.space].
  final DeviceSpace? space;

  /// See [WelcomeGate.welcome].
  final Welcome? welcome;

  static final _sheets = SheetObserver();

  @override
  Widget build(BuildContext context) {
    final themes = _platformThemes;
    final theme = context.select<SettingsCubit, AppTheme>(
      (cubit) => cubit.state.theme,
    );

    return SettingsScope(
      child: PersonalRecordsScope(
        child: MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          // Only the languages the app is translated into. Before adding one that
          // reads right to left, handle TabGlow, which measures from the left.
          supportedLocales: const [Locale('en')],
          localizationsDelegates: const [
            ...FLocalizations.localizationsDelegates,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          navigatorObservers: [_sheets],
          // resizeToAvoidBottomInset: false, do not shrink the whole app for the
          // on-screen keyboard (Forui FScaffold defaults to true, which pushed the
          // entire shell, bottom nav included, up onto the keyboard). Pages pad
          // their scrollable content by the keyboard inset instead; see
          // ui/core/ui/keyboard_inset.dart.
          onGenerateRoute: (settings) =>
              settings.name == Navigator.defaultRouteName
              ? FirstPageRoute(
                  settings: settings,
                  builder: (_) => FScaffold(
                    resizeToAvoidBottomInset: false,
                    childPad: false,
                    child: FullDeviceGate(
                      space: space,
                      child: WelcomeGate(
                        welcome: welcome,
                        child: IncomingSplits(
                          after: welcome?.over,
                          child: const HomePage(),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          theme: themes.materialLight,
          darkTheme: themes.materialDark,
          builder: (context, child) => _CappedText(
            child: GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: LookFade(
                look: Theme.brightnessOf(context),
                child: FBasicTheme(
                  data: _themeOf(context, themes),
                  child: TestModeBanner(
                    child: KeyboardDismiss(
                      child: KeyboardReveal(
                        child: FToaster(
                          style: const .delta(padding: .value(toastRoom)),
                          child: FTooltipGroup(
                            child: SecondTapGuard(
                              sheets: _sheets,
                              child: child!,
                            ),
                          ),
                        ),
                      ),
                    ),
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

/// Stops the phone's text size at [maxTextScale] for all of [child].
class _CappedText extends StatelessWidget {
  const _CappedText({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxTextScale,
    child: child,
  );
}

/// Shown in place of the app when its data cannot be opened.
class StartupError extends StatelessWidget {
  const StartupError({super.key, required this.onRetry, this.full = false});

  final Future<void> Function() onRetry;

  /// The device has no room left, which is the reason then.
  final bool full;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: _platformThemes.materialLight,
    darkTheme: _platformThemes.materialDark,
    debugShowCheckedModeBanner: false,
    builder: (context, child) => _CappedText(child: child!),
    home: Builder(
      builder: (context) {
        final theme = _themeOf(context, _platformThemes);
        return FTheme(
          data: theme,
          child: full
              ? FullDevicePage(
                  onCheck: () async {
                    await onRetry();
                    // The app takes the place of this once it opens.
                    return true;
                  },
                )
              : ColoredBox(
                  color: theme.colors.background,
                  child: SafeArea(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: LoadError(
                            what: 'your data',
                            note:
                                'Nothing was deleted. If this keeps happening, '
                                'restart your device. Uninstalling the app '
                                'would erase your workouts.',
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
    return const Directionality(
      // Above the app there is none, and the text would throw in turn.
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Color(0xFF1B1B1F),
        child: Center(child: Text('Something went wrong.')),
      ),
    );
  }
}
