# Isar tests hang on the 4-vCPU CI runner

Read this before adding a widget or integration test that touches a real Isar
database. The failure only shows up on GitHub's `ubuntu-latest` runner, which
has 4 vCPUs. It passes on developer machines, which usually have 6 to 16 cores,
so it is easy to misdiagnose. Debugging it from the CI log alone took hours.

## Symptoms

- `flutter test` passes locally (Windows or macOS) but a `Dart / test` shard
  fails on GitHub.
- The failing tests report `TimeoutException after 0:01:00.000000: Test timed
  out after 1 minutes`, or `0:00:30.000000` for a `test` without widgets. The
  screenshot sweep and captures have 10 minutes.
- The timeout hits a test that does nothing unusual, and sometimes a *later*,
  simple repository test (one that only does `put` and `getById`) is the one
  reported as timing out.
- Removing an unrelated `print`, reordering tests, or adding `pumpAndSettle`
  does not help.

## Root cause

`libisar` (the native Isar core) runs a native worker pool sized to the number
of CPUs the process may use: 4 workers on a 4-vCPU machine. An async
transaction, reads included, holds one worker from its begin until Dart sends
its commit (`isar_core_ffi/src/txn.rs`). Dart needs a turn between the two.

In a widget test the app's code runs in the fake-async zone, so its
transactions only get that turn on a `pump`. When the pages on screen have as
many reads open as there are workers, every worker waits for a pump. A test
that then awaits a database call inside `tester.runAsync` never pumps: its call
waits for a worker, the workers wait for a pump, and nothing moves again.
Transactions still open when a test ends keep their workers too, which is why
several Isar-backed cases in one process run out.

Watchers hold no worker, they are only callbacks. What they cost is the reads
the app starts again when they fire, on every mounted page that listens.

**The app itself cannot hang this way.** Its event loop always runs, so every
transaction gets to its commit and frees its worker; with few cores the reads
queue. 300 reads and writes started at once, with 40 watchers reading again,
all finish on a normal event loop with 1 and with 2 cores.

The result is not a crash. Native IO just stops returning, so the Dart future
never completes, and the test sits until the `test` package's timeout fires.
Because the stall is in native code, the stack trace points at the Dart line
that was waiting, which is usually an innocent `await` in the test or widget.

The same test file can pass on a 6-core laptop because its pool is larger.

The original occurrence is documented in commit `36405dd` ("Fix Test Suite
running on 4 vCPU failing"). It split the overflow sweep into one
`*_test.dart` file per window size, with the comment: "libisar's native worker
pool is sized to the CPU count (4 on the CI runner), and one process running 6
size cases in a row wedges native IO around the 5th case." That sweep has
since been removed; the screenshot sweep in
`tracker/test/ui/visual_screenshots/` is split the same way.

## Rules

1. **One Isar-backed case per test file.** Flutter runs each `*_test.dart` file
   in its own process, and each process gets a fresh native pool. A file with
   several Isar-backed `testWidgets` or `test` cases is the failure pattern.
2. Widget-only tests that never open Isar can share a file. Only put the
   Isar-backed cases in their own files.
3. Put shared fixtures and helpers in `tracker/testing/`, not in a test file
   that another test imports. See `tracker/testing/session_edit_helpers.dart`.
4. Use `tester.runAsync` for Isar IO inside a `testWidgets` body. Real IO does
   not complete in the fake-async zone.
5. Do not rely on `pumpAndSettle` when a real Isar watcher is on screen. Use
   timed pumps (see `settleSessionFlow` in the same helper file).
6. Do not change `flutter test --concurrency` or the workflow's thread count to
   fix this. It is a per-process problem, and changing concurrency only moves
   the failure.

## Worked example: `session_edit_delete_test.dart` (PR 28)

The original file had five Isar-backed cases in one process: the saved-edit
widget test, the delete widget test, the repository round-trip, and the
`setUpAll` Isar init. On the 4-vCPU runner:

- The saved-edit test passed.
- The delete widget test hung for the full 10-minute test timeout.
- The repository round-trip test then timed out after 30 seconds, because the
  pool was already wedged by the earlier hang.

The reported failure was the repository test, which looked like a repository
bug. It was not. The delete test was the first to stall.

The fix was to split the file, as described in rule 1:

- `session_edit_delete_test.dart`: widget-only tests, no Isar (later removed
  when History was redesigned)
- `session_edit_persist_test.dart`: saved-edit persistence
- `session_delete_persist_test.dart`: delete persistence
- `session_edit_delete_repo_test.dart`: repository round-trip (later removed
  as redundant with `tracker/test/data/session_repository_test.dart`)

After the split, `act` with a 4-CPU container passed 130 tests.

## How to reproduce in WSL (fastest)

With FVM ([install](../operations/00_development.md#install-fvm)) and a clone of the
branch inside WSL:

```bash
timeout 40 taskset -c 0-3 fvm flutter test test/ui/splits/split_day_rest_test.dart
```

- `taskset` limits the CPUs `libisar` sees, so the pool gets as many workers.
  Fewer cores (`-c 0-1`) show the problem sooner.
- Limiting the cores of a Windows process did not reproduce it.
- Use `timeout`: `flutter test --timeout` does not shorten a `testWidgets`
  case, which waits the limit of `test/flutter_test_config.dart`.

## How to reproduce on Windows with `act`

Use the repo script `run-github-actions-locally.ps1` to install and start
Docker and `act`. The `act` options below are what reproduce the GitHub
runner:

```powershell
act pull_request -W .github/workflows/dart.yml -j test --matrix shard:0 `
  -P ubuntu-latest=catthehacker/ubuntu:act-latest `
  --container-architecture linux/amd64 `
  --container-options "--cpus 4 --cpuset-cpus 0-3" `
  --bind
```

- `--container-options "--cpus 4"` matches the GitHub runner's CPU count. This
  is what makes the pool-wedge reproduce locally. Without it, the Linux
  container sees the host's CPU count and passes. `--cpuset-cpus 0-3` also
  makes the container report 4 CPUs (`--cpus` alone only caps the time), so
  `flutter test` runs as many files at once as on GitHub.
- The tests run in seven `test` shards; `--matrix shard:N` picks one (0 to 6).
  Run the shards one at a time: `act` starts matrix jobs together, and on the
  same 4 CPUs they slow each other down. `-j analyze`, `-j lints` and `-j codegen` run everything else.
- `--bind` mounts the host folder directly. Without it, `act` copies the
  workspace without a usable `.git`, and the step "Ensure generated code is
  committed" fails with `fatal: not a git repository`. That is an `act`
  limitation, not a test failure.
- `catthehacker/ubuntu:act-latest` is the image that has the tools the Flutter
  action expects. The default `act` image does not.

### Run from a clean clone

`act` copies the working directory, so uncommitted changes count. Run it
from a fresh clone of the branch to avoid testing the wrong code.

Before you trust a result, confirm which commit was tested:

```powershell
git -C <clone> log --oneline -1
```

In this PR, an earlier `act` run reported success on the wrong commit because a
`git reset` failed silently and the old commit was still checked out. Always
check the commit first.

### Read the log, not the tail

`act` prints a final `Job failed` line that is easy to miss when piping through
`Select-Object -Last 3`. Look for `❌  Failure` and `Test timed out` in the full
log:

```powershell
Select-String -Path <log> -Pattern '❌|Test timed out|tests passed|tests failed'
```

## Debugging an Isar stall

- The `SWEEP:` and `SCREENSHOT:` markers in the visual sweep name the stage
  that stalled. Add similar markers when you write a new Isar-heavy flow.
- A `TimeoutException` means the test hung, not that it was slow.
  Don't raise the timeout. Find the case that opened Isar first.
- Check how many Isar instances the file opens. Each `openTestIsar` in one
  file counts toward the pool. Widget tests that open Isar and never close it
  (because close never completes in fake async) make the pool worse for later
  tests in the same process.
- Check for `print` or `debugPrint` left in production code. The CI log shows
  them, but they do not cause the stall.

### Database calls once the app is on screen go through `runWithApp`

Never await a repository call inside `tester.runAsync` while the app is on
screen, not even a read, and not even after the write it checks has landed.
Use `runWithApp(tester, () => repo...)` (`tracker/testing/test_helpers.dart`):
it starts the call, then pumps until it is done, so the app's transactions
free their workers. `waitForRealIo` and `waitForSession` in
`tracker/testing/session_edit_helpers.dart` wait for a write the UI issued and
are built on it. Seeding before `pumpWidget` can stay in `runAsync`.

This hung PR 28, PR 79 and PR 172. In PR 172 `split_day_rest_test.dart` awaited
a read right after Save. That PR has the shell build every tab in the
background, so more pages read again after a write: it hung every time on 4
cores. Before that change it passed on 4 cores and hung every time on 2.

## Checklist for a new Isar-backed test

- [ ] It is in its own `*_test.dart` file, unless it is widget-only.
- [ ] Its file has a comment pointing to this doc.
- [ ] Shared fixtures live in `tracker/testing/`.
- [ ] Isar IO inside `testWidgets` goes through `tester.runAsync`.
- [ ] Any database call made with the app on screen uses `runWithApp`,
      `waitForRealIo` or `waitForSession`, never a bare awaited one.
- [ ] It passes on Linux under `taskset -c 0-1`, not only locally.
