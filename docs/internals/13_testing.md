# Testing

Rules for writing tests, and for asking for them in review.

**Before you write a test that opens a real Isar database, read [Isar tests on CI](./14_isar-tests.md).** Each Isar-backed case gets a `*_test.dart` file of its own, or it hangs on the CI runner while passing on your PC.

## What to test

**Proof is not a permanent test.** Every fix needs proof, recorded in the pull request: a repro command, a temporary test, a scenario run, a runtime trace, or before and after captures. A temporary test stays in [`test/scratch/`](#temporary-probes) unless it clears the keep bar. Zero new tests is a valid, expected outcome for a narrow fix.

**Keep bar.** Commit a new test (or table row) only when both are true:

1. It catches a realistic regression that Dart's types, lint and the existing tests miss.
2. Normal users would hit it and we would drop work to hotfix it, or it guards a high-consequence area: data loss or corruption, a lost or stuck workout, migrations (Isar, hydrated payloads), protocol correctness (backups, shared splits), security, or a documented perf guard.

**Leave out** what types already guarantee, trivial logic, smoke runs, mock-call mirrors, callback wiring, static text and props, exotic edges, cosmetic, copy, ordering, threshold, focus, scroll and animation tweaks, one-off typo or null guards, dev and CI tooling, and redundant rows that take the same branch as a kept one.

- Changes to main flows of persistence, workout logging, migrations, backup or split sharing ship with focused tests.
- **Extend before you add.** When a test covers the behavior, add a row or an assertion there. Almost never create a new test file for a single bug fix. An Isar-backed case that clears the bar is the exception: it needs its own file.
- **Test at one layer**, the lowest one that fails on `main`. When a shared helper fixes several call sites, test one representative caller.
- **Widget tests are expensive**, Isar-backed ones most of all. Add one only when the behavior clears the bar and needs real widgets. Logic a widget calls gets a unit test in `test/domain/` or a cubit test. Visual, layout and focus polish gets before and after captures as proof, and no test.
- **In review**, a request for a test must name the realistic regression and why existing checks miss it. Never request tests for exotic edges, cosmetic tweaks or optional nits. Flag any new test that breaks these rules and name the fix: delete it, fold it into an existing case, keep one layer, or move pure logic out of a widget test.

## Where tests go

`tracker/test/` mirrors `tracker/lib/` by file name; the `domain` and `data` tests sit flat, and a feature without tests has no folder:

| Folder | Holds | Cost |
| --- | --- | --- |
| `test/domain/`, `test/utils/` | pure Dart, no database, no widgets | milliseconds |
| `test/data/` | repositories and services on a real Isar | a process per file |
| `test/ui/<feature>/` | cubits and widgets | seconds |
| `test/ui/visual_screenshots/`, `test/ui/hig_pages_test.dart` | the sweep that renders every page | the slowest |
| `test/scratch/` | temporary probes, ignored by git and the analyzer | |

A widget test fails after 60 seconds (`test/flutter_test_config.dart`). One that reaches that limit is almost always waiting for real IO, such as fonts, files, `toImage` or Isar, outside `tester.runAsync`: fix that instead of raising the limit.

Helpers live in `tracker/testing/`, and no test file imports another. The sweep body, `visual_screenshot_sweep.dart`, stays beside the size files that run it. Named captures live in `testing/capture_scenarios.dart`, and `capture.ps1` runs them; `tracker/integration_test/` holds the legacy real-window captures and `tracker/benchmark/` measures on a device. `flutter test` runs neither integration folder.

## Temporary probes

Put a probe in `tracker/test/scratch/`, with a name that ends in `_test.dart`. Not in `build/`: `test/flutter_test_config.dart` does not reach it there, so a hang takes 10 minutes instead of 60 seconds. Not elsewhere under `test/`: it shows up in `git status` and fails the analyzer.

- **Pure logic** needs no database. `seedExercises()` returns the built-in library, which saves you from making valid `Exercise`s by hand.
- **A page, a tap, something saved:** copy [`testing/templates/probe.dart`](../../tracker/testing/templates/probe.dart). It is the whole app on a real database with the sweep's data, and it runs as it is.
- **How something looks:** write a [capture scenario](../operations/01_screenshots-and-video.md#adding-a-scenario), not a probe.

Look up the constructors and methods you call before the first run. A wrong guess costs a compile, and is a common reason for a first run to fail.

## The screenshot sweep

The sweep opens every page and sheet with real fonts, and fails on any render exception, overflow included. CI runs it at 375x667 only, once as it is and once at twice the text size with Bold Text, where a page runs out of room first; the other sizes are run by hand. A new page or sheet gets a `visit()` line in it. [Screenshots and video](../operations/01_screenshots-and-video.md) explains how to run and read it.

`test/ui/hig_pages_test.dart` opens the same pages and checks them against Apple's Human Interface Guidelines: text size, contrast in both looks, tap targets, names for a screen reader, and overflows with text at twice its size. Text that ends in an ellipsis at that size is no finding: a name in a list may, when a page shows the whole of it. It draws them as an iPhone, because the sweep forces Windows, where Forui's text is smaller. [`hig.yaml`](../../tools/tracker_lints/hig.yaml) decides whether a finding fails it.
