# Tracker

Tracker is a workout-tracking app for iOS, Android, macOS, Windows and Linux, written in Flutter. You plan a split, log sets at the gym, and see whether you get stronger. Everything stays on the device: there is no server and no account.

The app lives in `tracker/`. Run Flutter and Dart commands from there, and the `*.ps1` scripts from the repository root.

## Flutter runs through FVM

**Start every Flutter and Dart command with `fvm`:** `fvm flutter test`, `fvm dart format .`. Do the same with commands you copy from a package's README, the Flutter docs or an error message.

[FVM](https://fvm.app) runs the exact version `.fvmrc` names and downloads it when it is missing. A bare `flutter` or `dart` is whatever SDK the computer happens to have: `pub get` refuses it, or it formats and generates code differently from CI.

- **New worktree? Run `fvm flutter pub get` in `tracker/` first.** Until then there is no `.dart_tool`, so `fvm dart format` warns that it cannot read `analysis_options.yaml`, and you cannot look up the source of a package.
- The `*.ps1` scripts and the pre-commit hook call `fvm` themselves. The CI workflows call plain `flutter`, which is the version of `.fvmrc` there.
- **`fvm` is not found?** Install it ([how](docs/operations/00_development.md#install-fvm)) or say so. Do not fall back to a bare `flutter`.
- **Never change the Flutter version to get past an error.** Upgrading is [a change of its own](docs/operations/00_development.md#upgrade-flutter). `fvm global` and `fvm flutter upgrade` are not how it is done.

## Not in production yet: do not write migrations

The app has no production users. Change the Isar schema, the exercise seed and the saved state (hydrated payloads) directly, and **do not add migrations**: no data migrations, no seed batches for existing installs, no parsers for old payload versions, no migration tests. Losing local data to such a change is acceptable; say in your summary when a change needs a reinstall or a data reset. The migration code that already exists stays: do not remove it, and do not extend it.

**When the user asks to put the app in production** (the first real release on the iOS App Store or the Android Play Store), replace this section with one saying that the app is in production and that every change to stored data needs a migration that keeps users' data, and update [02_state-and-persistence.md](docs/internals/02_state-and-persistence.md) to match.

## What we do not compromise on

1. **No logged set is ever lost.** A running workout survives leaving the page, a restart and a failed save. Deleting a past workout is never one tap away.
2. **Offline and private.** Data leaves the phone only when the person exports or shares it. A shared split never carries weights or workouts.
3. **Fast.** The worst UI frame of a typical action should take 4 ms or less. See [12_performance.md](docs/internals/12_performance.md).
4. **One obvious next step.** During a workout the next step is one docked button in thumb reach. New features must not add a second one.
5. **Honest numbers.** A weight, a 1RM or a PR the data cannot support is not shown. The app never guesses across machines it has not measured.

Prefer simple systems. Do the smallest change that makes the right behavior unsurprising, and do not widen the task. If you think there is a better solution than the one asked for, say so, then do what was asked. If a rule here fights the task, say it loudly and get a sign-off before breaking it.

## Where code lives

`tracker/lib/` follows Flutter's [app architecture case study](https://docs.flutter.dev/app-architecture/case-study#package-structure): MVVM with repositories, data and domain grouped by type, UI grouped by feature.

- `domain/models/` - Isar models, drafts and value types. `domain/services/` - the pure logic: analytics, planning, sharing, backup. No database, no widgets.
- `data/repositories/` - the only way to stored records, through `TrackerRepository`. `data/services/` - opening the database, seeding, import and export, test mode, logging.
- `ui/<feature>/` - `widgets/` and `view_models/` of `feed`, `history`, `workout`, `splits`, `exercises`, `import`, `settings` and `analytics`. `ui/core/ui/` - the shared widgets. `ui/core/themes/` - theme and accents.
- `routing/` - the five-tab shell and the app session. `utils/` - input parsing and validators. `main.dart` - the composition root.

Dependencies point one way: `ui` to `data` to `domain`. `domain` imports nothing of the app outside itself, and `ui` never imports Isar. The whole picture is in [01_architecture.md](docs/internals/01_architecture.md).

Outside `lib/`: `tracker/test/` mirrors it by file name, `tracker/testing/` holds test helpers, `tracker/integration_test/` captures the real app, `tracker/benchmark/` measures frames, and `tools/tracker_lints/` holds our own lint rules.

### Internal docs by area

Read the matching doc before you change code in that area.

| Area | Read first |
| --- | --- |
| Words used in code and UI | [00_glossary.md](docs/internals/00_glossary.md) |
| Layers, startup, who owns what | [01_architecture.md](docs/internals/01_architecture.md) |
| Isar models, cubits, saved state, refreshing pages | [02_state-and-persistence.md](docs/internals/02_state-and-persistence.md) |
| Running a workout, supersets, holds, rest, PRs | [03_workout.md](docs/internals/03_workout.md) |
| Past workouts, editing and restoring them | [04_history.md](docs/internals/04_history.md) |
| Split editing, drafts, sharing, backup files | [05_splits-and-sharing.md](docs/internals/05_splits-and-sharing.md) |
| Machine weights across gyms | [06_gym-factors.md](docs/internals/06_gym-factors.md) |
| Training blocks | [07_training-blocks.md](docs/internals/07_training-blocks.md) |
| Estimated 1RM: the rule and its evidence | [08_one-rep-max.md](docs/internals/08_one-rep-max.md) |
| Graphs | [09_analytics.md](docs/internals/09_analytics.md) |
| Shared widgets, colors, wording, screen decisions | [10_ui.md](docs/internals/10_ui.md) |
| Any animation or gesture | [11_motion.md](docs/internals/11_motion.md) |
| Frame times, pages that rebuild too often | [12_performance.md](docs/internals/12_performance.md) |
| Any test | [13_testing.md](docs/internals/13_testing.md) |
| A test that opens a real Isar database | [14_isar-tests.md](docs/internals/14_isar-tests.md) |

### Runbooks

These procedures are worked out and proven. Follow them; do not research another way.

| Task | Runbook |
| --- | --- |
| Set up, run, generate code, run CI locally | [00_development.md](docs/operations/00_development.md) |
| Screenshots and videos of the app | [01_screenshots-and-video.md](docs/operations/01_screenshots-and-video.md) |
| Measure frame times | [02_frame-times.md](docs/operations/02_frame-times.md) |
| Install on an iPhone from Windows | [04_iphone-from-windows.md](docs/operations/04_iphone-from-windows.md) |
| Create or publish a GitHub release | [05_release.md](docs/operations/05_release.md) |

## Ways to hurt yourself

1. **Two Isar cases in one test file, or a bare awaited database call while the app is on screen.** Both pass on your PC and hang on the 4-core CI runner. One Isar-backed case per file, and `runWithApp` for calls made with the app on screen.
2. **Searching the whole disk.** `find /` walks every drive on Windows and takes 30 minutes or more. `tracker/.dart_tool/package_config.json` names the folder of every package, the SDK and the fonts in `forui` included. Tests load their fonts with `tracker/testing/test_fonts.dart`.
3. **Running `fvm flutter drive` yourself.** It uninstalls the app when it ends, with the workouts on that device. Use `compare-frame-times.ps1`.
4. **Running the iPhone script without `'-Loop:$false'`.** The loop never ends. Never remove an app from the iPhone without asking: that deletes its workouts.
5. **Writing private data here.** The repository is public. No Apple ID, device id, token or real workout data.
6. **A computed getter on an Isar model class.** The generator stores it as a column. Put it in an extension.
7. **Relying on the shell's current folder.** It carries over between commands, so a second `cd tracker` fails. Use absolute paths.
8. **Writing a large file inside a shell command.** Windows refuses a command over about 32,000 characters. Use your file-writing tool.
9. **Handling CRLF.** Every text file here is LF, on Windows too (`.gitattributes`). An edit script needs no `\r\n` branch, only `newline=''` or `newline='\n'` in Python so that it writes none.

## Hit every case

The most common defect is a change that works for the set you tried and is wrong everywhere else. Before you call a change done, walk the rows it touches:

- **Sets.** Working and warm-up. Timed exercises, whose `reps` are seconds. Sets without a weight, and assisted ones with a negative weight.
- **Plan rows.** Fixed exercises, movements with no exercise chosen yet (a negative stand-in id), exercises swapped or missing at this gym, supersets in both layouts.
- **Where sets are entered.** The exercise page, Edit workout and the split's set sheet, each with the keypad and steppers, the keypad and ruler, and the phone keyboard.
- **Display settings.** kg and lb. RPE and RIR. Light and dark. Weights are stored in kilograms and ratings as RPE, whatever is shown.
- **What is in view.** With and without a training block. At the home gym and at another one. An empty library, no split, a first workout.
- **Every page that shows the data.** Tabs and the pages in them stay mounted, so a page that read something once must read it again when it changes ([02_state-and-persistence.md](docs/internals/02_state-and-persistence.md#keeping-pages-fresh)).
- **A new stored field.** The backup and its JSON Schema, `sets.csv` for a set, the shared split format for a plan, the drafts and their change lists, and the sample data.
- **Devices.** 320 px wide, large text, reduced motion, a screen reader, a mouse. iOS goes back with a swipe, Android with its system gesture.
- **The way back.** What can be turned on, added or started can be turned off, removed or undone.

## Verifying

- `pwsh ./check.ps1` must be clean. It runs the analyzer, our own rules from `tools/tracker_lints/` and the tests that import what you changed, all at once, and prints only what is wrong. `fvm flutter analyze` alone does not run our rules.
- Name the tests when others matter too: `pwsh ./check.ps1 test/domain test/ui/workout/workout_superset_test.dart`. CI runs all of them. `test/ui/` has a folder only for features that have tests, so `ls` it first.
- Running `fvm flutter test` yourself? Add `-r failures-only` instead of cutting the output with `tail`: tests that pass print nothing, and every failure prints in full.
- A temporary test goes in `tracker/test/scratch/`, which git and the analyzer ignore. To try something on the whole app, copy [`testing/templates/probe.dart`](tracker/testing/templates/probe.dart) there, see [temporary probes](docs/internals/13_testing.md#temporary-probes).
- After a change to an Isar annotation or model field: `fvm dart run build_runner build`, and commit the `*.g.dart` files. Never edit those by hand.
- After a visible change, look at it: `pwsh run-visual-tests.ps1` renders every page, then read the PNGs. One page, interaction or motion: `pwsh ./capture.ps1 -Scenario <name>` (add `-Mode video` for motion). Name all the scenarios you need in one call, and write a one-off scenario in `tracker/test/scratch/`, see [01_screenshots-and-video.md](docs/operations/01_screenshots-and-video.md).
- Proof is not a permanent test. Commit a new test only when it clears the keep bar in [13_testing.md](docs/internals/13_testing.md#what-to-test). Zero new tests is a normal outcome for a narrow fix.

## Commits and pull requests

Follow [CONTRIBUTING.md](CONTRIBUTING.md). In short: [Conventional Commits](https://www.conventionalcommits.org/) (`fix(workout): keep the rest clock after a swap`), one problem per pull request, and a line on stored data: whether the change needs a reinstall or a data reset.

**Every visible change needs a before and an after in its pull request: images for what stands still, videos for what moves.** Capture them before you open it ([how](docs/operations/01_screenshots-and-video.md#before-and-after-for-a-pull-request)). If you cannot, open it as a draft and say what is missing. With nothing visible changed, write "No visible change".

## Documentation

Most code changes need no documentation change. Agents and people can read the code.

- `docs/internals/` is for decisions and their reasons, constraints that span files, and traps the source does not show. Before you add a paragraph, ask what a maintainer would get wrong without it. If reading the code answers that, leave it out.
- Do not list files, classes, fields, methods, settings or payload versions, do not retell what a screen looks like, and do not append a summary of your change. All of that drifts. Doc comments, types and tests already record it.
- A reason that belongs to one file is a doc comment in that file. Link to the source instead of copying it.
- When a documented decision changes, rewrite or remove its text. Do not add a second account next to the first.
- `docs/operations/` holds procedures. Correct a runbook in the same change that makes it wrong.
- This file is read at the start of every session. Keep it to rules that apply across the repository, and put everything else in the doc of its area.
- Do not commit plans, research notes or work in progress. A merged pull request is the record of what was done.

## Taste

- Complexity belongs in `domain/services`, as pure functions. Widgets read and draw.
- One shared widget per job. Extend it instead of building a second one; a widget everything must go through gets a lint rule.
- Types over annotations and casts. Reading saved JSON never casts loosely: what is malformed falls back to a safe default.
- Default to no comment. Write one for a constraint, a quirk or a reason the code cannot show.
- Nothing repaints forever, and nothing animates what is being typed.
- UI text is short, in sentence case, and says what happens. No jargon the app has not explained.
