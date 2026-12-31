# Running a workout

The Workout tab starts and runs workouts, nothing else. Planning is the Splits tab's, the past is History's.

[`WorkoutCubit`](../../tracker/lib/ui/workout/view_models/workout_cubit.dart) owns the running workout and saves it after every change, so it survives a restart. The pages draw it and keep nothing the cubit should know.

## One next step

Every workout screen docks its one next step at the bottom (Start, Continue, Log, Next, Finish workout), so it is always in the same place. A feature may put something beside it, like the rest clock, but never a second button of equal weight.

## Logging

- **Only Log logs.** That is the dock's button or the keypad's. Leaving a field, tapping another row or closing the keypad never logs a set. What was typed waits in its row, also after leaving the page or a restart (`setTyped`).
- **A logged set is edited in place.** Leaving its row saves the edit.
- **A deleted set can be taken back** from a strip over the dock, for as long as its page is open. Leaving a logged set's row with a field blanked takes the set back out, so a skipped set stays not completed rather than completed over an error.
- **Logging keeps the flow going.** The keypad stays up and moves to the next set that is due.
- Unlikely values (a negative or very heavy weight, very many reps) ask first. The answer that means "change it" goes back to that field.

## The plan is the workout's own copy

Starting a day copies it. Adding or deleting a set, swapping an exercise, taking a superset apart or choosing an exercise for a movement change this workout only, never the split. So every count reads the workout's plan (`setPlannedSets`), never the split's.

- **Open rows.** A movement with no exercise yet has a negative stand-in `exerciseId`, unique in the plan. Every read of a plan's ids must expect one, and it never reaches the saved session.
- **Swapping and choosing stop at the first logged set** of that exercise. An exercise can be in a workout once.
- **"Not at this gym" belongs to the gym**, not to the split or the workout. The gym remembers it, and the split stays as it is.
- When rows are added, moved or switched to a warm-up, `PlanExercise.lastOrder` keeps which of last time's sets each row stands beside. Comparing by row number instead would hold a set against the wrong one.

## What a row suggests

A pending row shows last time's values in grey, or the plan's target. Last time means last time in the current training block, else the block's carry-over ([training blocks](./07_training-blocks.md)), converted when it was done on another machine ([gym factors](./06_gym-factors.md)). A machine that is not measured at both gyms suggests nothing: no number is better than a wrong one. Neither does another [variant](./06_gym-factors.md#variants), whose last time is not this one's.

Once a working set is logged at another weight than last time's, the rows after it continue from there. The rules are in [`set_prefill.dart`](../../tracker/lib/domain/services/set_prefill.dart).

## Warm-ups

Set counts and progress are working sets; where warm-ups are shown they are named beside them. An exercise is done once its planned working sets are logged, on every screen: unless it plans only warm-ups, a warm-up still open does not keep it open, though its row can still be logged.

## Supersets

A superset is not an object. It is a run of rows next to each other, each linked to the next by `supersetWithNext`. Every edit of a plan, in a split or in a workout, goes through the `SupersetRows` helpers in [`superset.dart`](../../tracker/lib/domain/models/superset.dart), which keep the other supersets whole. Moving or removing rows by hand breaks them.

- Sets are done warm-ups first, then round after round. Rest starts only when a round is done, the warm-ups' round too, and lasts as long as the superset's **first** exercise plans.
- All its exercises share one page, as a list or as tabs. Both layouts are the same rows, so a change to one must be checked in the other.

## Timed exercises

A plank's sets are held, not counted: `reps` holds the seconds. Everything that adds up or compares weight times reps across exercises must leave them out (`withoutTimedSets`).

The clock of a hold is part of the saved workout, so leaving the page or restarting the app never stops it. Stopping a hold does not log it. The person sees the time first, then logs it or does it again.

A number means seconds or reps only by its exercise's flag, so an exercise with logged sets cannot switch. One without can, and its planned sets (splits, drafts, the running plan) then take the default target of the new kind instead of being reread. A swap across kinds does the same in the workout, and keeps the sets of the other kind, which come back with it while their number is unchanged.

## Rest

The rest clock counts from the last logged set (`lastSetAt`), so deleting that set ends the rest, and undoing that brings it back. Its two alarms (rest over, hold at its target) sit around `WorkoutPage`, which lives as long as the app does, so they work on any screen. A rest that ran out while the app slept does not buzz late.

A locked phone does not run the app, so there the system says that the rest is over, with a notification made on the phone ([`RestAlarm`](../../tracker/lib/ui/workout/widgets/rest_time.dart), [`rest_alerts.dart`](../../tracker/lib/data/services/rest_alerts.dart)):

- **The system holds one only while the app is out of sight.** It is set as the app goes, and taken back as it returns or starts. So nothing done in the app can leave a stale one behind, logging a set costs no call to the system, and there is never one on top of the buzz.
- **It says only that the rest is over.** Others can read a lock screen: no exercise, weight or workout.
- **The phone keeps the setting.** The app has one kind of notification, so the phone's own switch for the app is the switch for it. The Rest page shows it and leads there. A setting of our own could say On while nothing comes.
- **It asks once, as the first timed rest begins**, over a set that is logged already. Refused, everything works as before.
- **Android gets no exact-alarm permission.** Android 14 gives it to no new app by itself, and Google Play keeps the other one for clocks and calendars. How it is on time without is in [`RestAlerts.kt`](../../tracker/android/app/src/main/kotlin/me/raph/tracker/RestAlerts.kt). It is not with Battery Saver on, after a few rests in an hour with the app out of sight.
- **Windows, macOS and Linux have none.**

## PRs

The rules are in [`personal_best.dart`](../../tracker/lib/domain/services/personal_best.dart), and every screen uses them:

- Strictly more weight than every working set before it, or a longer hold. More reps at the same weight is no PR, and neither is a first time.
- Training blocks do not matter: a PR is over the whole history.
- One set of a workout holds the PR. A heavier one logged later takes it over.
- A PR stays one after a later workout beats it.
- A set on another machine counts converted, or not at all when it is not measured. A set has to beat the best of its own machine. Each variant has its own PRs.

## Finishing

- With nothing logged there is nothing to decide: the workout ends at once, and the start screen offers Undo.
- With anything logged a sheet always asks. Discarding is not on it, only in the overview's menu, and it asks nothing there: the workout can be brought back (below), so the tap is the decision.
- What is logged or corrected while the save runs is saved with it: the workout only goes once the saved copy matches.
- If saving fails, the workout stays the running one and says so. The gym factors are worked out again after the save, and a failure there never undoes it.
- A saved or discarded workout can be brought back from History. Restoring runs the workout before its copy leaves History, so it is never in neither, and saving writes over that copy, so it is never there twice.
- A finished workout that is restored keeps its end time, unless a set is logged after the restore: then it ends when it is saved. Otherwise bringing Monday's workout back on Thursday, to fix it, would store a three-day length. A set Undo puts back was logged before, so it does not count. The clocks and the finish sheet show the length that will be saved.
