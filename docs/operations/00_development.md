# Development

Everything you need from a fresh clone to a green pull request. Flutter and Dart commands run from `tracker/`, the `*.ps1` scripts from the repository root.

## First checkout

You need Git, PowerShell 7 for the scripts, and [FVM](https://fvm.app), which brings the right Flutter. You do not need to install Flutter yourself.

### Install FVM

On macOS, Linux and WSL:

```bash
curl -fsSL https://fvm.app/install.sh | bash
```

Then add `~/fvm/bin` to your PATH, as the script says at the end.

**That script stops on Windows**, in Git Bash too, with `unsupported OS: MINGW64_NT`. Download the `windows-x64` zip from the [FVM releases](https://github.com/btwld/fvm/releases/latest) instead, and put its `fvm.exe` in a folder on your PATH. Do not use `dart pub global activate fvm` there: it only makes an `fvm.bat`, which Git Bash, and so the pre-commit hook, does not find as `fvm`.

FVM keeps its SDKs in `~/fvm`. To keep them elsewhere, run `fvm config --cache-path <folder>` before the first install.

### Set up the clone

```bash
git config core.hooksPath .husky   # once per clone: turns the pre-commit hook on
fvm install                        # the Flutter version of .fvmrc, and the link for your IDE
cd tracker
fvm flutter pub get
```

**From here on, every Flutter and Dart command starts with `fvm`.** It finds [`.fvmrc`](../../.fvmrc) from any folder of the repository, and installs a missing version by itself. A new worktree therefore needs only `fvm flutter pub get`, and `fvm install` when you open it in an IDE.

### Point your IDE at it

`fvm install` makes `.fvm/flutter_sdk`, a link to the SDK. VS Code finds it when you open the repository root. In Android Studio and IntelliJ, set **Settings > Languages & Frameworks > Flutter > Flutter SDK path** to the full path of that link, and check it again after an upgrade: the IDE may have saved where the link led.

## Run the app

```bash
fvm flutter devices
fvm flutter run -d <device>
```

Android Studio and IntelliJ find ready run configurations in `tracker/.run/`. To put the app on an iPhone from a Windows PC, follow [its runbook](./04_iphone-from-windows.md).

- **Try things on sample data.** Settings has a Test mode switch in development builds. It opens a separate sample database, so your own workouts are not touched.
- **Read the log.** The app writes `tracker.log` to its documents folder.
- **Build as production does** with `--dart-define=APP_ENV=prod`. That hides the test mode switch. The release workflows pass it, so their builds, the one on an iPhone [from Windows](./04_iphone-from-windows.md) included, start with test mode off; five taps on the version footer at the foot of Settings turn it on. They also pass the defines that fill the version at the foot of Settings.

## Generated code

After a change to an Isar annotation or a model field:

```bash
fvm dart run build_runner build
```

Commit the `*.g.dart` files it writes, and never edit them by hand. It only reads `lib/domain/models/`, so a model in another folder is not generated.

## Check your change

```powershell
pwsh ./check.ps1                                                          # the tests that import what you changed
pwsh ./check.ps1 test/domain test/ui/workout/workout_superset_test.dart   # the tests you name
```

It runs the analyzer, the app's own rules and those tests side by side, and prints only what is wrong, plus the warnings of the rules that [`hig.yaml`](../../tools/tracker_lints/hig.yaml) sets to `warn` in the files you changed: those pass. `-AllWarnings` prints them for every file. `-NoTests` leaves the tests out. A test that reaches your change through another file is not picked by itself: name it, or name `test` for all of them. CI runs all but three of the four screenshot sweeps.

- **The app's own rules are not part of `fvm flutter analyze`, nor of the IDE.** They were an analyzer plugin, and a plugin gets no cache: every analysis, a one-line change included, worked out Flutter and all packages again and took 30 seconds instead of 3. `check.ps1` compiles them to a program once and shares it between worktrees. To change a rule, work in `tools/tracker_lints/`, where `fvm dart analyze` and `fvm dart test` check them. A change to `hig.yaml` needs no compile.
- **The rules that need a drawn page are not in a plain `check.ps1`** unless you changed them, as they take over a minute. CI runs them. After a change to a shared widget or the theme, name them: `pwsh ./check.ps1 test/ui/hig_pages_test.dart`.
- **A new `--dart-define` value compiles everything again.** Flutter keeps one compiled app per set of defines, so a value that changes from run to run costs 10 to 25 seconds each time. Pass a setting to a test as an environment variable and read it with `Platform.environment`.

To look at a visible change, `pwsh run-visual-tests.ps1` renders every page, see [screenshots and video](./01_screenshots-and-video.md). Before you write a test, read [testing](../internals/13_testing.md).

## Commit

When Dart files of `tracker/` are staged, the pre-commit hook runs `dart fix --apply` and `dart format` through FVM and stages those files again. Nothing else is added to the commit, so stage new files yourself. A file staged only in part is not formatted: the hook names it.

In a clone or worktree without resolved packages the hook runs `flutter pub get` first. It stops the commit if that fails, or if it does not find `fvm`.

The message rules are in [CONTRIBUTING.md](../../CONTRIBUTING.md#commit-messages).

## Upgrade Flutter

The version stands in two files, and both change in one commit:

1. `fvm use <version> --force --skip-pub-get` at the repository root writes `.fvmrc`. `--force` is needed because the root has no `pubspec.yaml`.
2. Set `environment: flutter:` in [`tracker/pubspec.yaml`](../../tracker/pubspec.yaml) to the same version. It is the guard: `pub get` then refuses any other SDK, and CI fails when the two files differ.
3. Run `fvm flutter pub get`, the analyzer, the tests and the screenshot sweep.

The analyzer package pinned in `tools/tracker_lints/pubspec.yaml` moves with the Dart SDK. The program that runs the rules uses parts of it that are not public, so expect to adapt `lib/src/runner.dart`.

## What CI runs

The workflows take the Flutter version from `.fvmrc` through [`flutter-action`](https://github.com/subosito/flutter-action), not FVM, which keeps their SDK cache small. That is why their steps call plain `flutter`.

[`dart.yml`](../../.github/workflows/dart.yml) runs on every pull request that changes the app or the lint rules, and does this:

| Job | Fails when |
| --- | --- |
| `analyze` | the analyzer or one of our own rules reports anything, or those rules did not run |
| `lints` | the lint rules' own tests fail |
| `codegen` | the committed `*.g.dart` files are not what the generator writes, or a dependency is unused or undeclared |
| `test` | a test fails; the files are split over seven runners |

A `v*` tag runs the same checks beside the iOS, Android and Windows builds, see [releases](./05_release.md).

### A test that only fails on CI

It is most likely an Isar test that ran out of native workers: the runner has 4 cores and your PC has more. [Isar tests on CI](../internals/14_isar-tests.md) explains it and how to reproduce it, on WSL or with [`act`](https://github.com/nektos/act). `run-github-actions-locally.ps1` installs `act` and Docker for that and starts Docker; it asks for administrator rights. On macOS it is incomplete and untested.
