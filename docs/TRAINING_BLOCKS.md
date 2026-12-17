# Training blocks - feature spec

Repo: D:\t3-worktrees\Tracker\t3-78112c66-051aaef183575dac (Flutter app in `tracker/`). Read the repo's `CLAUDE.md` first: architecture, layer rules, hydrated versioning, Isar-test rules (`docs/TESTING_ISAR_CI.md`), motion (`docs/MOTION.md`), widget imports (`package:material_ui`, never `flutter/material.dart`).

## Problem

A user who stopped training (injury, illness, long break) comes back much weaker. Today every recommendation (prefilled weights, "last time", gym conversions), every graph (1RM PRs, trends) and every list (feed, library, history) compares them with their old self. They need to start a new **training block**: from then on, everything the app shows is from the current block only.

## Model

- A training block is only a **start time** (plus an optional name and an optional carry-over percent). Nothing is ever deleted or moved: a block is a filter over sessions, `session.startTime >= block.start`.
- Blocks live in `SettingsState` (hydrated, so backups and test mode carry them; the Isar schema is untouched).
- No block at all = everything is in view (today's behaviour). The current block is the latest block whose start is not in the future.
- Starting a new block is reversible: "Undo new block" removes the latest block, so the previous block (or everything) is back in view.
- A block can be backdated (the user came back two weeks ago and only now resets), never before the previous block's start, never in the future, never while a workout is running.

## What follows the block (everything shown to the user)

- Analytics: every graph and range; "All" means since the block start; 1RM PRs and records restart in the block. The saved graphs (Feed and graph page) also show every workout: This block leads by default, with the best ever (the average for volume) beside it; Overall leads with that, with the block shaded. The choice (`GraphScope`) is kept in the settings.
- Feed: recent workouts and the analytics section.
- Workout tab: prefilled ghost values, "last time" lines, the top set on the start view, set comparisons ("2.5 kg more than last time"), the split rotation (Up next and "last done": a new block starts the split at its first day), the overview's waiting rows.
- History's set editor previous performance.
- Exercises tab: Recently trained, top sets, last-trained dates; exercise detail charts and stats.
- History: the list and calendar show the current block. At the end of the list a block divider ("Training block started Mon 3 Nov") and a row "Show 212 earlier workouts" that reveals them (in place, still under month headings). History keeps everything; nothing is hidden for good.
- Splits tab: last-used ordering and visit info from the block.

## What deliberately ignores the block

- Gym machine factors (`refreshGymFactors`, `GymsPage`, `AcrossGyms` factor estimation): a machine's ratio between two gyms does not change with the lifter's strength, so they keep learning from all history.
- Backup / export / CSV / restore: all data.
- `countLoggingSessions` (exercise deletion safety): all data.

## Carry-over (the clever part for comebacks)

When starting a block the user picks where weights start:
- **Start fresh** in the starting weights dropdown (selected by default): exercises without a set in the block have no ghost values (as for a brand-new exercise).
- **60%, 70%, 80%, or a custom percentage from 10 to 100** in the starting weights dropdown: an exercise not yet done in the block prefills from its last performance *before* the block, every weight times the percent, rounded with `roundToLoad` (2.5 kg / 5 lb), reps unchanged. It is labelled where "last time" is shown: "From your last block at 80%" instead of a date. Once the exercise is logged in the block, real block data takes over. Stored as `carryOverPercent` (int, null = start fresh) on the block.

## Suggesting a new block

When a workout is about to start (a split day or an empty one), the latest session is 42 days or more before now and that gap is not already inside the current block's start (i.e. current block started before the latest session or there is none), a `ConfirmSheet` asks first: "8 weeks since your last workout", with Start new block (from today, no name, starting fresh; a name, an earlier date or carried-over weights are picked in Settings) and Keep my current progress. Both then start the workout that was tapped, on the day that was picked. Keeping stores `blockPromptDismissedAt`; the question does not come back for the same gap. Closing the sheet without an answer starts nothing, and the next start asks again. Nothing is shown on the Workout tab itself.

## Settings

Settings hub tile "Training block", at the top: "Week 6" over the block's name, or that there is no block yet. Its page is a timeline, newest first, with Start a new block docked under it:
- Current block: name (or "Current block"), started date, week N, workouts in it; Rename (EditSheet).
- Start a new block (a docked button in ink, not blue: blue is reserved for live workouts) -> `showNewBlockSheet` (EditSheet): start date (today, can pick an earlier date via date picker, bounded), optional name, starting weights dropdown (Start fresh by default, 60%, 70%, 80%, or a custom percentage from 10 to 100), one-line explanation "Graphs, records and suggested weights start over. Nothing is deleted.". Refused with a message while a workout runs.
- Undo new block (only when a block exists), behind `showConfirmSheet`: "You go back to your previous block. Your graphs and suggestions include those workouts again."
- Earlier blocks below the current one on the timeline (start to end dates, workout count), read-only.

## Code plan

Foundation (domain + data + settings):
- `lib/domain/models/training_block.dart`: `TrainingBlock { DateTime start; String? name; int? carryOverPercent }`, `toJson`/`fromJson` (tolerant, returns null on bad input), `==`/`hashCode`, `withName`. `currentBlockOf(List<TrainingBlock> blocks, DateTime now)`; `blockStartOf(...)`. Blocks kept sorted by start.
- `lib/domain/services/training_blocks.dart` (pure): `carriedOver(PreviousPerformance before, int percent)` -> scaled `PreviousPerformance` with `carryOverPercent` set; `suggestsNewBlock({DateTime? lastWorkout, DateTime? blockStart, DateTime? dismissedAt, DateTime now})` (gap >= 42 days); `weeksIntoBlock`; `canStartBlockAt`.
- `PreviousPerformance` gains `final int? carryOverPercent` (null = real data).
- `SettingsState` v7: `trainingBlocks` (List<TrainingBlock>, default empty), `blockPromptDismissedAt` (DateTime?); `currentBlock` / `blockStart` getters (using a passed `now`, or DateTime.now()). `_fromV7`; update the version comment. `SettingsCubit`: `startTrainingBlock({required DateTime start, String? name, int? carryOverPercent})`, `renameTrainingBlock(String? name)`, `undoTrainingBlock()`, `dismissBlockPrompt()`. `restore` must carry them.
- `WorkoutSessionRepository.since(DateTime? start)`: a scoped copy whose read queries only see sessions with `startTime >= start` (null = all): `getAll`, `getRecent`, `watchRecent`, `getForDate`, `getBetween`, `getSplitVisits`, `getPreviousPerformance(s)`, `watchAll`, `getAllSync`, `getStartTimesSync`, `getTimelineSync`, `getOnLocalDaySync`. Writes, `getById(s)`, `watchChanges`, `countLoggingSessions` unchanged. Plus `getPreviousPerformanceBefore(int exerciseId, DateTime before)`. Filter in the Isar query (`startTimeGreaterThan(start, include: true)`), never in Dart after loading.
- `lib/ui/core/ui/training_block_scope.dart`: `blockStartOf(BuildContext)` (reads `SettingsCubit` if provided, else null) and `BuildContext.blockSessions(TrackerRepository)` convenience, so screens write `repo.sessions.since(blockStartOf(context))`. Screens that cache reads must reload when the block start changes (a `BlocListener<SettingsCubit, SettingsState>` with `listenWhen` on `blockStart`).
- Tests: `test/domain/training_block_test.dart`, settings v6 -> v7 hydration + cubit tests, one Isar test file for `since` (own file).

Then three parallel slices (files disjoint): (B) read screens: analytics, feed, exercises, history, splits; (C) workout tab: prefill, carry-over, start view, rotation, block prompt, session edit page; (D) settings page + sheet + hub row.
