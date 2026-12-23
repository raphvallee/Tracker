# Isar schema reference

**The schema is not frozen.** The app has no users in production yet, so
fields may be renamed, retyped or removed when that makes the model better.
There is no migration: a development database from before such a change loses
the fields concerned, or has to be cleared (test mode always starts from fresh
data). **At the v1.0 release this stops**: from then on changes are additive
only, because Isar auto-migrates added fields but renames lose data and
deletions discard it. After changing any `@collection`/`@embedded`/`@enumerated` annotation, run
`cd tracker && dart run build_runner build` and commit the regenerated
`*.g.dart` files (CI verifies both).

The database is a single Isar instance (`tracker/lib/data/services/db.dart`),
opened only by `main.dart`. Current schema (recreate this page whenever the
schema changes):

## Collections

### `Exercise` (`tracker/lib/domain/models/exercise.dart`)

| Field | Type | Notes |
| --- | --- | --- |
| `id` | `Id` (autoIncrement) | |
| `title` | `String` | |
| `description` | `String?` | |
| `primaryMuscle` | `List<Muscle>` `@enumerated` | |
| `secondaryMuscle` | `List<Muscle>?` `@enumerated` | |
| `equipment` | `List<Equipment>` `@enumerated` | |
| `movementPatterns` | `List<MovementPattern>` `@Enumerated(EnumType.name)` | every movement the exercise fits; the seeds have one each, empty fits none |
| `timed` | `bool` | held for a time (a plank): its sets' `reps` are seconds and their weight is optional (0 without one); false by default, Plank seeded true |

### `Gym` (`tracker/lib/domain/models/gym.dart`)

| Field | Type | Notes |
| --- | --- | --- |
| `id` | `Id` (autoIncrement) | |
| `name` | `String` | |
| `description` | `String?` | |
| `isPrimary` | `bool` | primary gym = baseline, multiplier 1.0 |
| `order` | `int` | |
| `perExerciseMultipliers` | `List<GymExerciseMultiplier>` | embedded rows, one per machine or cable exercise (estimated or set by hand) |
| `machineSetups` | `List<GymMachineSetup>` | embedded rows: how each machine is set up at this gym |
| `unavailableExercises` | `List<int>` | ids of the exercises this gym does not have (empty by default; older gyms read empty). Any exercise, not only machines; an exercise not listed is not known to be missing |

### `WorkoutSession` (`tracker/lib/domain/models/workout_session.dart`)

| Field | Type | Notes |
| --- | --- | --- |
| `id` | `Id` (autoIncrement) | |
| `title` | `String` | |
| `startTime` | `DateTime` | |
| `endTime` | `DateTime?` | |
| `gymId` | `int?` | foreign key by id, intentionally no `IsarLink` |
| `sets` | `List<WorkoutSet>` | embedded |
| `splitId` | `int?` | split the session was started from (null for empty workouts and older sessions) |
| `splitDayIndex` | `int?` | that day's position in the split; with `splitId` it drives the Up next rotation |

### `WorkoutSplit` (`tracker/lib/domain/models/workout_split.dart`)

| Field | Type | Notes |
| --- | --- | --- |
| `id` | `Id` (autoIncrement) | |
| `title` | `String` | |
| `description` | `String` | |
| `splitDays` | `List<WorkoutSplitDay>` | embedded |
| `order` | `int` | |

## Embedded types

| Type | Fields |
| --- | --- |
| `WorkoutSet` | `exerciseId int`, `weight double`, `reps double` (seconds held for a timed exercise), `type SetType @enumerated`, `order int`, `rpe double?` (effort as RPE 0-10, null = not rated; RIR is shown as 10 - RPE), `loggedAt DateTime?` (when it was logged; null for older sets and ones added in Edit workout), `restBeforeSeconds int?` (seconds from logging the set before it, of any exercise, to logging this one, so doing the set is included; for a timed exercise to the start of its hold; null for the first set), `note String?` (what was written about the set), `noteNextTime bool` (show it once more on this set the next time the exercise is done) |
| `WorkoutSplitDay` | `title String`, `description String`, `exercises List<ExerciseItem>`, `order int` |
| `ExerciseItem` | `exerciseId int?` (null for a movement row), `pattern MovementPattern? @Enumerated(EnumType.name)` (the movement to choose an exercise for; null for a fixed exercise: a row has exactly one of the two), `order int`, `sets List<PlannedSet>`, `restSeconds int?` (the exercise's own rest in seconds for the rest timer; null or 0 follows the default), `supersetWithNext bool` (done as a superset with the row below it, without rest in between; a superset is a run of such rows and rests as its first one plans; false by default, and on a day's last row) |
| `PlannedSet` | `order int`, `minReps int` (fixed reps), `maxReps int?` (null = fixed, non-null = range `minReps..maxReps`), `isWarmup bool` (planned warm-up; older sets read false), `instructions String?` (how to do the set, at most 300 characters; null without any) |
| `GymExerciseMultiplier` | `exerciseId int`, `multiplier double` (the factor in use), `manual bool` (set by hand: estimates never overwrite `multiplier`; older rows read false), `estimate double?` (latest estimate; older rows read null and count `multiplier` as the estimate), `samples int` (workouts the estimate came from), `spread double` (how far they typically sit from it) |
| `GymMachineSetup` | `exerciseId int`, `note String` ("Seat 4, back pad 2") |

## Enums

- `Muscle` (19 values, stored by position and named in backups: add at the end, rename none; `chest` is the mid chest, beside `upperChest`) / `MuscleGroup` (abdominals, arms, shoulders, back, legs, chest) - pure Dart mapping (`muscle.dart`), not stored directly
- `MovementPattern` - 25 movements from `chestPress` to `coreStability`, each with a label and a `MuscleGroup` (`movement_pattern.dart`); stored by name, so it can be reordered but not renamed
- `Equipment` - dumbbell, barbell, machine, bodyweight, cable
- `SetType` - warmup, working

Plain `@enumerated` fields store the value's position: they must stay
non-nullable (Isar 3.1 generator requirement), and new values go at the end
only, never reordered. `@Enumerated(EnumType.name)` fields store the name and
may be nullable; their values can be reordered but a rename loses what was
saved. Models must not carry computed getters (the generator rejects them).

## Indexes

None declared today beyond the implicit `id` primary keys. Phase 4 of
PRODUCTION_READINESS.md plans indexes for queried/watched fields (session
dates, `exerciseId`, gym id) once query paths are audited.

## Not in Isar (hydration JSON)

`WorkoutState`, `SettingsState` and `SplitDraftsState` (unsaved split edits) (HydratedBloc) serialize to JSON, not Isar.
Those payloads carry a `'v'` schema version; unknown versions fall back to
safe defaults instead of crashing (see the cubits in `lib/ui/*/view_models/`).
`WorkoutSplitTemplate`, `MovementSplitTemplate` and their lists are pure Dart
seed constants, never persisted.
