# State and persistence

Records live in Isar. What is in progress lives in hydrated cubits, as JSON. This page has the rules for changing either; the fields themselves are documented on the classes.

## Change policy

**The app is not in production**, so stored shapes are free to change. Rename, retype or remove what makes the model better, without a migration, and say when a change needs a reinstall. Existing migration code (such as `migrateRepsToIntToDouble` in [`db.dart`](../../tracker/lib/data/services/db.dart)) stays as it is.

**From the first store release on**, changes are additive only. Isar adds new fields by itself, but a rename loses the data and a changed type zeroes it. The same release must update this section and the notice in [`AGENTS.md`](../../AGENTS.md).

## Isar models

There is one database, opened by `main.dart`. Its collections are [`Exercise`](../../tracker/lib/domain/models/exercise.dart), [`Gym`](../../tracker/lib/domain/models/gym.dart), [`WorkoutSession`](../../tracker/lib/domain/models/workout_session.dart) and [`WorkoutSplit`](../../tracker/lib/domain/models/workout_split.dart). Sets, days and rows are embedded in them. Records refer to each other by id, on purpose without `IsarLink`.

After changing an annotation or a field, run `fvm dart run build_runner build` in `tracker/` and commit the `*.g.dart` files; CI fails when they are out of date. The generator only looks at `lib/domain/models/`, so a model anywhere else is silently not generated.

- **A computed getter on a model class is stored as a column.** Put it in an extension, as `PlannedSetX` does.
- **Plain `@enumerated` stores the position.** New values go at the end, the order never changes, and the field cannot be nullable. `@Enumerated(EnumType.name)` stores the name: the order is free, a rename loses data.
- **Muscles are stored by position and named in backups and shared splits**: add at the end, rename none.
- **Weights are kilograms and ratings are RPE**, whatever Settings shows. Convert at the edge of the UI, with [`weight_format.dart`](../../tracker/lib/ui/core/ui/weight_format.dart) and [`effort_format.dart`](../../tracker/lib/ui/core/ui/effort_format.dart).
- **An exercise, gym or split id is never reused.** Isar's auto increment counts again from what is stored after a restart, and old workouts would become the new record's. [`record_ids.dart`](../../tracker/lib/data/repositories/record_ids.dart) assigns these ids: write them through the repositories, and take `freeIds()` when an id is needed before the write. A test or tool that opens the database needs `IdMarkSchema`.
- **A workout names its split day by id, not by position**, so days can be reordered and removed. The split keeps the highest day id it ever gave and hands none out twice.
- **A write that touches several collections is one transaction** (`TrackerRepository.putEverything`), so a restore or an import lands whole or not at all.

New built-in exercises go straight into `seedExercises()`. From production on, they go in a new batch with `_libraryVersion` raised, so existing libraries get them once.

## Hydrated cubits

`WorkoutCubit`, `SettingsCubit` and `SplitDraftsCubit` are app-wide and saved after every change. Each payload carries a version, `v`:

- Reading never throws. An unknown version, a missing key or a value of the wrong type falls back to a safe default. Never loosen a cast to make a payload parse.
- Until production, a new shape needs no parser for the old one, as long as old JSON lands on safe defaults. From then on, each version keeps its own parser.
- A setting that is removed leaves its key behind in saved payloads. It is ignored, never reused for something else.
- What must not come back after a restart (a save error, an undo) is left out of `toJson`, with a comment.

- Hive cuts its file at the first damaged record, and the running workout with it when settings happened to come first. [`saved_state.dart`](../../tracker/lib/data/services/saved_state.dart) keeps every record that still reads, and copies the damaged file aside before it writes.

Training blocks live in the settings payload, not in Isar.

## Reading settings

Read a display setting (unit, effort scale, number entry and so on) while building with `settingsOf(context, DisplaySetting.unit)`, or through the helpers built on it. The page then rebuilds when that setting changes, and only then. `SettingsCubit.maybeOf(context)?.state` does not listen: use it in callbacks only.

## Reading sessions

Screens read sessions through the current training block (`blockSessions` in [`training_block_scope.dart`](../../tracker/lib/ui/core/ui/training_block_scope.dart)). The filter is part of the Isar query, never applied to a list that was already loaded. What reads everything, and why, is in [training blocks](./07_training-blocks.md#what-ignores-the-block).

## Keeping pages fresh

Tabs and their pages stay mounted, so a page that reads once goes stale. Every page that keeps what it read uses [`DataRefresh`](../../tracker/lib/ui/core/ui/data_refresh.dart) or watchers of its own. `DataRefresh` reads again at once while its tab is shown, or when the tab is next shown. A page that reads through the training block also reloads when the block's start moves.

A new day is not a data change. A page that words something relative to today ("yesterday", a streak, the calendar's ring) mixes in [`NewDay`](../../tracker/lib/ui/core/ui/new_day.dart). Days and months are counted on the calendar, never as elapsed time, with [`calendar_dates.dart`](../../tracker/lib/domain/services/calendar_dates.dart): a clock change makes a day 23 or 25 hours long.

When you add a write, look for every page that shows the data. When you add a page, name every change that makes it wrong.

## Test mode

Test mode (a switch at the foot of Settings in dev builds, five taps on the footer in production builds) runs the app on fourteen months of sample data in a throwaway database, with cubits that save to memory. The real data is closed off and untouched: a launch in test mode does not even open the real database. Preferences (theme, units, number entry) carry over, training blocks do not, since a real one would hide the sample history. The same day always gives the same data, and it starts over on every launch. A feature that stores something new adds it to [`sample_data.dart`](../../tracker/lib/data/services/sample_data.dart), or nobody will see it there.
