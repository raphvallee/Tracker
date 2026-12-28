# Glossary

The words the code and the UI share. How things behave is in the other pages; this one only says what a word means.

## Training

| Term | Meaning |
| --- | --- |
| Exercise | Something you do sets of: Bench Press, Plank. Built in or made by the person. |
| Timed exercise | An exercise held for a time, such as a plank. Its sets store seconds in `reps`, and their weight is optional. |
| Movement | What an exercise does, whichever exercise does it: Chest press, Squat, Hip hinge. `MovementPattern` in code. |
| Set | One weight and rep count (or time) that was logged. Either a working set or a warm-up. |
| Rating | How hard a set was. Shown as RPE or RIR, always stored as RPE (RIR is 10 minus RPE). |
| Effective reps | A set's reps plus the reps it had left in reserve, at most 4. |
| Estimated 1RM | The most you could lift once, worked out from a set. See [one-rep max](./08_one-rep-max.md). |
| PR | A working set heavier than every one before it (or a longer hold). A first time is no PR. |
| Block PR | A set that beats the current training block, but not everything before it. |

## Planning

| Term | Meaning |
| --- | --- |
| Split | A training plan: named days, repeated in order. |
| Day | One workout of a split: rows, in the order they are done. |
| Row | An exercise or a movement in a day, with its planned sets and its rest. |
| Movement row | A row that names a movement. Its exercise is chosen at each workout. |
| Superset | Rows next to each other, done in turns without rest in between. |
| Target | What a planned set asks for: reps, a rep range or seconds. |
| Current split | The one the Workout tab trains from. |
| Up next | The day after the last one trained in the current split. |
| Draft | An edited copy that is not saved yet, of a split or of a past workout. Always drawn in amber. |

## Doing a workout

| Term | Meaning |
| --- | --- |
| Session | A finished workout as stored (`WorkoutSession`). The running one is a `WorkoutState`, not a session. The UI says workout for both. |
| Plan (of a workout) | The running workout's own copy of the day. Changing it never changes the split. |
| Open row | A movement row of the running workout with no exercise chosen yet. |
| Swap | Doing another exercise in a row's place, for this workout only. |
| Free workout | A workout started without a plan. |
| Ghost | The grey values in a row that is not logged yet, from last time or from the target. |
| Hold | A set of a timed exercise while its clock runs, or while it waits to be logged. |
| Rest clock | What runs after a set: a stopwatch counting up, or a timer counting down. |
| Round | One set of every exercise of a superset. |
| Dock | The bar at the bottom of a workout screen that holds the one next step. |

## Over time and across gyms

| Term | Meaning |
| --- | --- |
| Training block | A point in time from which everything shown starts over. A filter, nothing is deleted. |
| Carry-over | The percentage of the last block's weights a new block starts from. |
| Home gym | The gym weights are measured against. The code says primary (`Gym.isPrimary`). |
| Machine | One of the machines an exercise is done on, named by the person. Without a name, a gym counts as having one. |
| Variant | Machines of one exercise that feel like the same movement, as the person sees it. Weights never compare across two. |
| Baseline | The machine an exercise's others are measured against: the one of their variant used most at the home gym. |
| Factor | Baseline kilograms per kilogram on one other machine. |
| Measured | A machine is measured once logged workouts on it and on the baseline give it a factor. Nothing else measures it. |

## The app

| Term | Meaning |
| --- | --- |
| Test mode | Runs the app on a throwaway database full of sample data. Hidden in production builds until five taps on the Settings footer. |
| Hydrated state | A cubit's state saved on the device and read back at launch. |
| Sweep | The test that renders every page to a PNG. |
