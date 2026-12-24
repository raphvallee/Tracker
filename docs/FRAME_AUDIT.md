# Frame audit, 23 December 2026

Every page and animation of the app, measured against 6 ms a frame. Data only: nothing was fixed. It replaces the audit of 22 December, measured before pull requests #162 to #170.

- **Setup:** profile build of `e830be7` (#170), Pixel 10 Pro emulator (Android 17, 60 Hz, 1280x2856), test mode's sample data (14 months), light theme. Times are in milliseconds.
- **Verdict** is about the UI thread. Slower: the worst frame is over 6 ms in a typical run (66). Sometimes: over 6 ms in at least one run, not in a typical one (33). Faster: never over 6 ms (350).
- **Runs:** 5 of this build, 3 of the old one (`b753835`, what the first audit measured), in turns with the same test. Fewer for tabs and "show earlier workouts" (2 or 3, and 1 or 2 of the old build, so no comparison, "-"), more for the launch (18 and 12). The control, a box sliding on an empty page, had one frame over 6 ms (6.3 ms) in 55 runs of this build, and none in 33 of the old one.
- **Against old build:** Slower or Faster only when every run of one build is beyond every run of the other and the typical worst frames differ by more than 1 ms. With 5 runs against 3, chance alone gives up to about 7 rows each way, so a small difference on one row is weak evidence. New: the old build has no such page or animation.
- **Why retested:** the pull requests that changed the code behind the row; Test fixed when the first audit did not act like the real app (letters skipped the keyboard's path, hidden tabs were not built yet, workouts did not start from the split's real plan, the restore strip was never on screen, first opens were measured once); Not touched when neither applies.
- **Raster thread:** 3 runs of this build, the wait for the screen taken out. Not a verdict: it is noisy (the control's worst frame went from 2.1 to 20.1 ms with nothing changed), and GPU time is not visible at all.
- **Do not compare with the numbers of 22 December.** Windows runs the emulator on the slow or the fast cores of the PC as it likes, which alone changes a frame several times over. Here it was pinned to the fast cores. Expect a phone to be slower.
- **Not measured:** a cold start of the app process, the iOS back swipe, the QR scan camera, system share and file pickers, reduced motion, the dark theme beyond switching to it.
- **Gone since the first audit:** the List and Open tiles layouts of the Exercises tab, its settings page, the All exercises page and the Split view.

## Measuring a change

The next step is to bring each worst frame in a typical run to 4 ms, a page at a time. 4 ms is a target, not a gate: a row that cannot get there without changing how the page looks or behaves is reported, not worked around.

```bash
# Every action of these areas, this checkout (uncommitted changes included) against origin/main
pwsh ./compare-frame-times.ps1 -Areas 'splits','day editor'
# What takes the time in one action's heaviest frames
pwsh ./compare-frame-times.ps1 -Areas exercises -Trace 'to the Equipment view'
```

The script builds both sides, launches them in turns three times each, and lists what is slower, faster and over 4 ms, with a table in `tracker/build/frame_times/table.md`. The Area column below holds the names `-Areas` takes. Only one instance runs at a time on a PC, others wait. Do not build or run tests meanwhile. After each launch the script reads the control and stops with exit code 1 when it is over 3 ms: the PC was busy, or something shows or records the emulator's screen. T3 Code's Device panel does, and took the control from 2 to 5 ms; measure on another emulator then, with `-Device`.

The copies it builds, `tracker/build/frame_times/base` and `new`, can hold paths too long for `dart format`, which then stops the commit hook: delete both before committing.

While working on a change, measure only the areas it touches, with `-Rounds 1`. Use the default three rounds on a single area whose result is close. When the Flutter on the PATH is not the version in `tracker/pubspec.yaml`, pass the right one with `-Flutter`.

The test is `tracker/benchmark/frame_audit_device_test.dart`. When a change adds a page or an animation, or renames what the test taps, update it in the same pull request. Run it through the script: a bare `flutter drive` uninstalls the app when it ends, with the data of a Tracker you use on that device.

## Since this audit

The shared code, Settings and the Feed were made faster after the table below was measured. These 47 rows changed; the others stayed the same. Worst UI frame in a typical run, in milliseconds, both builds side by side. That emulator was faster than the one of the table (control 1.2 to 1.4 against 2.1), so compare Before with After, not with the table.

| Area | Page or animation | Before | After |
|---|---|---|---|
| shell | first open of the Exercises tab | 7.6 | 2.5 |
| day editor | Split day editor: name focused, keyboard up | 7.3 | 2.7 |
| settings | Settings: theme to Dark | 11.3 | 7.4 |
| day editor | Split day editor: keyboard down | 5.2 | 1.3 |
| edit workout | Edit workout, name sheet: open | 5.7 | 2.2 |
| exercise page | Set note sheet: keyboard down | 5.0 | 1.7 |
| shell | first open of the Splits tab | 5.7 | 2.5 |
| settings | Logging sets: number entry to Phone, the preview crossfades | 5.1 | 2.1 |
| settings | Logging sets: a switch (2) | 4.5 | 1.6 |
| settings | Logging sets: a switch (1) | 4.6 | 1.7 |
| settings | Settings: theme to Light | 9.3 | 6.5 |
| number entry | Phone keyboard: comes in with its bar | 5.9 | 3.1 |
| settings | Logging sets: number entry to Steppers, the preview crossfades | 5.0 | 2.3 |
| settings | Logging sets: number entry to Ruler, the preview crossfades | 5.3 | 2.6 |
| settings | Settings: weight unit to lb | 4.9 | 2.3 |
| number entry | Phone keyboard: leaves | 4.6 | 2.0 |
| feed | Graph page (1RM PR): range to 1Y | 4.5 | 2.0 |
| settings | Logging sets: supersets to Tabs | 3.9 | 1.4 |
| settings | Rest settings: to Timer, the default rest grows in | 4.4 | 2.0 |
| feed | Graph page (volume): range to 1Y | 4.5 | 2.3 |
| settings | Logging sets: supersets to List | 3.6 | 1.4 |
| splits | Split QR page: open | 15.6 | 13.4 |
| feed | Graph page: range to 1Y | 4.5 | 2.4 |
| settings | Rest settings: to Stopwatch, it leaves | 3.6 | 1.5 |
| edit workout | Edit workout note sheet: open | 6.1 | 4.0 |
| feed | Graph page: range to 1M | 4.6 | 2.5 |
| feed | Graph page: range to All | 4.1 | 2.0 |
| feed | Graph page (volume): range to 3M | 4.1 | 2.1 |
| feed | Graph page (1RM PR): range to 3M | 4.0 | 2.1 |
| shell | first open of the Workout tab | 3.9 | 2.0 |
| shell | tab glow dragged across the bar and let go | 3.3 | 1.4 |
| feed | Graph page (1RM PR): range to All | 4.1 | 2.2 |
| splits | Split renamed in place: the field, keyboard up | 3.7 | 2.0 |
| feed | Graph page: range to 3M | 3.9 | 2.2 |
| feed | Graph page (volume): range to All | 3.9 | 2.2 |
| splits | Split renamed in place: Done | 3.0 | 1.4 |
| shell | switch to the Feed tab | 2.7 | 1.3 |
| shell | switch to the Exercises tab | 2.5 | 1.1 |
| hold | Hold: the clock fills the screen | 3.3 | 1.9 |
| feed | Feed graphs: range to All | 4.0 | 2.7 |
| shell | first open of the Feed tab | 2.8 | 1.5 |
| exercises | New exercise page: open | 6.1 | 4.8 |
| feed | Feed graphs: range to 1M | 4.0 | 2.8 |
| shell | switch to the History tab | 2.5 | 1.3 |
| shell | first open of the History tab | 3.7 | 2.6 |
| feed | Feed graphs: range to 3M | 3.2 | 2.1 |
| shell | switch to the Workout tab | 2.5 | 1.4 |

### Workout tab

The Workout tab came next. Worst UI frame in a typical repeat, in milliseconds, against `f08f9c7` (#172), two launches of each build (five for number entry). The PC was busier than for the table above, with single frames of up to 7 ms even in the control, in both builds: a difference under 2 ms says little here. These 22 rows changed. In all but the two "Log, it stays up" rows, where one slow repeat overlaps, every repeat of the new build is faster than every one of the old:

| Area | Page or animation | Before | After |
|---|---|---|---|
| superset | Superset: Do separately today, one exercise is left on the page | 28.0 | 6.2 |
| superset | Superset page (tabs): open | 13.7 | 5.9 |
| superset | Superset page (list): open | 12.3 | 5.5 |
| exercise page | Exercise page: open | 10.8 | 4.9 |
| swap | Movement: Use, the exercise slides in | 9.7 | 4.2 |
| swap | Swapped: its page slides in | 9.0 | 3.6 |
| superset | Superset (list): Log on the keypad, it moves to the other exercise | 11.9 | 6.7 |
| superset | Superset (list): a set logged, on to the other exercise | 9.3 | 4.3 |
| exercise page | Exercise page: Next slides in the next exercise | 9.7 | 4.9 |
| exercise page | Exercise page: a set swiped away | 6.8 | 2.3 |
| exercise page | Exercise page: Add set | 8.2 | 3.8 |
| superset | Superset (list): Add a round | 9.3 | 5.2 |
| superset | Superset (list): the round done, the rest clock comes in | 8.9 | 4.8 |
| exercise page | Exercise page: the last set logged, the dock turns to Next | 7.9 | 3.9 |
| overview | Exercise picked: its page opens | 11.7 | 8.2 |
| records | PR: a heavier one logged from the dock, one row drains as the other fills | 10.2 | 6.7 |
| exercise page | Exercise page: log a set from the dock, the next opens | 8.8 | 5.9 |
| exercise page | Exercise page: switch a set to a warm-up | 6.8 | 4.0 |
| exercise page | Exercise page: switch it back | 6.5 | 3.8 |
| hold | Hold: Start hold, the clock grows over the row | 5.5 | 4.2 |
| number entry | Keypad with steppers: Log, it stays up and moves to the next set | 11.9 | 8.8 |
| number entry | Keypad with ruler: Log, it stays up and moves to the next set | 9.9 | 7.8 |

16 of them are still over 4 ms, and so are these, which did not change beyond the noise. Edit workout, which shares the keypad, was measured too and did not change either:

| Area | Page or animation | Before | After |
|---|---|---|---|
| records | PR: logged on the keypad, its row fills | 11.6 | 8.6 |
| number entry | Phone keyboard: comes in with its bar | 6.5 | 7.8 |
| superset | Superset (tabs): the round done, back to the first tab | 7.9 | 7.4 |
| hold | Hold: Log | 6.5 | 6.2 |
| exercise page | Rest timer: a set logged, the timer comes in | 8.3 | 6.0 |
| number entry | Phone keyboard: leaves | 4.0 | 5.8 |
| hold | Hold: Add weight, the keypad comes in | 5.2 | 5.7 |
| superset | Superset (tabs): a set logged, the tabs slide over | 9.0 | 5.5 |
| hold | Hold: Stop | 6.0 | 5.5 |
| exercise page | Exercise page: another set opens, the first folds | 5.9 | 5.5 |
| exercise page | Exercise menu: close | 4.8 | 5.5 |
| swap | Machine setup sheet: open, keyboard up | 6.1 | 5.4 |
| superset | Superset (tabs): the switch dragged back | 4.7 | 5.3 |
| overview | Exercise picker: search focused, keyboard up | 5.8 | 5.2 |
| superset | Superset menu: close | 5.2 | 5.2 |
| number entry | Keypad with ruler: the ruler flung | 4.5 | 5.1 |
| superset | Superset (tabs): the other exercise tapped | 5.2 | 5.1 |
| start | Start a workout: the overview comes in | 5.1 | 5.1 |
| number entry | Keypad with steppers: slides in | 5.0 | 5.0 |
| swap | Movement row: its exercises open | 5.4 | 5.0 |
| overview | Save workout: back to Start | 5.7 | 4.9 |
| records | Save workout with a PR: back to Start | 4.6 | 4.8 |
| swap | Choose exercise page: open | 4.1 | 4.7 |
| exercise page | Exercise page: the set before opens again | 5.2 | 4.7 |
| start | Notice: Undo | 4.7 | 4.7 |
| number entry | Keypad with ruler: slides in | 4.8 | 4.7 |
| superset | Workout overview: a superset held and moved to the top | 4.6 | 4.6 |
| hold | Hold: full screen, counting through its target, 7 s | 3.3 | 4.5 |
| exercise page | Set note sheet: open, keyboard up | 4.1 | 4.5 |
| overview | Exercise picker: open | 5.1 | 4.5 |
| number entry | Keypad with steppers: + held, steps repeat | 3.4 | 4.4 |
| exercise page | Set note sheet: keyboard down | 4.2 | 4.3 |
| number entry | Keypad with ruler: Next, to the reps | 3.5 | 4.2 |
| hold | Hold: the clock fills the screen | 3.3 | 4.1 |
| number entry | Keypad with steppers: the handle dragged up and down | 3.4 | 4.1 |

Why the rows of the Workout tab still over 4 ms stay there:

- **A set opens or folds** (logging, PRs, another set opens, Add a round): two rows change size on every frame, and their numbers change size with them, so both rows and their number fields are laid out and painted again each time. That alone is 3.5 to 4.5 ms a frame. Less needs another motion.
- **Log on the keypad**: its first frame also builds what the two rows are about to show.
- **A page opens**: the frame that builds the rows is the first one seen, so they cannot come in over several frames.
- **The rest**, from 4 to 6 ms, was not looked into: menus, sheets, the exercise picker, holds, the phone's keyboard. None of it moved.

"Superset: Do separately today" took 19 ms before #172 and 24 after. Its cause, the page left being built again to fade out, is older than #172 and gone now; whether #172 added to it was not measured. "Next, to the reps" with the ruler, 4.1 ms after #172, took 3.6 ms on that same commit in launches that alternated with this build (3.3 ms), so its rise was noise.

### Splits tab

The Splits tab and its day editor came next. Worst UI frame in a typical repeat, in milliseconds, against `8bd4a6c` (#173), one launch of each build with two repeats (control 1.4 before, 2.0 after). A second run, with a busier control (up to 4.7) and two cards instead of one built in the day editor's first frame, agrees: there every repeat of the new build is faster than every one of the old, but for the Movement picker, where the slowest new one (4.7) equals the fastest old one.

| Area | Page or animation | Before | After |
|---|---|---|---|
| splits | Split QR page: open | 14.3 | 3.4 |
| day editor | Split day editor: open | 9.7 | 5.1 |
| day editor | Split day editor: a set dragged onto the bin | 6.1 | 2.1 |
| day editor | Split day editor: a removed exercise restored | 7.6 | 3.8 |
| superset editor | Split day editor: an exercise dropped on another, a superset is made | 7.6 | 4.0 |
| superset editor | Split day editor: taken out of the superset, the card splits | 7.1 | 3.8 |
| day editor | Split day editor: Add set, save bar slides up | 6.7 | 3.4 |
| day editor | Split day editor: a set held, dragged and dropped | 5.7 | 3.1 |
| splits | Splits: Make current, the splits slide | 5.4 | 3.0 |
| day editor | Split day editor: an exercise swiped away | 5.7 | 3.6 |
| day editor | Split day editor: an exercise held and moved down one | 6.6 | 4.6 |
| day editor | Movement picker: open | 5.7 | 3.7 |
| splits | Splits: a day swiped away | 4.0 | 2.2 |

These are over 4 ms, or were in one of the runs:

| Area | Page or animation | Before | After | Why |
|---|---|---|---|---|
| superset editor | Split day editor: Superset with, from the menu | 7.0 | 6.1 | Two cards become one and every card below moves up a place, so all of them are built in one frame while the menu closes |
| day editor | Split day editor: open | 9.7 | 5.1 | All its cards in the first frame seen. One is built in the frame before; two there did not measure better |
| day editor | Split day editor: an exercise held and moved down one | 6.6 | 4.6 | The cards that change places are built with their new numbers as they land |
| splits | Splits: Duplicate, a split comes in | 4.5 | 4.4 | The new split is built whole in the frame it comes in |
| splits | Import split page: open | 4.7 | 4.9 | Not traced: its preview is one card |
| splits | Split name sheet: open, keyboard up | 4.8 | 6.2 | Building the sheet and its field, traced. 3.9 in the next run: noise |
| day editor | Split day editor: name focused, keyboard up | 3.6 | 6.0 | Nothing stood out in its trace. 2.9 in the next run: noise |
| splits | New split sheet: open, fling down | 3.5, 4.1 | 4.3, 5.7 | Not changed; 3.8 for its opening in the next run |
| day editor | Set target sheet: open, keypad slides in | 4.2, 3.6 | 4.6, 4.4 | Not changed: the keypad's keys are laid out as it comes in |

The workout overview, measured for the shared code, did not change beyond the noise. "Exercise picker: search focused" had one frame of 11 to 17 ms in that busy run (4.7 before): the picker built itself whole when its field was focused, on `8bd4a6c` too. It no longer does, which was not measured.

### Exercises and History tabs

The Exercises and History tabs, a past workout and Edit workout came last. Worst UI frame in a typical repeat, in milliseconds, against `5746898` (#174), one launch of each build with two repeats: the Exercises and History rows from the last run, the others from the one before. The PC was busy: the control reached 7.3 before and 4.4 after in the last run, 2.7 and 4.3 in the one before. In these rows every repeat of the new build is faster than every one of the old, but for "New exercise page: open", where that is so in the run before (6.9 to 4.1) only:

| Area | Page or animation | Before | After |
|---|---|---|---|
| exercises | Exercises search: a letter typed (1st) | 11.2 | 4.1 |
| exercises | Exercises search: cleared, the hub comes back | 5.8 | 2.3 |
| exercises | New exercise: Timed switched | 5.2 | 2.4 |
| exercises | Exercises search: a letter typed (2nd) | 6.4 | 3.8 |
| exercises | Exercises search: a letter typed (4th) | 5.8 | 3.2 |
| exercises | New exercise page: open | 8.0 | 5.5 |
| exercises | Edit exercise page: open | 8.4 | 6.0 |
| exercises | Exercises: to the Movement view | 5.9 | 3.6 |
| exercises | Exercises: to the Equipment view | 4.8 | 3.1 |
| exercises | Exercises: to the Muscle view | 3.7 | 2.4 |
| exercises | Exercises: to the Recent view | 4.7 | 3.5 |
| history | History search: a letter typed (1st) | 5.7 | 4.5 |
| past workout | Past workout page: open from History | 4.9 | 3.3 |
| edit workout | Edit workout: a set opens | 5.1 | 3.7 |
| edit workout | Edit workout: keypad slides in | 5.8 | 4.4 |
| edit workout | Edit workout page: open | 6.3 | 4.9 |
| edit workout | Edit workout: rate a set | 3.8 | 2.7 |
| overview | Exercise picker: a letter typed (1st) | 3.0 | 1.8 |
| overview | Exercise picker: a letter typed (2nd) | 3.7 | 1.8 |

"Exercise picker: search focused, keyboard up" takes 4.7 on `5746898` and 3.7 now: the 14.0 of one run of #174 is gone.

These are over 4 ms, or were in one of the two runs:

| Area | Page or animation | Before | After | Why |
|---|---|---|---|---|
| history | History search: open, close | 5.6, 7.2 | 6.0, 6.6 | A whole page of rows is built as it fades in. Spread over its first two frames it was no faster, so that was taken out again after this run |
| exercises | Edit exercise page, New exercise page: open | 8.4, 8.0 | 6.0, 5.5 | A form of 60 checkboxes. It is built over four frames now, the first two of which hold what is in view |
| edit workout | Exercise picker (Edit workout): open | 6.2 | 5.6 | The open set folds behind it in the same frame |
| history | History filters sheet: open | 6.3 | 4.8 | One piece, built in its first frame; 5.1 on both sides in the run before |
| history | History filters sheet: close | 3.6 | 5.0 | The results come in as it leaves. 9.0 to 4.9 in the run before |
| edit workout | Edit workout: Add set | 4.2 | 5.0 | Two rows change, with two fields to build |
| edit workout | Edit workout note sheet: open | 5.2 | 4.7 | Not traced to one cause: the sheet slides as the keyboard comes |
| exercises | Exercises search: focused, keyboard up | 6.3 | 4.6 | Forui's field; 3.7 in the run before |
| history | History search: a letter typed (2nd) | 3.8 | 4.2 | The rows it finds are other ones, built anew |
| exercises | Exercise profile: open | 3.2 | 4.5 | Not changed; under 4 in the run before |
| history | Calendar: a day picked, the sheet leaves and the list glides | 4.0 | 4.1 | The rows around the day are built as the list is cut to it |
| overview | Exercise picker: open | 3.9 | 4.4 | The groups and the rows in view, over two frames |
| overview | Exercise picked: its page opens | 5.6 | 8.2 | The exercise page, which did not change: noise, one of the two repeats took 10.0 |

Single frames of 6 to 13 ms also turned up in one repeat of the new build where the other one had 1.6 to 2.5: "a set swiped open on Delete", "History search results: fling up", "History: fling down" and "Exercises (Movement): fling down". "Exercise group page: fling down" and "Exercises (Equipment): fling up" took 4.4 to 4.6 in both repeats of one run and under 4 in the next. "Edit workout, name sheet: open" and "note sheet: close" (3.1 to 6.1, 1.3 to 4.4) were measured once, with a busy control: likely noise, not confirmed. The same goes for "Discard workout: confirmed", "restore a workout", "a set swiped away" and "an exercise held and moved up two", 3.4 to 3.7 before and 4.2 to 4.5 after.

### The slowest rows left

Last, the possible regressions of #172 to #175 and the rows still over 6 ms. Worst UI frame in a typical repeat, in milliseconds, against `57806eb` (#175), one launch of each build with two repeats (control 2.2 before, 2.1 after). Only these rows got faster:

| Area | Page or animation | Before | After | |
|---|---|---|---|---|
| history | History filters sheet: open | 5.1 | 3.3 | Its sections are built over four frames, top to bottom, before the sheet has come up that far. Every repeat is faster than every old one |
| settings | Settings: theme to Light | 7.6 | 5.7 | Hidden tabs no longer build on each frame: 312 widgets a frame instead of 631. Every repeat is faster than every old one |
| number entry | Keypad with steppers: Log, it stays up and moves to the next set | 9.6 | 7.8 | The Add set button is kept. The gain is larger than that button explains, so part of it is noise |
| number entry | Keypad with ruler: Log, it stays up and moves to the next set | 7.9 | 7.4 | The same; the repeats overlap |

"Theme to Dark" got the same fix. Its average frame went from 3.0 to 2.6 ms, but its worst one did not move (9.2 and 9.4): one or two single frames of 8 to 10 ms among others of 5.

The possible regressions. The PR, hold and launch rows were compared with `5022a63` (#171) in one launch of each build, where the control stopped the script (4.3 ms) after the new one. The newer build had the busier PC and still was not slower:

| Area | Page or animation | `5022a63` | Now | Verdict |
|---|---|---|---|---|
| records | PR: a heavier one logged from the dock, one row drains as the other fills | 7.9 | 6.5 | Noise |
| hold | Hold: full screen, counting through its target, 7 s | 4.3 | 4.5 | Noise: one frame of over 4 ms in both, the same average (1.1) |
| shell | launch: first frames, History prebuilt behind the Feed | 22.8 | 21.4 | Noise: one frame a launch, 19 to 23 in all four launches of both runs |
| settings | Edit gym sheet: keyboard up | - | 4.3 | Noise: 3.7 on `57806eb` in the run above. The sheet only builds less than it did |
| splits | Import split page: open | - | 4.8 | Noise: 4.8 is `57806eb` in the run above, whose page is unchanged. It was 4.6 before |
| overview | Workout overview: an exercise swiped open on Delete | - | - | Noise, not measured again: the swipe's code did not change, and only one of two repeats was slow |

Rows worked on, or over 6 ms before, that are still over 4 ms:

| Area | Page or animation | Now | Why |
|---|---|---|---|
| shell | launch: first frames, History prebuilt behind the Feed | 21.4 | The first frame of the app |
| settings | Settings: theme to Dark, to Light | 9.4, 5.7 | From the middle of the crossfade on, all of the page in view and the bottom bar take new colors on every frame, about 5 ms |
| number entry | Keypad: Log (steppers, ruler) | 7.8, 7.4 | Two rows change size and are laid out with their fields on every frame, and the first one also builds what they are about to show |
| records | PR: logged on the keypad, a heavier one from the dock | 7.5, 6.5 | The same two rows |
| exercise page | Rest timer: a set logged, the timer comes in | - | The same two rows. Not measured again |
| edit workout | Edit workout note sheet: open | 7.0 | The page under it no longer builds as it opens, and the first frame went from 4.5 to 3.6. The worst one now comes later, as the keyboard comes in, and moves about between repeats (5.3 and 8.7) |
| overview, superset | Exercise picked, Superset page (list): open | - | Not measured again. Traced: all the rows are in the first frame seen, and the superset builds them once more as last time's sets arrive |
| day editor | Split day editor: open | - | Not measured again. Traced: all its cards are in the first frame seen |
| superset editor | Split day editor: Superset with, from the menu | 5.4 | Every card is built and laid out as two become one. Keeping what is inside the other cards did not help (5.7), so that was taken out again |
| edit workout | Edit workout page: open | 4.5 | Its first two frames are equally full. Moving rows between them did not help (5.3), so that was taken out again |
| splits | Import split page: open | 4.8 | The preview is one card, and all of it that is in view comes at once. Leaving out the days below it did not help (4.6), so that was taken out again |
| history | History filters sheet: close | 4.9 | The results come in as it leaves |
| splits | Split name sheet: open, keyboard up | 3.7 | Under 4 in this run, 4.8 before; its code did not change |

The run measured the three changes taken out as well. For those rows "Now" is `57806eb`, whose code they have again.

Not looked into further: menus closing (traced once: pauses outside the app on Edit workout, the page's list laid out again in the day editor), the keypad's first frame (its keys are laid out as it comes in) and the checkbox rows of the exercise forms.

### What made the difference, for the pages still to do

- **Read `MediaQuery` low in the tree.** A page that reads the keyboard's height builds again on every frame of it moving, and a callback that calls `MediaQuery.of` signs its page up for that. Use the widgets of `keyboard_inset.dart` and `mediaNow`.
- **A field tells when only its caret moved.** An `onChange` that calls `setState` builds the page when the field is focused: do it only when the text changed.
- **Pages nobody sees build too.** `HeldLook` keeps theme and display setting changes from them. A page that listens to a whole cubit still builds, hidden or not: select what it shows.
- **`SliverLayoutBuilder` builds its sliver on every frame of a scroll.**
- **A page or sheet is off the screen in its first frame** (`OpeningFrames`), so a page's list is built over two frames and nothing is painted in the first. Whatever is one big widget, not a list, still builds in one frame.
- **One big widget can build itself in steps.** The exercise page asks `OpeningFrames.isFirst`, then builds what is around the rows, the rows with plain text for their numbers, and the text fields a row a frame. The text stands exactly where the field's does, so nothing is seen to change.
- **Data that arrives while a page opens can undo that.** Last time's sets brought five rows at once, all their fields in one frame.
- **A page under another one builds too.** Every logged set built the workout overview behind the exercise page. It now waits until the page over it stands still.
- **An outline that gets thicker lays out everything inside it.** The open row's border grew from 1 to 2 px, so its content got narrower on every frame. Keep the inside's width fixed.
- **`AnimatedSwitcher` with a `layoutBuilder` that wraps only the page left** moves that page to another place in the tree, and builds it again. Wrap both the same way.
- **What two states show in the same place in a `Column` shares one element.** A folded row's note took over the open one's, and animated away a line that was already gone.
- **A page in a hidden tab builds with every edit of what it shows.** Editing a split built the Splits page under the editor and the Workout tab's start page as well. `BuildsWhenSeen` and `WhenSeen` (`when_seen.dart`) make them wait until everything stands still or they are shown.
- **An edit changes one card, and the page builds them all.** `KeptParts` (`kept_parts.dart`) gives back the widget built last time while nothing it was built from changed. List everything it shows and every value its callbacks hold, or it goes stale; let callbacks read the rest when they are called.
- **What follows a finger should not be `setState`.** A `ValueNotifier` that only the thing in the hand listens to leaves the grid alone.
- **Work that needs no widget can start before the page.** The QR code is worked out in an isolate from the moment the share sheet opens.
- **A letter typed replaces a whole list.** `SteppedRows` (`stepped_rows.dart`) builds the rows over the keyboard in that frame and the others in the next ones, and rows kept by what they show, not by their place, are not built again.
- **What a crossfade brings in is unseen for its first 88 ms** (`AnimatedSwap`). The tiles of the Exercises tab are built a row a frame in that time (`LaterFrame`, which keeps their room free, so the crossfade moves to the same height).
- **What a search hides can stay built.** The Exercises tab's tiles were taken down by the first letter and built again by the last one deleted.
- **A sheet without a layer of its own is painted again on every frame it slides or scrolls.** `SheetSurface` now has one around itself and one around what scrolls.
- **A `Theme` of its own does not shield a page.** It reads the Cupertino theme and the selection style above it, and hands a new Cupertino theme down whenever they change. `HeldLook` holds both as well.
- **Actions that wait less, not tried further:** ending an action once the app stands still saved 15% of a run, with the same frames caught. Not worth another rule in the test.

## Every page and animation

| Verdict | Area | Page or animation | Why retested | UI worst, typical run | UI worst, any run | UI median | UI frames over 6 | Runs over 6 | Old build worst, typical run | Old build worst, any run | Against old build | Raster worst, best run | Raster worst, typical run |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Slower | superset | Superset: Do separately today, one exercise is left on the page | New, #170 | 24.1 | 30.5 | 1.2 | 14 of 72 | 5 of 5 | - | - | New | 5.6 | 6.8 |
| Slower | splits | Split QR page: open | Not touched | 16.7 | 18.9 | 1.2 | 5 of 80 | 5 of 5 | 15.5 | 16.7 | Same | 11.4 | 13.1 |
| Slower | shell | launch: first frames, History prebuilt behind the Feed | #168, #169 | 16.6 | 21.6 | 1.0 | 51 of 360 | 18 of 18 | 16.2 | 19.0 | Same | 19.4 | 25.6 |
| Slower | settings | Settings: theme to Dark | Test fixed | 13.4 | 17.2 | 3.7 | 60 of 165 | 5 of 5 | 13.6 | 16.1 | Same | 5.4 | 5.8 |
| Slower | superset | Superset page (tabs): open | New, #170 | 12.1 | 13.5 | 1.2 | 9 of 77 | 5 of 5 | - | - | New | 5.7 | 6.2 |
| Slower | superset | Superset page (list): open | New, #170 | 11.9 | 13.3 | 1.1 | 11 of 93 | 5 of 5 | - | - | New | 5.0 | 6.3 |
| Slower | settings | Settings: theme to Light | Test fixed | 11.8 | 13.5 | 3.7 | 60 of 170 | 5 of 5 | 12.7 | 15.6 | Same | 4.7 | 4.9 |
| Slower | exercise page | Exercise page: open | #162, #164, #169, #170 | 11.2 | 14.1 | 1.1 | 7 of 99 | 5 of 5 | 10.6 | 10.6 | Same | 5.1 | 5.7 |
| Slower | overview | Exercise picked: its page opens | #164, #169, #170 | 11.1 | 16.4 | 1.9 | 37 of 190 | 5 of 5 | 10.3 | 11.3 | Same | 5.2 | 5.2 |
| Slower | shell | first open of the Exercises tab | Test fixed, #162, #168 | 11.0 | 11.6 | 1.1 | 3 of 107 | 3 of 3 | 13.5 | 16.1 | - | 5.4 | 5.4 |
| Slower | exercises | Edit exercise page: open | #164, #168 | 10.5 | 13.3 | 1.1 | 5 of 80 | 5 of 5 | 8.9 | 9.8 | Same | 4.0 | 4.9 |
| Slower | exercises | Exercises search: a letter typed (1st) | Test fixed, #162, #168 | 10.5 | 12.1 | 5.4 | 5 of 10 | 5 of 5 | 9.1 | 10.1 | Same | 2.4 | 2.9 |
| Slower | number entry | Keypad with ruler: Log, it stays up and moves to the next set | #169, #170 | 9.8 | 10.9 | 3.9 | 7 of 98 | 5 of 5 | 8.8 | 9.3 | Same | 21.7 | 22.1 |
| Slower | records | PR: logged on the keypad, its row fills | New, #169 | 9.7 | 11.7 | 2.2 | 11 of 180 | 5 of 5 | - | - | New | 20.3 | 24.7 |
| Slower | superset | Superset (list): Log on the keypad, it moves to the other exercise | New, #170 | 9.6 | 15.5 | 3.3 | 6 of 122 | 5 of 5 | - | - | New | 22.1 | 25.3 |
| Slower | exercise page | Exercise page: Next slides in the next exercise | #162, #164, #169, #170 | 9.4 | 10.6 | 1.1 | 7 of 94 | 5 of 5 | 8.1 | 8.9 | Slower | 6.1 | 6.2 |
| Slower | superset | Superset (list): Add a round | New, #170 | 9.2 | 10.1 | 1.2 | 5 of 89 | 5 of 5 | - | - | New | 5.9 | 8.9 |
| Slower | swap | Movement: Use, the exercise slides in | Test fixed, #164, #170 | 9.1 | 11.1 | 1.1 | 5 of 83 | 5 of 5 | 9.1 | 9.4 | Same | 5.1 | 5.9 |
| Slower | swap | Swapped: its page slides in | #164, #170 | 9.0 | 9.4 | 1.1 | 5 of 91 | 5 of 5 | 8.6 | 8.8 | Same | 4.6 | 7.2 |
| Slower | number entry | Keypad with steppers: Log, it stays up and moves to the next set | #167, #169, #170 | 8.7 | 10.5 | 3.9 | 7 of 101 | 5 of 5 | 9.8 | 9.9 | Same | 20.6 | 23.1 |
| Slower | number entry | Phone keyboard: comes in with its bar | #169, #170 | 8.7 | 9.4 | 4.7 | 20 of 169 | 5 of 5 | 8.3 | 11.4 | Same | 9.1 | 18.0 |
| Slower | records | PR: a heavier one logged from the dock, one row drains as the other fills | New, #169 | 8.5 | 9.5 | 3.0 | 6 of 165 | 5 of 5 | - | - | New | 22.3 | 24.5 |
| Slower | exercises | New exercise page: open | #164, #168 | 8.5 | 9.2 | 1.2 | 5 of 80 | 5 of 5 | 8.2 | 9.2 | Same | 3.4 | 4.9 |
| Slower | superset | Superset (list): the round done, the rest clock comes in | New, #170 | 8.4 | 11.1 | 3.0 | 5 of 117 | 5 of 5 | - | - | New | 23.0 | 25.2 |
| Slower | superset | Superset (list): a set logged, on to the other exercise | New, #170 | 8.1 | 10.3 | 3.2 | 6 of 89 | 5 of 5 | - | - | New | 15.8 | 21.8 |
| Slower | exercise page | Set note sheet: keyboard down | #162, #164, #169, #170 | 7.9 | 10.9 | 2.2 | 27 of 173 | 5 of 5 | 6.4 | 7.6 | Same | 5.5 | 6.3 |
| Slower | number entry | Phone keyboard: leaves | #169, #170 | 7.9 | 9.8 | 1.7 | 30 of 193 | 5 of 5 | 6.4 | 6.9 | Same | 6.4 | 7.6 |
| Slower | superset | Superset (tabs): the round done, back to the first tab | New, #170 | 7.9 | 15.1 | 3.8 | 6 of 126 | 5 of 5 | - | - | New | 21.5 | 23.4 |
| Slower | exercises | Exercises: to the Movement view | New, #168 | 7.9 | 10.2 | 1.3 | 5 of 74 | 5 of 5 | - | - | New | 6.1 | 6.2 |
| Slower | superset editor | Split day editor: Superset with, from the menu | New, #170 | 7.9 | 10.4 | 1.3 | 6 of 105 | 5 of 5 | - | - | New | 6.0 | 6.4 |
| Slower | exercise page | Exercise page: Add set | #162, #164, #169, #170 | 7.9 | 8.5 | 1.1 | 5 of 97 | 5 of 5 | 7.2 | 7.6 | Same | 4.3 | 5.1 |
| Slower | exercise page | Exercise page: log a set from the dock, the next opens | #162, #164, #169, #170 | 7.9 | 9.6 | 3.7 | 5 of 111 | 5 of 5 | 7.7 | 7.8 | Same | 21.7 | 21.8 |
| Slower | edit workout | Edit workout note sheet: open | #164, #169 | 7.8 | 12.6 | 5.1 | 27 of 146 | 5 of 5 | 6.4 | 7.6 | Same | 11.6 | 13.4 |
| Slower | day editor | Split day editor: open | #162, #164, #170 | 7.8 | 8.3 | 1.2 | 5 of 80 | 5 of 5 | 7.1 | 7.1 | Same | 2.9 | 6.3 |
| Slower | edit workout | Edit workout page: open | Test fixed, #164, #169 | 7.8 | 8.4 | 1.0 | 5 of 79 | 5 of 5 | 6.8 | 7.7 | Same | 2.3 | 2.6 |
| Slower | exercise page | Set note sheet: open, keyboard up | #162, #164, #169, #170 | 7.8 | 10.5 | 5.2 | 35 of 162 | 5 of 5 | 7.0 | 8.4 | Same | 15.3 | 17.9 |
| Slower | exercise page | Exercise page: the last set logged, the dock turns to Next | #162, #164, #169, #170 | 7.7 | 9.5 | 2.6 | 5 of 88 | 5 of 5 | 7.8 | 10.7 | Same | 16.8 | 20.0 |
| Slower | day editor | Split day editor: name focused, keyboard up | #162, #164, #170 | 7.6 | 10.0 | 4.7 | 11 of 136 | 5 of 5 | 7.3 | 8.7 | Same | 8.2 | 21.5 |
| Slower | superset | Superset (tabs): a set logged, the tabs slide over | New, #170 | 7.5 | 7.8 | 3.8 | 7 of 99 | 5 of 5 | - | - | New | 15.7 | 15.9 |
| Slower | day editor | Split day editor: an exercise held and moved down one | #162, #164, #170 | 7.5 | 9.8 | 1.1 | 5 of 387 | 5 of 5 | 6.8 | 6.9 | Same | 7.7 | 8.0 |
| Slower | exercises | Exercises: to the Equipment view | #162, #168 | 7.2 | 7.9 | 1.4 | 5 of 73 | 5 of 5 | 3.8 | 4.6 | Slower | 4.8 | 5.2 |
| Slower | exercises | Exercises: to the Recent view | #162, #168 | 7.0 | 7.5 | 1.4 | 5 of 75 | 5 of 5 | 5.2 | 5.8 | Slower | 5.2 | 5.3 |
| Slower | day editor | Split day editor: keyboard down | #162, #164, #170 | 7.0 | 8.4 | 5.0 | 11 of 96 | 4 of 5 | 5.6 | 5.9 | Same | 3.4 | 3.5 |
| Slower | exercise page | Rest timer: a set logged, the timer comes in | #162, #164, #169, #170 | 6.9 | 9.8 | 3.7 | 6 of 87 | 5 of 5 | 6.7 | 6.7 | Same | 21.8 | 23.5 |
| Slower | settings | Logging sets: number entry to Ruler, the preview crossfades | #170 | 6.9 | 7.7 | 1.4 | 5 of 75 | 5 of 5 | 6.9 | 7.2 | Same | 5.2 | 7.2 |
| Slower | superset editor | Split day editor: taken out of the superset, the card splits | New, #170 | 6.8 | 9.0 | 1.2 | 5 of 104 | 5 of 5 | - | - | New | 6.0 | 7.5 |
| Slower | shell | first open of the Splits tab | Test fixed, #162, #164 | 6.8 | 7.6 | 1.1 | 3 of 107 | 3 of 3 | 7.1 | 7.3 | - | 5.1 | 5.1 |
| Slower | day editor | Movement picker: open | Not touched | 6.7 | 7.6 | 1.2 | 3 of 79 | 3 of 5 | 6.7 | 6.7 | Same | 3.5 | 4.0 |
| Slower | exercise page | Exercise page: switch it back | #162, #164, #169, #170 | 6.6 | 7.4 | 1.1 | 5 of 93 | 5 of 5 | 7.2 | 7.5 | Same | 3.0 | 3.1 |
| Slower | settings | Logging sets: number entry to Phone, the preview crossfades | #170 | 6.5 | 7.2 | 1.3 | 4 of 75 | 4 of 5 | 6.1 | 6.5 | Same | 6.3 | 7.6 |
| Slower | settings | Date picker: open | Not touched | 6.4 | 7.1 | 1.2 | 3 of 55 | 3 of 5 | 7.6 | 7.6 | Same | 5.6 | 6.4 |
| Slower | settings | Logging sets page: open | #170 | 6.4 | 8.2 | 1.1 | 3 of 80 | 3 of 5 | 7.7 | 7.8 | Same | 5.1 | 5.2 |
| Slower | settings | Logging sets: number entry to Steppers, the preview crossfades | #170 | 6.4 | 7.6 | 1.4 | 4 of 75 | 4 of 5 | 6.3 | 6.4 | Same | 5.3 | 5.3 |
| Slower | exercise page | Exercise page: switch a set to a warm-up | #162, #164, #169, #170 | 6.4 | 7.6 | 1.2 | 4 of 76 | 4 of 5 | 5.5 | 6.4 | Same | 4.6 | 4.9 |
| Slower | superset editor | Split day editor: an exercise dropped on another, a superset is made | New, #170 | 6.4 | 7.7 | 1.1 | 4 of 406 | 4 of 5 | - | - | New | 6.1 | 7.7 |
| Slower | hold | Hold: Log | #169, #170 | 6.4 | 10.4 | 3.2 | 4 of 107 | 3 of 5 | 5.4 | 6.0 | Same | 25.9 | 26.9 |
| Slower | swap | Machine setup sheet: open, keyboard up | #170 | 6.4 | 16.6 | 3.7 | 6 of 146 | 4 of 5 | 5.9 | 5.9 | Same | 11.3 | 19.5 |
| Slower | exercise page | Exercise page: a set swiped away | #162, #164, #169, #170 | 6.3 | 6.7 | 1.2 | 4 of 230 | 4 of 5 | 6.0 | 6.1 | Same | 7.3 | 8.4 |
| Slower | day editor | Split day editor: a removed exercise restored | #162, #164, #170 | 6.3 | 9.4 | 1.3 | 4 of 83 | 3 of 5 | 5.7 | 7.1 | Same | 4.9 | 4.9 |
| Slower | edit workout | Edit workout, name sheet: open | #164, #169 | 6.2 | 7.8 | 4.1 | 9 of 146 | 5 of 5 | 6.5 | 6.7 | Same | 14.6 | 16.4 |
| Slower | settings | Settings: weight unit to lb | Test fixed | 6.2 | 7.6 | 1.3 | 4 of 85 | 4 of 5 | 6.8 | 8.1 | Same | 4.3 | 4.8 |
| Slower | exercise page | Exercise page: another set opens, the first folds | #162, #164, #169, #170 | 6.2 | 6.7 | 3.8 | 3 of 73 | 3 of 5 | 4.8 | 5.2 | Same | 19.9 | 20.2 |
| Slower | exercises | Exercises: to the Muscle view | #162, #168 | 6.2 | 6.5 | 1.4 | 3 of 77 | 3 of 5 | 3.1 | 3.3 | Slower | 4.9 | 5.4 |
| Slower | splits | Splits: Make current, the splits slide | #162, #164 | 6.1 | 8.8 | 1.3 | 3 of 121 | 3 of 5 | 5.9 | 6.4 | Same | 6.4 | 6.6 |
| Slower | day editor | Split day editor: a set held, dragged and dropped | #162, #164, #170 | 6.1 | 7.1 | 1.4 | 3 of 421 | 3 of 5 | 5.4 | 5.5 | Same | 5.6 | 6.7 |
| Slower | history | History filters sheet: open | #162 | 6.0 | 6.2 | 3.3 | 3 of 110 | 3 of 5 | 5.5 | 5.5 | Same | 4.6 | 5.3 |
| Sometimes | feed | Graph page (volume): range to 1Y | #164, #165 | 6.0 | 6.2 | 1.3 | 2 of 105 | 2 of 5 | 5.8 | 6.1 | Same | 3.5 | 4.4 |
| Sometimes | settings | Logging sets: a switch (off) | #170 | 5.9 | 6.3 | 1.1 | 2 of 65 | 2 of 5 | 5.2 | 5.3 | Same | 8.3 | 9.4 |
| Sometimes | settings | Settings page: open | #168 | 5.9 | 6.2 | 1.2 | 1 of 80 | 1 of 5 | 5.8 | 6.2 | Same | 4.6 | 5.1 |
| Sometimes | feed | Feed graphs: scope to Overall | #164, #165 | 5.8 | 10.5 | 1.3 | 1 of 84 | 1 of 5 | 5.9 | 6.0 | Same | 2.4 | 3.0 |
| Sometimes | day editor | Split day editor: an exercise swiped away | #162, #164, #170 | 5.8 | 6.9 | 1.4 | 1 of 226 | 1 of 5 | 5.2 | 5.7 | Same | 7.7 | 8.2 |
| Sometimes | history | Calendar: a day picked, the sheet leaves and the list glides | #162 | 5.7 | 6.2 | 1.1 | 2 of 165 | 2 of 5 | 5.9 | 6.1 | Same | 2.4 | 2.7 |
| Faster | edit workout | Edit workout: keypad slides in | #164, #169 | 5.7 | 5.8 | 1.5 | 0 of 80 | 0 of 5 | 4.7 | 4.7 | Same | 2.0 | 2.4 |
| Sometimes | exercises | Exercises search: a letter typed (2nd) | Test fixed, #162, #168 | 5.7 | 6.5 | 5.7 | 1 of 5 | 1 of 5 | 5.1 | 5.6 | Same | 1.3 | 3.4 |
| Sometimes | day editor | Split day editor: Add set, save bar slides up | #162, #164, #170 | 5.6 | 6.2 | 1.4 | 1 of 104 | 1 of 5 | 4.8 | 5.9 | Same | 4.8 | 5.1 |
| Sometimes | feed | Graph page: range to 1Y | #164, #165 | 5.6 | 6.2 | 1.4 | 1 of 105 | 1 of 5 | 5.4 | 6.0 | Same | 2.3 | 2.9 |
| Sometimes | exercises | Exercise group page: open | #162, #168 | 5.6 | 7.3 | 1.2 | 2 of 80 | 2 of 5 | 4.8 | 4.9 | Same | 3.7 | 4.9 |
| Sometimes | feed | Graph page (1RM PR): range to 1Y | #164, #165 | 5.5 | 6.1 | 1.4 | 1 of 105 | 1 of 5 | 5.9 | 6.0 | Same | 2.6 | 2.7 |
| Sometimes | hold | Hold: Add weight, the keypad comes in | #169, #170 | 5.5 | 7.5 | 1.3 | 1 of 100 | 1 of 5 | 5.5 | 7.5 | Same | 6.1 | 6.3 |
| Faster | history | History search: a letter typed (1st) | Test fixed | 5.5 | 6.0 | 1.1 | 0 of 105 | 0 of 5 | 5.1 | 5.5 | Same | 2.8 | 3.3 |
| Sometimes | exercises | Exercises search: cleared, the hub comes back | #162, #168 | 5.5 | 6.1 | 1.0 | 1 of 20 | 1 of 5 | 4.8 | 4.9 | Same | 5.3 | 5.5 |
| Faster | feed | Graph page: range to 1M | #164, #165 | 5.4 | 6.0 | 1.3 | 0 of 105 | 0 of 5 | 4.7 | 5.5 | Same | 2.6 | 2.7 |
| Faster | feed | Graph page: range to 3M | #164, #165 | 5.4 | 5.4 | 1.3 | 0 of 105 | 0 of 5 | 4.9 | 5.2 | Same | 3.1 | 3.7 |
| Sometimes | history | History search: open, keyboard up | Not touched | 5.3 | 9.6 | 2.3 | 2 of 155 | 2 of 5 | 5.9 | 16.5 | Same | 5.3 | 10.2 |
| Faster | feed | Graph page (volume): range to 3M | #164, #165 | 5.3 | 5.7 | 1.3 | 0 of 104 | 0 of 5 | 4.9 | 6.0 | Same | 2.8 | 2.8 |
| Faster | day editor | Split day editor: a set dragged onto the bin | #162, #164, #170 | 5.3 | 5.6 | 1.3 | 0 of 365 | 0 of 5 | 5.4 | 5.7 | Same | 6.9 | 7.0 |
| Sometimes | feed | Graph page: open | #164 | 5.2 | 6.1 | 1.0 | 1 of 80 | 1 of 5 | 5.4 | 6.0 | Same | 2.3 | 2.6 |
| Sometimes | superset | Superset (tabs): the other exercise tapped | New, #170 | 5.2 | 6.4 | 3.9 | 2 of 77 | 1 of 5 | - | - | New | 15.8 | 16.9 |
| Faster | settings | Logging sets: a switch (on again) | #170 | 5.2 | 5.5 | 1.1 | 0 of 65 | 0 of 5 | 4.8 | 5.1 | Same | 5.9 | 6.8 |
| Sometimes | exercises | New exercise: Timed switched | #164, #168 | 5.2 | 6.4 | 1.1 | 1 of 65 | 1 of 5 | 4.5 | 4.8 | Same | 8.1 | 9.9 |
| Faster | splits | Splits: Duplicate, a split comes in | #162, #164 | 5.2 | 5.7 | 1.1 | 0 of 105 | 0 of 5 | 4.4 | 5.0 | Same | 7.3 | 8.2 |
| Faster | feed | Feed graphs: range to 1Y | #164, #165 | 5.1 | 5.6 | 1.6 | 0 of 104 | 0 of 5 | 5.1 | 6.0 | Same | 6.3 | 6.5 |
| Sometimes | history | History filters sheet: close | #162 | 5.1 | 7.1 | 2.4 | 1 of 133 | 1 of 5 | 3.5 | 4.1 | Same | 5.0 | 5.3 |
| Sometimes | start | Start a workout: the overview comes in | Test fixed, #162, #170 | 5.0 | 6.3 | 1.1 | 1 of 28 | 1 of 5 | 5.6 | 6.1 | Same | 2.9 | 4.3 |
| Faster | feed | Feed graphs: scope to This block | #164, #165 | 5.0 | 5.2 | 1.0 | 0 of 84 | 0 of 5 | 4.8 | 5.0 | Same | 2.6 | 2.9 |
| Faster | feed | Graph exercise picker: open | #164 | 5.0 | 5.0 | 1.0 | 0 of 79 | 0 of 5 | 5.7 | 7.1 | Same | 2.6 | 2.8 |
| Faster | feed | Graph page (1RM PR): range to All | #164, #165 | 5.0 | 5.9 | 1.3 | 0 of 104 | 0 of 5 | 5.1 | 6.0 | Same | 2.2 | 2.7 |
| Faster | splits | Split name sheet: open, keyboard up | Not touched | 4.9 | 5.2 | 3.2 | 0 of 150 | 0 of 5 | 4.7 | 5.2 | Same | 11.4 | 23.4 |
| Faster | overview | Exercise picker: open | #164 | 4.9 | 5.7 | 1.1 | 0 of 80 | 0 of 5 | 4.2 | 4.3 | Same | 4.1 | 4.5 |
| Faster | feed | Feed graphs: range to 1M | #164, #165 | 4.9 | 5.4 | 1.4 | 0 of 102 | 0 of 5 | 4.4 | 4.9 | Same | 6.6 | 7.0 |
| Faster | feed | Graph page: range to All | #164, #165 | 4.9 | 5.8 | 1.3 | 0 of 103 | 0 of 5 | 4.9 | 5.8 | Same | 2.1 | 2.6 |
| Faster | settings | Logging sets: supersets to Tabs | New, #170 | 4.8 | 5.6 | 1.2 | 0 of 75 | 0 of 5 | - | - | New | 4.5 | 5.6 |
| Faster | settings | Logging sets: supersets to List | New, #170 | 4.8 | 5.2 | 1.3 | 0 of 75 | 0 of 5 | - | - | New | 5.4 | 5.5 |
| Faster | feed | Graph page (volume): range to All | #164, #165 | 4.8 | 5.4 | 1.3 | 0 of 104 | 0 of 5 | 5.4 | 6.6 | Same | 2.5 | 2.5 |
| Faster | shell | first open of the History tab | Test fixed, #169 | 4.8 | 4.9 | 1.1 | 0 of 106 | 0 of 3 | 3.9 | 4.1 | - | 8.4 | 8.4 |
| Faster | past workout | Past workout page: open from History | #164, #169 | 4.7 | 5.9 | 1.0 | 0 of 80 | 0 of 5 | 4.1 | 4.9 | Same | 2.3 | 2.3 |
| Faster | exercises | Movement page: open | New, #168 | 4.7 | 4.9 | 1.2 | 0 of 80 | 0 of 5 | - | - | New | 5.0 | 5.5 |
| Sometimes | settings | Edit gym sheet: open | #164 | 4.7 | 7.0 | 1.2 | 1 of 70 | 1 of 5 | 4.1 | 4.1 | Same | 6.9 | 8.2 |
| Sometimes | splits | Split renamed in place: Done | #162, #164 | 4.7 | 6.7 | 3.2 | 1 of 109 | 1 of 5 | 3.9 | 6.0 | Same | 5.4 | 6.1 |
| Faster | splits | Import split page: open | Not touched | 4.7 | 5.9 | 1.2 | 0 of 80 | 0 of 5 | 4.3 | 4.9 | Same | 5.0 | 5.0 |
| Faster | feed | Graph page (1RM PR): range to 3M | #164, #165 | 4.7 | 6.0 | 1.3 | 0 of 105 | 0 of 5 | 5.0 | 6.3 | Same | 2.5 | 2.7 |
| Faster | settings | Rest settings: to Stopwatch, it leaves | Not touched | 4.6 | 5.0 | 1.4 | 0 of 80 | 0 of 5 | 4.5 | 4.5 | Same | 6.8 | 7.0 |
| Faster | edit workout | Exercise picker (Edit workout): open | #164 | 4.6 | 5.8 | 1.5 | 0 of 80 | 0 of 5 | 4.8 | 5.0 | Same | 2.4 | 2.4 |
| Faster | exercises | Exercises search: a letter typed (4th) | Test fixed, #162, #168 | 4.6 | 5.6 | 4.6 | 0 of 5 | 0 of 5 | 4.5 | 5.6 | Same | 1.2 | 3.3 |
| Sometimes | number entry | Keypad with steppers: slides in | #167, #169, #170 | 4.5 | 6.8 | 1.4 | 1 of 95 | 1 of 5 | 4.5 | 5.9 | Same | 5.3 | 5.7 |
| Faster | superset | Superset (tabs): the switch dragged back | New, #170 | 4.5 | 5.4 | 1.3 | 0 of 222 | 0 of 5 | - | - | New | 17.5 | 18.2 |
| Faster | swap | Choose exercise page: open | #164, #170 | 4.5 | 4.7 | 1.2 | 0 of 89 | 0 of 5 | 4.4 | 5.1 | Same | 5.7 | 6.0 |
| Faster | history | History search: close | Not touched | 4.5 | 5.6 | 2.2 | 0 of 105 | 0 of 5 | 4.6 | 5.9 | Same | 2.0 | 2.3 |
| Faster | day editor | Set target sheet: open | #164 | 4.5 | 5.8 | 1.1 | 0 of 69 | 0 of 5 | 4.1 | 4.9 | Same | 5.0 | 5.2 |
| Faster | shell | first open of the Workout tab | Test fixed, #162, #164, #169, #170 | 4.4 | 4.6 | 1.2 | 0 of 106 | 0 of 3 | 4.0 | 4.5 | - | 14.9 | 14.9 |
| Sometimes | edit workout | Edit workout: Add set | #164, #169 | 4.4 | 6.2 | 1.2 | 1 of 104 | 1 of 5 | 3.6 | 4.2 | Same | 2.7 | 2.9 |
| Faster | swap | Movement row: its exercises open | Test fixed, #164, #170 | 4.4 | 5.2 | 1.2 | 0 of 79 | 0 of 5 | 4.2 | 4.9 | Same | 4.4 | 4.6 |
| Sometimes | splits | Split renamed in place: the field, keyboard up | #162, #164 | 4.4 | 7.3 | 2.8 | 2 of 173 | 1 of 5 | 4.4 | 4.8 | Same | 28.1 | 32.5 |
| Faster | hold | Hold: the clock shrinks back | #169, #170 | 4.4 | 4.7 | 1.3 | 0 of 242 | 0 of 5 | 4.0 | 4.3 | Same | 7.4 | 7.6 |
| Faster | feed | Feed graphs: range to All | #164, #165 | 4.4 | 5.8 | 1.6 | 0 of 104 | 0 of 5 | 4.7 | 5.5 | Same | 4.2 | 5.8 |
| Faster | hold | Hold: Stop | #169, #170 | 4.3 | 4.6 | 1.9 | 0 of 113 | 0 of 5 | 4.5 | 5.0 | Same | 7.7 | 10.8 |
| Faster | edit workout | Edit workout, ended sheet: open | #164, #169 | 4.3 | 4.6 | 0.9 | 0 of 75 | 0 of 5 | 4.4 | 4.7 | Same | 6.4 | 7.1 |
| Faster | hold | Hold: Start hold, the clock grows over the row | #169, #170 | 4.3 | 4.5 | 1.8 | 0 of 79 | 0 of 5 | 3.7 | 3.8 | Same | 10.5 | 10.9 |
| Faster | settings | Edit gym sheet: keyboard up | #164 | 4.3 | 5.4 | 1.5 | 0 of 140 | 0 of 5 | 3.2 | 3.9 | Same | 10.8 | 20.2 |
| Faster | settings | New block sheet: open | Not touched | 4.3 | 5.5 | 1.2 | 0 of 70 | 0 of 5 | 3.5 | 4.2 | Same | 4.3 | 7.3 |
| Faster | exercises | Exercise profile with Across gyms: open | #164, #169 | 4.3 | 5.6 | 1.2 | 0 of 80 | 0 of 5 | 4.4 | 4.5 | Same | 4.7 | 5.2 |
| Faster | history | History: restore a workout, to the Workout tab | Test fixed, #162, #164, #169, #170 | 4.3 | 4.7 | 1.1 | 0 of 192 | 0 of 5 | 4.0 | 4.5 | Same | 3.0 | 3.4 |
| Faster | settings | Rest settings: to Timer, the default rest grows in | Not touched | 4.3 | 5.4 | 1.3 | 0 of 105 | 0 of 5 | 5.0 | 5.2 | Same | 7.4 | 7.8 |
| Faster | start | Notice: Undo | #164, #170 | 4.2 | 5.2 | 1.0 | 0 of 22 | 0 of 5 | 3.9 | 4.3 | Same | 2.0 | 2.9 |
| Faster | edit workout | Edit workout, started sheet: open | #164, #169 | 4.2 | 5.4 | 1.0 | 0 of 75 | 0 of 5 | 4.1 | 4.3 | Same | 7.2 | 8.9 |
| Faster | exercise page | Exercise page: the set before opens again | #162, #164, #169, #170 | 4.1 | 4.9 | 3.4 | 0 of 86 | 0 of 5 | 4.1 | 4.6 | Same | 14.9 | 18.8 |
| Faster | number entry | Keypad with ruler: the ruler flung | #169, #170 | 4.1 | 6.0 | 1.2 | 0 of 476 | 0 of 5 | 3.9 | 4.1 | Same | 6.3 | 6.6 |
| Faster | records | Save workout with a PR: back to Start | New, #169 | 4.1 | 5.6 | 1.1 | 0 of 101 | 0 of 5 | - | - | New | 4.8 | 5.7 |
| Faster | overview | Save workout: back to Start | Test fixed, #164, #169, #170 | 4.1 | 4.6 | 1.1 | 0 of 101 | 0 of 5 | 3.0 | 3.1 | Slower | 5.0 | 5.1 |
| Faster | edit workout | Edit workout: a set opens | #164, #169 | 4.0 | 4.3 | 2.1 | 0 of 75 | 0 of 5 | 3.7 | 4.0 | Same | 4.4 | 4.8 |
| Faster | settings | Backup and export page: open | #164 | 4.0 | 5.0 | 1.2 | 0 of 80 | 0 of 5 | 3.6 | 3.7 | Same | 5.3 | 5.7 |
| Faster | history | Calendar sheet: open | #162 | 4.0 | 4.8 | 0.9 | 0 of 79 | 0 of 5 | 3.8 | 4.6 | Same | 4.9 | 5.3 |
| Faster | superset | Workout overview: a superset held and moved to the top | New, #170 | 4.0 | 4.5 | 1.1 | 0 of 504 | 0 of 5 | - | - | New | 5.3 | 6.2 |
| Faster | splits | Splits: a day held and moved up one, unsaved strip in | #162, #164 | 4.0 | 4.8 | 1.2 | 0 of 430 | 0 of 5 | 4.0 | 4.3 | Same | 7.0 | 7.7 |
| Sometimes | shell | tab glow dragged across the bar and let go | Not touched | 4.0 | 10.8 | 1.0 | 1 of 411 | 1 of 5 | 5.0 | 5.6 | Same | 5.7 | 8.1 |
| Faster | history | History search: a letter typed (2nd) | Test fixed | 3.8 | 4.0 | 3.8 | 0 of 5 | 0 of 5 | 3.9 | 4.2 | Same | 1.3 | 1.4 |
| Faster | splits | Splits: a day swiped away | #162, #164 | 3.8 | 4.6 | 1.3 | 0 of 231 | 0 of 5 | 3.0 | 3.5 | Same | 7.3 | 7.9 |
| Sometimes | feed | Graph page: fling down | #164 | 3.8 | 6.4 | 2.6 | 1 of 683 | 1 of 5 | 3.8 | 4.1 | Same | 2.6 | 2.9 |
| Sometimes | day editor | Set target sheet: keypad slides in | #164 | 3.8 | 6.3 | 1.4 | 1 of 80 | 1 of 5 | 3.7 | 6.5 | Same | 6.3 | 6.5 |
| Faster | number entry | Keypad with ruler: slides in | #169, #170 | 3.8 | 5.4 | 1.3 | 0 of 94 | 0 of 5 | 3.5 | 4.0 | Same | 5.6 | 5.7 |
| Faster | feed | Feed graphs: range to 3M | #164, #165 | 3.8 | 4.0 | 1.4 | 0 of 110 | 0 of 5 | 3.7 | 4.2 | Same | 5.7 | 5.8 |
| Sometimes | overview | Exercise picker: search focused, keyboard up | #164 | 3.7 | 6.7 | 2.2 | 1 of 142 | 1 of 5 | 3.8 | 5.7 | Same | 5.5 | 14.8 |
| Faster | splits | New split sheet: open | Not touched | 3.7 | 3.9 | 1.0 | 0 of 79 | 0 of 5 | 4.8 | 4.8 | Same | 5.5 | 6.6 |
| Faster | settings | Gyms page: open | #164 | 3.7 | 4.6 | 1.2 | 0 of 80 | 0 of 5 | 4.0 | 4.5 | Same | 4.9 | 4.9 |
| Faster | shell | switch to the Feed tab | #164, #169 | 3.7 | 4.0 | 1.2 | 0 of 86 | 0 of 2 | 3.3 | 3.3 | - | 6.7 | 10.3 |
| Faster | exercises | Exercise profile: open | #164, #169 | 3.6 | 4.9 | 1.2 | 0 of 80 | 0 of 5 | 3.6 | 4.7 | Same | 3.9 | 5.3 |
| Faster | exercise page | Exercise page: rate a set | #162, #164, #169, #170 | 3.6 | 4.5 | 1.2 | 0 of 123 | 0 of 5 | 3.3 | 4.5 | Same | 5.6 | 6.3 |
| Faster | settings | Rep target sheet: open | Not touched | 3.6 | 4.1 | 1.2 | 0 of 70 | 0 of 5 | 3.8 | 4.7 | Same | 6.9 | 7.8 |
| Faster | edit workout | Edit workout: first change, save bar slides up | #164, #169 | 3.5 | 4.0 | 1.5 | 0 of 105 | 0 of 5 | 3.6 | 4.2 | Same | 2.5 | 3.0 |
| Faster | shell | switch to the History tab | #169 | 3.5 | 3.5 | 1.2 | 0 of 72 | 0 of 2 | 3.7 | 3.7 | - | 5.3 | 5.5 |
| Faster | overview | Workout overview: an exercise held and moved up two | #164, #169, #170 | 3.5 | 4.7 | 1.1 | 0 of 508 | 0 of 5 | 3.6 | 4.6 | Same | 5.0 | 5.2 |
| Faster | hold | Hold: the clock fills the screen | #169, #170 | 3.5 | 4.4 | 1.1 | 0 of 103 | 0 of 5 | 3.4 | 4.2 | Same | 6.8 | 6.9 |
| Faster | settings | Settings page: close | #168 | 3.5 | 4.0 | 1.1 | 0 of 65 | 0 of 5 | 2.8 | 3.2 | Same | 4.6 | 4.6 |
| Faster | hold | Hold: a 5 second step | #169, #170 | 3.5 | 4.6 | 1.4 | 0 of 110 | 0 of 5 | 3.4 | 3.5 | Same | 5.9 | 6.3 |
| Faster | number entry | Keypad with ruler: Next, to the reps | #169, #170 | 3.5 | 3.9 | 1.4 | 0 of 81 | 0 of 5 | 3.3 | 3.4 | Same | 3.2 | 4.4 |
| Faster | edit workout | Edit workout: set switched to a warm-up | #164, #169 | 3.5 | 3.9 | 3.5 | 0 of 5 | 0 of 5 | 3.2 | 3.4 | Same | 1.2 | 1.7 |
| Faster | shell | first open of the Feed tab | Test fixed, #164, #169 | 3.5 | 4.1 | 1.2 | 0 of 128 | 0 of 3 | 3.8 | 3.9 | - | 6.6 | 6.6 |
| Faster | swap | Gym factor sheet: open | Not touched | 3.4 | 3.8 | 1.0 | 0 of 89 | 0 of 5 | 3.3 | 3.9 | Same | 6.3 | 6.6 |
| Faster | splits | Splits: a removed day restored | #162, #164 | 3.4 | 3.7 | 1.3 | 0 of 82 | 0 of 5 | 2.7 | 3.0 | Same | 7.3 | 8.2 |
| Faster | number entry | Keypad with ruler: the ruler dragged | #169, #170 | 3.4 | 4.8 | 1.2 | 0 of 521 | 0 of 5 | 4.6 | 4.9 | Same | 5.8 | 7.4 |
| Faster | feed | Graph page: fling up | #164 | 3.4 | 4.0 | 2.3 | 0 of 637 | 0 of 5 | 3.5 | 3.7 | Same | 2.6 | 2.8 |
| Faster | edit workout | Edit workout: another set opens, the first folds | #164, #169 | 3.4 | 4.5 | 2.4 | 0 of 75 | 0 of 5 | 3.8 | 4.1 | Same | 5.2 | 5.5 |
| Faster | number entry | Keypad with ruler: a digit typed | #169, #170 | 3.3 | 3.5 | 1.9 | 0 of 10 | 0 of 5 | 3.3 | 3.6 | Same | 2.2 | 2.4 |
| Faster | start | Start view: another split shown | #162, #170 | 3.3 | 3.7 | 1.2 | 0 of 129 | 0 of 5 | 3.0 | 3.2 | Same | 5.0 | 5.5 |
| Faster | number entry | Keypad with steppers: a step | #167, #169, #170 | 3.2 | 5.5 | 2.1 | 0 of 85 | 0 of 5 | 3.3 | 4.4 | Same | 5.3 | 5.3 |
| Faster | start | Start view: another day opens (Legs) | #162, #170 | 3.2 | 3.4 | 1.2 | 0 of 135 | 0 of 5 | 2.9 | 3.0 | Same | 4.3 | 4.5 |
| Faster | exercises | Exercises search: focused, keyboard up | #162, #168 | 3.2 | 5.4 | 1.5 | 0 of 141 | 0 of 5 | 2.9 | 4.9 | Same | 17.9 | 20.3 |
| Faster | records | Past workout page with a PR: open | New, #169 | 3.2 | 3.6 | 1.1 | 0 of 79 | 0 of 5 | - | - | New | 5.1 | 5.5 |
| Faster | history | Discard workout: confirmed, back to Start | Never measured | 3.2 | 3.6 | 1.1 | 0 of 104 | 0 of 5 | 3.3 | 4.0 | Same | 2.3 | 2.4 |
| Faster | number entry | Keypad with steppers: the handle dragged up and down | #167, #169, #170 | 3.2 | 3.9 | 1.0 | 0 of 469 | 0 of 5 | 3.0 | 3.7 | Same | 5.8 | 6.8 |
| Faster | edit workout | Edit workout: a set swiped away | #162, #164, #169 | 3.2 | 3.3 | 1.3 | 0 of 201 | 0 of 5 | 3.3 | 3.4 | Same | 2.8 | 3.3 |
| Faster | edit workout | Edit workout: Undo | #164, #169 | 3.2 | 3.6 | 1.5 | 0 of 85 | 0 of 5 | 3.2 | 6.5 | Same | 2.2 | 3.1 |
| Faster | edit workout | Edit workout: a keypad step | #164, #169 | 3.2 | 4.4 | 1.2 | 0 of 75 | 0 of 5 | 2.6 | 2.9 | Same | 2.1 | 3.1 |
| Faster | start | Start view: another day opens (Pull) | #162, #170 | 3.2 | 3.6 | 1.1 | 0 of 122 | 0 of 5 | 3.4 | 3.9 | Same | 4.7 | 5.9 |
| Faster | feed | Progression page: open | #164 | 3.1 | 3.2 | 1.1 | 0 of 79 | 0 of 5 | 3.2 | 3.8 | Same | 2.0 | 2.4 |
| Faster | number entry | Keypad with steppers: + held, steps repeat | #167, #169, #170 | 3.1 | 3.2 | 1.2 | 0 of 470 | 0 of 5 | 3.1 | 3.2 | Same | 5.5 | 6.7 |
| Faster | day editor | Movement picker: close | Not touched | 3.0 | 3.7 | 1.2 | 0 of 65 | 0 of 5 | 2.8 | 2.9 | Same | 4.6 | 4.7 |
| Faster | number entry | Phone keyboard: + beside the open set | #169, #170 | 3.0 | 3.7 | 2.0 | 0 of 80 | 0 of 5 | 2.7 | 2.8 | Same | 4.2 | 4.6 |
| Faster | day editor | Movement picker: fling up | Not touched | 3.0 | 4.0 | 1.2 | 0 of 584 | 0 of 5 | 1.8 | 1.9 | Same | 7.4 | 8.5 |
| Faster | shell | switch to the Exercises tab | #162, #168 | 3.0 | 3.1 | 1.3 | 0 of 72 | 0 of 2 | 2.9 | 2.9 | - | 5.0 | 6.4 |
| Faster | feed | Edit graph sheet: open | #164 | 3.0 | 3.5 | 1.0 | 0 of 69 | 0 of 5 | 3.2 | 3.4 | Same | 6.3 | 9.9 |
| Faster | splits | Splits: Undo, the strip leaves | #162, #164 | 3.0 | 3.5 | 1.2 | 0 of 89 | 0 of 5 | 2.9 | 3.2 | Same | 5.9 | 6.9 |
| Faster | history | History filters: a handle dragged on the length histogram | #162 | 3.0 | 3.0 | 1.4 | 0 of 294 | 0 of 5 | 2.9 | 3.0 | Same | 4.5 | 5.4 |
| Faster | overview | Exercise picker: a letter typed (1st) | Test fixed, #164 | 3.0 | 3.5 | 1.1 | 0 of 18 | 0 of 5 | 2.6 | 2.7 | Same | 3.0 | 5.4 |
| Faster | history | History: show earlier workouts | #169 | 3.0 | 3.1 | 1.5 | 0 of 6 | 0 of 3 | 3.1 | 3.4 | - | 0.9 | 0.9 |
| Faster | splits | Share split sheet: open | Not touched | 3.0 | 3.9 | 1.2 | 0 of 70 | 0 of 5 | 3.5 | 3.5 | Same | 8.4 | 11.4 |
| Faster | history | Calendar: glide back to this month | #162 | 2.9 | 3.2 | 1.1 | 0 of 80 | 0 of 5 | 2.9 | 3.8 | Same | 3.9 | 4.0 |
| Faster | edit workout | Edit workout: keypad slides out | #164, #169 | 2.9 | 3.5 | 1.2 | 0 of 84 | 0 of 5 | 2.9 | 3.0 | Same | 2.4 | 2.6 |
| Faster | history | History search results: fling down | Not touched | 2.9 | 3.4 | 1.3 | 0 of 685 | 0 of 5 | 2.2 | 4.3 | Same | 2.8 | 2.9 |
| Faster | number entry | Keypad with steppers: Next, to the reps | #167, #169, #170 | 2.9 | 3.7 | 1.3 | 0 of 92 | 0 of 5 | 3.6 | 4.1 | Same | 3.7 | 4.5 |
| Faster | number entry | Keypad with steppers: a digit typed | #167, #169, #170 | 2.9 | 3.1 | 1.1 | 0 of 16 | 0 of 5 | 2.8 | 2.9 | Same | 1.8 | 2.7 |
| Faster | history | switch to the History tab with a workout to restore | Test fixed, #169 | 2.9 | 4.7 | 1.0 | 0 of 178 | 0 of 5 | 2.4 | 2.7 | Same | 2.4 | 2.5 |
| Faster | overview | Exercise picker: a letter typed (2nd) | Test fixed, #164 | 2.9 | 3.1 | 2.9 | 0 of 5 | 0 of 5 | 2.5 | 2.7 | Same | 1.3 | 3.0 |
| Sometimes | superset editor | Split day editor: a superset held and moved up one | New, #170 | 2.9 | 7.5 | 1.1 | 1 of 391 | 1 of 5 | - | - | New | 4.9 | 5.7 |
| Faster | overview | Workout: gym changed, last times convert | #164, #169, #170 | 2.8 | 3.2 | 1.0 | 0 of 80 | 0 of 5 | 2.5 | 2.6 | Same | 3.5 | 4.6 |
| Faster | records | Edit workout: the PR set turned into a warm-up, the mark moves | New, #169 | 2.8 | 3.2 | 1.3 | 0 of 109 | 0 of 5 | - | - | New | 5.5 | 5.9 |
| Faster | overview | Exercise picker: a letter typed (3rd) | Test fixed, #164 | 2.8 | 3.1 | 1.2 | 0 of 15 | 0 of 5 | 2.1 | 2.1 | Same | 1.8 | 4.3 |
| Faster | settings | Rest settings page: open | Not touched | 2.8 | 2.9 | 1.2 | 0 of 80 | 0 of 5 | 2.7 | 3.0 | Same | 5.0 | 5.1 |
| Faster | hold | Hold: full screen, counting through its target, 7 s | #169, #170 | 2.8 | 2.9 | 1.1 | 0 of 1579 | 0 of 5 | 2.5 | 4.9 | Same | 7.5 | 9.7 |
| Faster | start | Start view: another day opens (Push) | #162, #170 | 2.7 | 2.9 | 1.2 | 0 of 75 | 0 of 5 | 2.4 | 2.6 | Same | 4.6 | 5.5 |
| Faster | settings | Training block page: open | Not touched | 2.7 | 3.0 | 1.2 | 0 of 80 | 0 of 5 | 2.8 | 4.1 | Same | 4.6 | 5.0 |
| Faster | history | Calendar: swipe to the month before (first) | #162 | 2.7 | 4.4 | 1.1 | 0 of 233 | 0 of 5 | 2.4 | 2.6 | Same | 4.1 | 4.8 |
| Faster | feed | Graph page: read the chart with a finger | #164, #165 | 2.7 | 3.0 | 0.9 | 0 of 155 | 0 of 5 | 2.6 | 3.0 | Same | 2.0 | 2.2 |
| Faster | day editor | Set target sheet: keypad slides out | #164 | 2.7 | 5.5 | 1.3 | 0 of 83 | 0 of 5 | 2.3 | 2.5 | Same | 5.1 | 6.1 |
| Faster | exercises | Exercises search: a letter typed (3rd) | Test fixed, #162, #168 | 2.7 | 2.9 | 2.7 | 0 of 5 | 0 of 5 | 2.5 | 3.0 | Same | 1.7 | 2.6 |
| Sometimes | exercises | New exercise page: fling down | #164, #168 | 2.6 | 8.3 | 1.2 | 1 of 506 | 1 of 5 | 1.9 | 2.0 | Same | 5.8 | 6.7 |
| Faster | edit workout | Edit workout, gym sheet: open | #164 | 2.6 | 2.7 | 1.0 | 0 of 75 | 0 of 5 | 2.6 | 3.7 | Same | 5.1 | 7.9 |
| Faster | number entry | Keypad with ruler: flicked down | #169, #170 | 2.6 | 5.7 | 1.2 | 0 of 148 | 0 of 5 | 2.7 | 4.8 | Same | 4.6 | 5.2 |
| Faster | feed | Add graph sheet: open | #164 | 2.6 | 3.1 | 1.0 | 0 of 69 | 0 of 5 | 2.9 | 4.3 | Same | 5.1 | 5.1 |
| Faster | day editor | Split day editor: close | #162, #164, #170 | 2.6 | 2.9 | 1.2 | 0 of 65 | 0 of 5 | 2.1 | 2.3 | Same | 4.1 | 4.9 |
| Faster | feed | Graph page (1RM PR): read the chart with a finger | #164, #165 | 2.6 | 4.4 | 0.8 | 0 of 154 | 0 of 5 | 2.7 | 5.0 | Same | 1.9 | 2.2 |
| Faster | history | History filters: a split let go | #162 | 2.5 | 3.3 | 1.4 | 0 of 44 | 0 of 5 | 2.5 | 2.9 | Same | 2.3 | 2.6 |
| Faster | records | PR: the digit that beats the best, "over your best" comes in | New, #169 | 2.5 | 2.7 | 0.9 | 0 of 44 | 0 of 5 | - | - | New | 4.7 | 5.0 |
| Faster | history | History search: a letter typed (4th) | Test fixed | 2.5 | 3.2 | 2.5 | 0 of 5 | 0 of 5 | 1.8 | 2.2 | Same | 0.8 | 1.6 |
| Faster | records | Finish sheet with a PR: open | New, #169 | 2.5 | 3.2 | 1.1 | 0 of 83 | 0 of 5 | - | - | New | 4.8 | 7.5 |
| Faster | number entry | Keypad with steppers: flicked down | #167, #169, #170 | 2.5 | 3.0 | 1.2 | 0 of 149 | 0 of 5 | 2.3 | 2.9 | Same | 3.5 | 4.8 |
| Faster | superset editor | Superset rest sheet: open | New, #170 | 2.5 | 5.1 | 1.1 | 0 of 70 | 0 of 5 | - | - | New | 7.6 | 17.0 |
| Sometimes | history | Calendar: drag slowly to the month before | #162 | 2.5 | 9.4 | 0.8 | 1 of 402 | 1 of 5 | 2.5 | 2.6 | Same | 3.1 | 3.2 |
| Faster | start | Finish with nothing logged: back to Start, the notice in | #164, #170 | 2.5 | 2.7 | 1.1 | 0 of 85 | 0 of 5 | 2.6 | 2.7 | Same | 4.1 | 4.5 |
| Faster | edit workout | Edit workout: rate a set | #164, #169 | 2.5 | 3.4 | 1.9 | 0 of 54 | 0 of 5 | 2.6 | 2.8 | Same | 2.3 | 2.3 |
| Faster | day editor | Movement picker: one ticked | Not touched | 2.5 | 2.6 | 1.4 | 0 of 75 | 0 of 5 | 2.2 | 2.3 | Same | 4.9 | 5.8 |
| Faster | overview | Exercise picker: every muscle group again | New, #164 | 2.4 | 2.6 | 2.4 | 0 of 5 | 0 of 5 | - | - | New | 4.1 | 4.4 |
| Faster | number entry | Keypad with ruler: slides out | #169, #170 | 2.4 | 2.9 | 1.4 | 0 of 91 | 0 of 5 | 2.8 | 2.9 | Same | 5.2 | 5.7 |
| Faster | start | Train from sheet: open | #162, #170 | 2.4 | 3.2 | 1.1 | 0 of 70 | 0 of 5 | 2.6 | 2.8 | Same | 6.4 | 7.3 |
| Faster | history | History filters: a split picked | #162 | 2.4 | 3.0 | 1.3 | 0 of 44 | 0 of 5 | 2.5 | 3.6 | Same | 2.6 | 2.6 |
| Faster | splits | Splits: fling down | #162, #164 | 2.4 | 4.2 | 1.1 | 0 of 507 | 0 of 5 | 1.8 | 2.2 | Same | 5.8 | 7.0 |
| Faster | feed | Graph page (volume): read the chart with a finger | #164, #165 | 2.4 | 2.5 | 1.1 | 0 of 110 | 0 of 5 | 2.6 | 3.5 | Same | 2.2 | 2.4 |
| Faster | feed | Graph page: slow scroll | #164 | 2.4 | 3.1 | 1.6 | 0 of 203 | 0 of 5 | 2.6 | 4.0 | Same | 2.9 | 3.3 |
| Faster | edit workout | Delete workout sheet: open | #164, #169 | 2.4 | 2.9 | 0.9 | 0 of 70 | 0 of 5 | 2.3 | 2.6 | Same | 6.3 | 6.7 |
| Faster | start | Gym sheet: open | #164 | 2.4 | 2.5 | 1.0 | 0 of 68 | 0 of 5 | 2.4 | 2.6 | Same | 7.3 | 8.2 |
| Faster | history | History filters: fling down | #162 | 2.3 | 3.4 | 1.1 | 0 of 505 | 0 of 5 | 2.0 | 2.6 | Same | 4.0 | 4.4 |
| Faster | splits | Review changes sheet: open | #164 | 2.3 | 2.9 | 1.2 | 0 of 69 | 0 of 5 | 2.3 | 2.8 | Same | 4.5 | 5.2 |
| Faster | exercises | Edit exercise page: fling down | #164, #168 | 2.3 | 4.6 | 1.3 | 0 of 507 | 0 of 5 | 2.8 | 4.2 | Same | 4.9 | 5.4 |
| Faster | day editor | Rest sheet: open | #162 | 2.3 | 4.2 | 1.1 | 0 of 70 | 0 of 5 | 2.6 | 2.6 | Same | 7.5 | 9.7 |
| Faster | overview | Exercise picker: a muscle group picked | New, #164 | 2.3 | 2.6 | 1.2 | 0 of 15 | 0 of 5 | - | - | New | 2.8 | 4.3 |
| Faster | superset editor | Superset rest sheet: close | New, #170 | 2.3 | 2.7 | 1.2 | 0 of 70 | 0 of 5 | - | - | New | 6.0 | 6.4 |
| Faster | exercises | Exercise profile: every PR shown | New, #169 | 2.2 | 2.5 | 1.5 | 0 of 105 | 0 of 5 | - | - | New | 6.9 | 8.8 |
| Faster | settings | Edit gym sheet: keyboard down | #164 | 2.2 | 4.6 | 1.5 | 0 of 95 | 0 of 5 | 2.2 | 5.1 | Same | 3.3 | 4.4 |
| Faster | history | Calendar: swipe to the month before (second) | #162 | 2.2 | 2.4 | 1.1 | 0 of 232 | 0 of 5 | 2.2 | 3.6 | Same | 5.2 | 5.2 |
| Faster | day editor | Rest sheet: close | #162 | 2.2 | 2.5 | 1.2 | 0 of 74 | 0 of 5 | 2.1 | 3.6 | Same | 5.7 | 5.8 |
| Faster | exercises | New exercise page: fling up | #164, #168 | 2.2 | 2.4 | 1.1 | 0 of 589 | 0 of 5 | 2.2 | 2.7 | Same | 7.4 | 7.8 |
| Faster | overview | Exercise picker: fling up | #164 | 2.2 | 3.8 | 1.1 | 0 of 662 | 0 of 5 | 1.7 | 2.1 | Same | 5.7 | 6.6 |
| Faster | exercises | Edit exercise page: fling up | #164, #168 | 2.2 | 3.4 | 1.2 | 0 of 588 | 0 of 5 | 2.3 | 2.7 | Same | 6.7 | 7.3 |
| Faster | overview | Workout overview: an exercise swiped again, the sheet asks | #162, #164, #169, #170 | 2.2 | 3.1 | 1.2 | 0 of 150 | 0 of 5 | 2.7 | 3.0 | Same | 4.8 | 5.7 |
| Faster | history | History search: a letter typed (3rd) | Test fixed | 2.2 | 2.5 | 2.2 | 0 of 5 | 0 of 5 | 1.9 | 2.2 | Same | 0.8 | 1.4 |
| Faster | overview | Workout gym sheet: open | #164 | 2.1 | 2.2 | 1.1 | 0 of 82 | 0 of 5 | 2.4 | 2.7 | Same | 7.1 | 7.8 |
| Faster | number entry | Keypad with steppers: slides out | #167, #169, #170 | 2.1 | 2.6 | 1.4 | 0 of 89 | 0 of 5 | 2.2 | 2.6 | Same | 5.2 | 6.1 |
| Faster | splits | Split menu: open | #164 | 2.1 | 2.3 | 1.0 | 0 of 50 | 0 of 5 | 1.9 | 2.2 | Same | 5.8 | 7.8 |
| Faster | start | Gym sheet: Add a gym, keyboard up | #164 | 2.1 | 2.9 | 1.1 | 0 of 74 | 0 of 5 | 2.7 | 2.8 | Same | 5.2 | 5.4 |
| Faster | edit workout | Edit workout discard sheet: open | #164, #169 | 2.1 | 2.5 | 0.8 | 0 of 70 | 0 of 5 | 1.9 | 2.0 | Same | 4.7 | 4.7 |
| Faster | hold | Hold: the keypad leaves | #169, #170 | 2.1 | 2.3 | 1.3 | 0 of 83 | 0 of 5 | 2.5 | 2.6 | Same | 4.8 | 4.9 |
| Faster | overview | Workout menu: open | #164 | 2.1 | 3.5 | 1.0 | 0 of 50 | 0 of 5 | 1.8 | 2.0 | Same | 6.5 | 7.4 |
| Faster | exercises | New exercise page: slow scroll | #164, #168 | 2.1 | 2.8 | 1.2 | 0 of 205 | 0 of 5 | 2.1 | 5.8 | Same | 4.7 | 4.8 |
| Faster | shell | switch to the Workout tab | #162, #164, #169, #170 | 2.0 | 2.1 | 1.2 | 0 of 72 | 0 of 2 | 2.9 | 2.9 | - | 6.0 | 6.8 |
| Faster | edit workout | Edit workout menu: open | #164 | 2.0 | 2.5 | 0.9 | 0 of 50 | 0 of 5 | 1.9 | 2.2 | Same | 3.0 | 3.1 |
| Faster | swap | Choose exercise page: another one picked | #164, #170 | 2.0 | 2.3 | 1.3 | 0 of 75 | 0 of 5 | 2.0 | 2.1 | Same | 5.1 | 5.2 |
| Faster | feed | Graph page: close | #164 | 2.0 | 2.6 | 1.0 | 0 of 65 | 0 of 5 | 2.6 | 3.2 | Same | 2.0 | 2.2 |
| Faster | exercises | Exercise profile: fling down | #164, #169 | 2.0 | 5.6 | 1.0 | 0 of 507 | 0 of 5 | 1.4 | 2.2 | Same | 8.7 | 9.6 |
| Faster | overview | Workout overview: the exercise removed, its row closes | #164, #169, #170 | 2.0 | 2.4 | 1.3 | 0 of 89 | 0 of 5 | 2.5 | 2.6 | Same | 5.9 | 7.0 |
| Faster | day editor | Set target sheet: close | #164 | 2.0 | 2.1 | 1.2 | 0 of 70 | 0 of 5 | 1.8 | 1.8 | Same | 3.1 | 4.8 |
| Faster | exercises | Exercise profile: close | #164, #169 | 2.0 | 3.7 | 1.1 | 0 of 65 | 0 of 5 | 1.6 | 2.5 | Same | 4.8 | 5.0 |
| Faster | superset | Superset menu: open | New, #170 | 2.0 | 2.6 | 1.0 | 0 of 59 | 0 of 5 | - | - | New | 6.5 | 7.9 |
| Faster | overview | Finish sheet: open | #164, #169 | 2.0 | 2.4 | 1.1 | 0 of 85 | 0 of 5 | 2.1 | 2.1 | Same | 5.3 | 7.1 |
| Faster | splits | Split QR page: close | Not touched | 2.0 | 2.6 | 1.1 | 0 of 65 | 0 of 5 | 1.5 | 1.5 | Same | 5.1 | 7.8 |
| Faster | edit workout | Edit workout page: fling up | #164, #169 | 2.0 | 2.5 | 0.9 | 0 of 581 | 0 of 5 | 1.4 | 1.5 | Same | 3.2 | 3.8 |
| Faster | history | History search results: fling up | Not touched | 2.0 | 4.4 | 1.2 | 0 of 722 | 0 of 5 | 2.5 | 5.5 | Same | 3.8 | 4.6 |
| Faster | exercises | Exercises (Movement): fling up | New, #168 | 2.0 | 3.8 | 1.1 | 0 of 589 | 0 of 5 | - | - | New | 6.6 | 7.8 |
| Faster | overview | Discard workout sheet: open | #164 | 2.0 | 2.4 | 1.0 | 0 of 79 | 0 of 5 | 1.8 | 2.0 | Same | 5.6 | 7.3 |
| Faster | number entry | Keypad with ruler: dragged a little and let go, settles back | #169, #170 | 2.0 | 3.1 | 1.0 | 0 of 200 | 0 of 5 | 1.6 | 2.1 | Same | 7.2 | 7.3 |
| Faster | past workout | Past workout: fold an exercise | #164, #169 | 2.0 | 2.1 | 1.3 | 0 of 74 | 0 of 5 | 1.8 | 2.0 | Same | 3.5 | 4.6 |
| Faster | history | History: fling down | #169 | 1.9 | 2.5 | 1.2 | 0 of 682 | 0 of 5 | 2.0 | 2.4 | Same | 2.6 | 3.6 |
| Faster | feed | Graph exercise picker: fling down | #164 | 1.9 | 2.0 | 1.1 | 0 of 678 | 0 of 5 | 1.7 | 9.4 | Same | 2.6 | 2.8 |
| Faster | superset editor | Split day editor, exercise menu: open | New, #170 | 1.9 | 2.3 | 1.2 | 0 of 49 | 0 of 5 | - | - | New | 7.0 | 7.3 |
| Faster | edit workout | Exercise picker (Edit workout): close | #164 | 1.9 | 2.1 | 1.0 | 0 of 64 | 0 of 5 | 1.9 | 2.3 | Same | 2.1 | 2.2 |
| Faster | overview | Exercise picker: fling down | #164 | 1.9 | 2.0 | 1.2 | 0 of 672 | 0 of 5 | 1.8 | 2.7 | Same | 4.8 | 6.0 |
| Faster | splits | Delete split sheet: open | #162, #164 | 1.9 | 2.1 | 1.2 | 0 of 69 | 0 of 5 | 1.7 | 2.0 | Same | 7.2 | 8.8 |
| Faster | edit workout | Edit workout: a set swiped open on Delete | #162, #164, #169 | 1.9 | 2.0 | 1.3 | 0 of 132 | 0 of 5 | 1.7 | 1.7 | Same | 2.7 | 3.0 |
| Faster | history | History: fling up | #169 | 1.9 | 2.4 | 1.1 | 0 of 644 | 0 of 5 | 1.7 | 1.8 | Same | 2.7 | 3.2 |
| Faster | records | Past workout with a PR: unfold the exercise | New, #169 | 1.9 | 2.0 | 1.2 | 0 of 79 | 0 of 5 | - | - | New | 9.6 | 12.9 |
| Faster | exercises | Movement page: close | New, #168 | 1.9 | 1.9 | 1.2 | 0 of 65 | 0 of 5 | - | - | New | 2.7 | 4.1 |
| Faster | exercises | Edit exercise page: slow scroll | #164, #168 | 1.9 | 2.0 | 1.2 | 0 of 203 | 0 of 5 | 1.7 | 1.7 | Same | 4.1 | 4.6 |
| Faster | splits | Delete split sheet: close | #162, #164 | 1.9 | 1.9 | 1.1 | 0 of 74 | 0 of 5 | 1.6 | 1.7 | Same | 2.9 | 5.1 |
| Faster | past workout | Past workout: unfold an exercise | #164, #169 | 1.9 | 2.3 | 1.3 | 0 of 74 | 0 of 5 | 1.7 | 1.7 | Same | 4.0 | 4.4 |
| Faster | day editor | Movement picker: fling down | Not touched | 1.9 | 2.5 | 1.1 | 0 of 503 | 0 of 5 | 1.9 | 4.0 | Same | 5.7 | 6.7 |
| Sometimes | day editor | Split day editor: an exercise swiped open on Delete | #162, #164, #170 | 1.8 | 16.0 | 1.4 | 1 of 127 | 1 of 5 | 1.7 | 2.0 | Same | 6.9 | 7.1 |
| Faster | overview | Workout overview: an exercise swiped open on Delete | #162, #164, #169, #170 | 1.8 | 2.0 | 1.2 | 0 of 142 | 0 of 5 | 1.5 | 2.0 | Same | 4.7 | 5.0 |
| Faster | shell | switch to the Splits tab | #162, #164 | 1.8 | 2.0 | 1.3 | 0 of 72 | 0 of 2 | 1.5 | 1.5 | - | 5.1 | 6.6 |
| Faster | superset | Superset page (list): fling up | New, #170 | 1.8 | 3.8 | 1.0 | 0 of 606 | 0 of 5 | - | - | New | 7.3 | 7.6 |
| Faster | exercises | Exercises (Movement): fling down | New, #168 | 1.8 | 2.2 | 1.1 | 0 of 508 | 0 of 5 | - | - | New | 4.9 | 5.7 |
| Faster | swap | Swap menu: open | #164 | 1.8 | 2.1 | 1.1 | 0 of 50 | 0 of 5 | 1.9 | 2.2 | Same | 8.6 | 10.0 |
| Faster | overview | Exercise picker: a letter typed (4th) | Test fixed, #164 | 1.8 | 2.1 | 1.8 | 0 of 5 | 0 of 5 | 1.6 | 1.7 | Same | 1.3 | 1.8 |
| Faster | day editor | Movement picker: slow scroll | Not touched | 1.8 | 3.6 | 1.0 | 0 of 207 | 0 of 5 | 1.9 | 5.2 | Same | 4.5 | 6.4 |
| Faster | exercises | Exercises (Equipment): fling down | #162, #168 | 1.8 | 4.5 | 1.0 | 0 of 509 | 0 of 5 | 1.5 | 2.5 | Same | 5.9 | 6.1 |
| Faster | superset editor | Split day editor, exercise menu: close | New, #170 | 1.8 | 2.1 | 1.3 | 0 of 44 | 0 of 5 | - | - | New | 5.4 | 6.7 |
| Faster | exercises | Exercise group page: close | #162, #168 | 1.8 | 2.0 | 1.1 | 0 of 65 | 0 of 5 | 1.8 | 1.8 | Same | 2.9 | 3.2 |
| Faster | exercises | Exercises (Muscle): fling up | #162, #168 | 1.8 | 3.2 | 1.0 | 0 of 588 | 0 of 5 | 1.4 | 1.5 | Same | 5.9 | 7.3 |
| Faster | feed | Graph page menu: open | #164 | 1.8 | 2.2 | 0.8 | 0 of 50 | 0 of 5 | 1.6 | 1.9 | Same | 3.8 | 5.3 |
| Faster | splits | Split day peek card (mouse hover): out | #162, #164 | 1.8 | 4.7 | 1.3 | 0 of 59 | 0 of 5 | 1.5 | 1.7 | Same | 6.4 | 6.7 |
| Faster | splits | Splits: a day swiped open on Delete | #162, #164 | 1.8 | 2.7 | 1.4 | 0 of 135 | 0 of 5 | 1.6 | 2.2 | Same | 4.9 | 5.7 |
| Faster | splits | Review changes sheet: close | #164 | 1.8 | 1.9 | 1.1 | 0 of 69 | 0 of 5 | 1.2 | 1.4 | Same | 4.2 | 4.5 |
| Faster | splits | Import split page: close | Not touched | 1.8 | 2.3 | 1.2 | 0 of 64 | 0 of 5 | 1.8 | 2.3 | Same | 2.8 | 2.9 |
| Faster | exercise page | Exercise page: close | #162, #164, #169, #170 | 1.8 | 1.9 | 1.1 | 0 of 65 | 0 of 5 | 1.9 | 2.0 | Same | 4.8 | 5.4 |
| Faster | hold | Hold: counting on its row, 2 s | #169, #170 | 1.8 | 1.9 | 1.2 | 0 of 113 | 0 of 5 | 1.7 | 2.0 | Same | 3.3 | 5.0 |
| Faster | records | PR: back to the overview | New, #169 | 1.8 | 2.1 | 1.2 | 0 of 68 | 0 of 5 | - | - | New | 6.9 | 7.4 |
| Faster | history | History filters: fling up | #162 | 1.8 | 4.9 | 0.9 | 0 of 587 | 0 of 5 | 1.6 | 2.1 | Same | 4.3 | 4.8 |
| Faster | exercises | Exercise profile: fling up | #164, #169 | 1.8 | 2.5 | 1.1 | 0 of 587 | 0 of 5 | 1.5 | 1.9 | Same | 6.5 | 7.1 |
| Faster | feed | Feed graphs scope menu: open | Not touched | 1.7 | 2.2 | 0.9 | 0 of 39 | 0 of 5 | 1.9 | 2.3 | Same | 2.4 | 4.8 |
| Faster | exercises | Exercise group page: fling up | #162, #168 | 1.7 | 3.6 | 1.0 | 0 of 593 | 0 of 5 | 1.7 | 2.0 | Same | 5.5 | 7.3 |
| Faster | exercises | Exercise profile with Across gyms: close | #164, #169 | 1.7 | 1.9 | 1.1 | 0 of 65 | 0 of 5 | 1.4 | 1.6 | Same | 4.3 | 4.5 |
| Faster | start | Gym sheet: close (the Add a gym sheet) | #164 | 1.7 | 2.9 | 0.9 | 0 of 70 | 0 of 5 | 1.2 | 2.0 | Same | 3.1 | 4.6 |
| Faster | splits | Split day peek card (mouse hover): in | #162, #164 | 1.7 | 3.7 | 1.2 | 0 of 129 | 0 of 5 | 1.6 | 1.6 | Same | 6.3 | 7.2 |
| Faster | settings | Settings page: fling down | #168 | 1.7 | 5.5 | 1.0 | 0 of 507 | 0 of 5 | 2.1 | 2.2 | Same | 5.4 | 8.5 |
| Faster | exercise page | Remove exercise sheet: open | #162, #164, #169, #170 | 1.7 | 2.3 | 1.1 | 0 of 82 | 0 of 5 | 1.6 | 1.9 | Same | 7.6 | 7.9 |
| Faster | exercise page | Exercise page: a set swiped open on Delete | #162, #164, #169, #170 | 1.7 | 1.8 | 1.2 | 0 of 142 | 0 of 5 | 1.5 | 1.7 | Same | 5.6 | 6.4 |
| Faster | exercises | Exercise profile with Across gyms: fling up | #164, #169 | 1.7 | 1.9 | 1.0 | 0 of 589 | 0 of 5 | 1.7 | 1.8 | Same | 6.7 | 8.8 |
| Faster | day editor | Split day editor: fling up | #162, #164, #170 | 1.7 | 2.4 | 1.0 | 0 of 584 | 0 of 5 | 1.4 | 1.7 | Same | 7.0 | 7.1 |
| Faster | feed | Graph exercise picker: fling up | #164 | 1.7 | 1.8 | 1.0 | 0 of 686 | 0 of 5 | 1.7 | 1.7 | Same | 3.5 | 3.6 |
| Sometimes | exercise page | Exercise page: fling up | #162, #164, #169, #170 | 1.7 | 7.2 | 1.0 | 1 of 602 | 1 of 5 | 1.5 | 5.0 | Same | 5.9 | 6.7 |
| Faster | superset | Superset page (list): fling down | New, #170 | 1.7 | 2.2 | 1.0 | 0 of 516 | 0 of 5 | - | - | New | 6.4 | 6.5 |
| Faster | swap | Exercise page with the gym conversion card: fling up | #164, #170 | 1.7 | 2.3 | 1.0 | 0 of 601 | 0 of 5 | 1.4 | 1.7 | Same | 6.2 | 6.7 |
| Faster | exercise page | Exercise page: fling down | #162, #164, #169, #170 | 1.7 | 3.5 | 1.0 | 0 of 530 | 0 of 5 | 1.6 | 2.8 | Same | 4.6 | 5.1 |
| Faster | number entry | Keypad with steppers: dragged a little and let go, settles back | #167, #169, #170 | 1.7 | 1.8 | 1.0 | 0 of 203 | 0 of 5 | 1.6 | 1.8 | Same | 5.8 | 7.0 |
| Faster | records | Past workout with a PR: fold the exercise | New, #169 | 1.7 | 2.1 | 1.3 | 0 of 74 | 0 of 5 | - | - | New | 7.2 | 8.4 |
| Faster | splits | Splits: fling up | #162, #164 | 1.7 | 2.2 | 1.1 | 0 of 589 | 0 of 5 | 1.4 | 2.3 | Same | 6.5 | 7.8 |
| Faster | day editor | Split day editor: fling down | #162, #164, #170 | 1.7 | 2.8 | 1.1 | 0 of 505 | 0 of 5 | 1.4 | 1.6 | Same | 5.8 | 5.9 |
| Faster | settings | Date picker: close | Not touched | 1.7 | 1.8 | 1.2 | 0 of 55 | 0 of 5 | 1.6 | 1.7 | Same | 6.0 | 6.7 |
| Faster | settings | New block sheet: close | Not touched | 1.7 | 2.9 | 1.2 | 0 of 70 | 0 of 5 | 1.5 | 1.6 | Same | 3.2 | 4.8 |
| Faster | edit workout | Edit workout, name sheet: close | #164, #169 | 1.7 | 1.9 | 1.1 | 0 of 69 | 0 of 5 | 1.5 | 1.6 | Same | 2.1 | 2.4 |
| Faster | past workout | Past workout menu: open | #164 | 1.7 | 1.9 | 0.9 | 0 of 50 | 0 of 5 | 1.6 | 1.7 | Same | 2.9 | 3.3 |
| Faster | exercises | New exercise page: close | #164, #168 | 1.7 | 2.1 | 1.2 | 0 of 65 | 0 of 5 | 2.0 | 2.0 | Same | 4.7 | 5.3 |
| Faster | swap | Gym factor sheet: close | Not touched | 1.6 | 1.7 | 1.1 | 0 of 86 | 0 of 5 | 1.4 | 1.6 | Same | 5.0 | 5.0 |
| Faster | feed | Delete graph sheet: open | #164 | 1.6 | 2.9 | 1.0 | 0 of 70 | 0 of 5 | 1.6 | 1.9 | Same | 4.5 | 5.0 |
| Faster | superset | Superset page (list): slow scroll | New, #170 | 1.6 | 1.9 | 0.8 | 0 of 295 | 0 of 5 | - | - | New | 5.1 | 5.9 |
| Faster | settings | Logging sets page: fling down | #170 | 1.6 | 2.4 | 1.1 | 0 of 508 | 0 of 5 | 1.5 | 1.6 | Same | 7.1 | 7.2 |
| Faster | splits | Splits: slow scroll | #162, #164 | 1.6 | 1.8 | 0.8 | 0 of 294 | 0 of 5 | 1.2 | 1.7 | Same | 5.0 | 6.1 |
| Faster | exercises | Exercises (Recent): fling down | #162, #168 | 1.6 | 1.8 | 1.0 | 0 of 506 | 0 of 5 | 1.4 | 1.5 | Same | 7.4 | 7.6 |
| Faster | feed | Feed: fling up | #164, #165, #169 | 1.6 | 1.9 | 0.9 | 0 of 592 | 0 of 5 | 1.5 | 1.5 | Same | 2.7 | 3.2 |
| Faster | settings | Settings page: fling up | #168 | 1.6 | 1.7 | 1.1 | 0 of 591 | 0 of 5 | 1.5 | 1.7 | Same | 6.1 | 7.8 |
| Faster | settings | Rest settings page: close | Not touched | 1.6 | 1.7 | 1.2 | 0 of 65 | 0 of 5 | 1.5 | 2.2 | Same | 4.4 | 5.1 |
| Faster | past workout | Past workout page: fling up | #164, #169 | 1.6 | 1.8 | 0.9 | 0 of 585 | 0 of 5 | 1.2 | 1.3 | Same | 3.7 | 4.9 |
| Faster | settings | Logging sets page: fling up | #170 | 1.6 | 2.1 | 1.1 | 0 of 590 | 0 of 5 | 1.5 | 2.4 | Same | 5.2 | 6.3 |
| Faster | settings | Gyms page: close | #164 | 1.6 | 2.0 | 1.2 | 0 of 65 | 0 of 5 | 1.3 | 1.3 | Same | 3.1 | 4.6 |
| Faster | exercises | Exercise group page: fling down | #162, #168 | 1.6 | 1.8 | 1.0 | 0 of 508 | 0 of 5 | 1.9 | 3.1 | Same | 5.5 | 7.0 |
| Faster | splits | Import split page: fling up | Not touched | 1.6 | 1.9 | 1.0 | 0 of 582 | 0 of 5 | 1.4 | 1.4 | Same | 7.8 | 8.1 |
| Faster | exercise page | Rest timer: runs out | #162, #164, #169, #170 | 1.6 | 2.3 | 1.0 | 0 of 182 | 0 of 5 | 1.4 | 1.8 | Same | 5.4 | 5.6 |
| Faster | swap | Choose exercise page: fling down | #164, #170 | 1.6 | 3.1 | 1.0 | 0 of 504 | 0 of 5 | 1.3 | 1.4 | Same | 6.3 | 6.3 |
| Faster | day editor | Split day menu: open | #164 | 1.6 | 1.7 | 1.1 | 0 of 50 | 0 of 5 | 1.6 | 1.9 | Same | 5.4 | 6.2 |
| Faster | exercise page | Remove exercise sheet: close | #162, #164, #169, #170 | 1.6 | 1.8 | 1.1 | 0 of 71 | 0 of 5 | 1.1 | 1.5 | Same | 4.8 | 5.1 |
| Faster | edit workout | Edit workout page: fling down | #164, #169 | 1.6 | 2.0 | 0.9 | 0 of 504 | 0 of 5 | 1.3 | 1.4 | Same | 2.6 | 3.0 |
| Faster | settings | Logging sets page: close | #170 | 1.6 | 1.7 | 1.2 | 0 of 65 | 0 of 5 | 1.5 | 1.7 | Same | 5.0 | 5.6 |
| Faster | day editor | Split day menu: close | #164 | 1.6 | 1.7 | 1.1 | 0 of 39 | 0 of 5 | 1.5 | 1.8 | Same | 5.0 | 7.3 |
| Faster | exercises | Exercise profile with Across gyms: slow scroll | #164, #169 | 1.6 | 2.0 | 1.1 | 0 of 202 | 0 of 5 | 1.4 | 1.5 | Same | 5.1 | 5.1 |
| Faster | exercises | Exercise profile with Across gyms: fling down | #164, #169 | 1.6 | 1.7 | 1.0 | 0 of 503 | 0 of 5 | 1.4 | 1.4 | Same | 6.8 | 8.0 |
| Faster | swap | Exercise page with the gym conversion card: fling down | #164, #170 | 1.5 | 2.6 | 1.0 | 0 of 503 | 0 of 5 | 1.6 | 1.7 | Same | 5.2 | 5.4 |
| Faster | start | Train from sheet: close | #162, #170 | 1.5 | 1.7 | 1.1 | 0 of 73 | 0 of 5 | 1.2 | 1.2 | Same | 4.5 | 5.7 |
| Faster | splits | New split sheet: fling up | Not touched | 1.5 | 2.6 | 1.0 | 0 of 580 | 0 of 5 | 1.5 | 1.7 | Same | 5.9 | 7.9 |
| Faster | swap | Choose exercise page: fling up | #164, #170 | 1.5 | 5.6 | 1.1 | 0 of 585 | 0 of 5 | 1.6 | 2.2 | Same | 5.4 | 5.6 |
| Faster | splits | Import split page: fling down | Not touched | 1.5 | 1.8 | 1.0 | 0 of 498 | 0 of 5 | 1.3 | 1.7 | Same | 5.3 | 5.4 |
| Faster | swap | Exercise page with the gym conversion card: slow scroll | #164, #170 | 1.5 | 2.5 | 0.6 | 0 of 299 | 0 of 5 | 1.5 | 1.6 | Same | 5.9 | 8.2 |
| Faster | start | Start view: fling up | #162, #170 | 1.5 | 1.8 | 1.0 | 0 of 590 | 0 of 5 | 1.4 | 3.7 | Same | 5.2 | 5.3 |
| Faster | superset | Superset menu: close | New, #170 | 1.5 | 2.7 | 1.0 | 0 of 55 | 0 of 5 | - | - | New | 6.0 | 6.9 |
| Faster | feed | Progression page: fling down | #164 | 1.5 | 1.9 | 0.9 | 0 of 500 | 0 of 5 | 1.2 | 1.2 | Same | 3.1 | 3.2 |
| Faster | exercises | Edit exercise page: close | #164, #168 | 1.5 | 2.0 | 1.3 | 0 of 60 | 0 of 5 | 1.4 | 1.5 | Same | 4.5 | 4.7 |
| Faster | overview | Workout overview: fling up | #164, #169, #170 | 1.5 | 3.1 | 1.0 | 0 of 290 | 0 of 5 | 1.4 | 1.5 | Same | 4.3 | 4.6 |
| Faster | exercises | Exercises (Equipment): fling up | #162, #168 | 1.5 | 3.3 | 1.0 | 0 of 588 | 0 of 5 | 1.4 | 1.5 | Same | 5.4 | 7.4 |
| Faster | edit workout | Edit workout page: slow scroll | #164, #169 | 1.5 | 3.4 | 0.7 | 0 of 195 | 0 of 5 | 1.2 | 1.3 | Same | 2.5 | 2.6 |
| Faster | feed | Graph page menu: close | #164 | 1.5 | 1.9 | 0.9 | 0 of 45 | 0 of 5 | 1.3 | 1.5 | Same | 2.6 | 4.1 |
| Faster | settings | Edit gym sheet: close | #164 | 1.5 | 1.7 | 1.1 | 0 of 70 | 0 of 5 | 1.5 | 1.5 | Same | 4.1 | 4.7 |
| Faster | feed | Progression page: close | #164 | 1.5 | 2.1 | 1.0 | 0 of 63 | 0 of 5 | 1.3 | 1.4 | Same | 1.9 | 2.3 |
| Faster | edit workout | Edit workout, ended sheet: close | #164, #169 | 1.5 | 3.1 | 1.0 | 0 of 70 | 0 of 5 | 1.2 | 1.3 | Same | 6.7 | 8.1 |
| Faster | exercises | Exercises (Recent): fling up | #162, #168 | 1.5 | 4.0 | 1.0 | 0 of 590 | 0 of 5 | 1.6 | 4.6 | Same | 7.0 | 7.3 |
| Faster | exercise page | Exercise menu: open | #164 | 1.5 | 4.2 | 1.0 | 0 of 57 | 0 of 5 | 1.4 | 2.1 | Same | 7.9 | 8.0 |
| Faster | history | History filters: slow scroll | #162 | 1.5 | 1.6 | 0.9 | 0 of 191 | 0 of 5 | 1.4 | 1.5 | Same | 2.9 | 2.9 |
| Faster | past workout | Past workout page: slow scroll | #164, #169 | 1.5 | 3.2 | 0.6 | 0 of 299 | 0 of 5 | 1.2 | 1.3 | Same | 2.9 | 3.0 |
| Faster | start | Start view: fling down | #162, #170 | 1.5 | 3.2 | 1.0 | 0 of 505 | 0 of 5 | 1.2 | 1.5 | Same | 5.4 | 5.9 |
| Faster | settings | Backup and export page: close | #164 | 1.5 | 2.4 | 1.2 | 0 of 65 | 0 of 5 | 1.4 | 1.4 | Same | 4.3 | 4.7 |
| Faster | edit workout | Edit workout note sheet: close | #164, #169 | 1.5 | 1.5 | 1.0 | 0 of 70 | 0 of 5 | 1.4 | 1.4 | Same | 2.1 | 2.4 |
| Faster | overview | Exercise picker: slow scroll | #164 | 1.5 | 1.9 | 0.8 | 0 of 204 | 0 of 5 | 1.3 | 1.4 | Same | 4.8 | 4.8 |
| Faster | swap | Machine setup sheet: close | #170 | 1.4 | 2.2 | 1.0 | 0 of 81 | 0 of 5 | 1.4 | 1.4 | Same | 5.6 | 6.1 |
| Faster | settings | Rep target sheet: close | Not touched | 1.4 | 1.8 | 1.1 | 0 of 70 | 0 of 5 | 1.5 | 2.7 | Same | 2.9 | 4.7 |
| Faster | splits | New split sheet: fling down | Not touched | 1.4 | 3.3 | 1.0 | 0 of 492 | 0 of 5 | 1.4 | 1.5 | Same | 6.4 | 7.0 |
| Faster | edit workout | Edit workout page: close | #164, #169 | 1.4 | 1.6 | 1.0 | 0 of 65 | 0 of 5 | 1.2 | 1.3 | Same | 3.3 | 3.4 |
| Faster | day editor | Split day editor: slow scroll | #162, #164, #170 | 1.4 | 2.1 | 0.8 | 0 of 305 | 0 of 5 | 1.3 | 1.6 | Same | 5.5 | 5.6 |
| Faster | exercises | Exercise profile: slow scroll | #164, #169 | 1.4 | 1.5 | 1.0 | 0 of 202 | 0 of 5 | 1.4 | 1.9 | Same | 6.7 | 7.5 |
| Faster | history | Calendar sheet: close | #162 | 1.4 | 1.5 | 1.0 | 0 of 74 | 0 of 5 | 1.3 | 1.4 | Same | 2.7 | 3.0 |
| Faster | settings | Training block page: close | Not touched | 1.4 | 1.6 | 1.2 | 0 of 65 | 0 of 5 | 1.3 | 1.5 | Same | 4.0 | 4.7 |
| Faster | overview | Workout overview: fling down | #164, #169, #170 | 1.4 | 1.6 | 0.8 | 0 of 30 | 0 of 5 | 1.1 | 1.3 | Same | 4.4 | 4.5 |
| Faster | splits | Split name sheet: close | Not touched | 1.4 | 2.2 | 1.0 | 0 of 75 | 0 of 5 | 1.3 | 1.4 | Same | 4.8 | 5.7 |
| Faster | exercise page | Exercise page: slow scroll | #162, #164, #169, #170 | 1.4 | 1.5 | 0.7 | 0 of 299 | 0 of 5 | 1.3 | 1.3 | Same | 5.5 | 6.9 |
| Faster | exercises | Exercises (Muscle): fling down | #162, #168 | 1.4 | 3.6 | 1.0 | 0 of 507 | 0 of 5 | 1.4 | 1.4 | Same | 5.8 | 6.7 |
| Faster | exercises | Exercises (Muscle): slow scroll | #162, #168 | 1.4 | 2.7 | 0.8 | 0 of 306 | 0 of 5 | 1.3 | 1.5 | Same | 6.8 | 7.6 |
| Faster | exercise page | Exercise page at rest, 3 s | #162, #164, #169, #170 | 1.4 | 1.6 | 0.8 | 0 of 90 | 0 of 5 | 1.1 | 1.1 | Same | 4.3 | 5.0 |
| Faster | exercise page | Set note sheet: close | #162, #164, #169, #170 | 1.4 | 3.1 | 1.0 | 0 of 95 | 0 of 5 | 1.3 | 1.5 | Same | 5.1 | 6.5 |
| Faster | feed | Feed: fling down | #164, #165, #169 | 1.4 | 1.8 | 0.8 | 0 of 503 | 0 of 5 | 1.4 | 2.2 | Same | 3.1 | 3.5 |
| Faster | feed | Progression page: slow scroll | #164 | 1.4 | 1.8 | 0.8 | 0 of 296 | 0 of 5 | 1.2 | 1.2 | Same | 2.9 | 3.0 |
| Faster | exercises | Exercises (Equipment): slow scroll | #162, #168 | 1.4 | 2.0 | 0.8 | 0 of 305 | 0 of 5 | 1.5 | 2.8 | Same | 6.4 | 7.1 |
| Faster | splits | New split sheet: slow scroll | Not touched | 1.4 | 3.5 | 0.7 | 0 of 205 | 0 of 5 | 1.0 | 1.4 | Same | 4.8 | 5.5 |
| Faster | feed | Graph exercise picker: slow scroll | #164 | 1.4 | 1.4 | 0.8 | 0 of 207 | 0 of 5 | 1.3 | 1.4 | Same | 2.6 | 2.6 |
| Faster | feed | Progression page: fling up | #164 | 1.3 | 2.2 | 0.9 | 0 of 590 | 0 of 5 | 1.3 | 1.3 | Same | 3.1 | 3.2 |
| Faster | settings | Rest settings: the timer running, 3 s | Not touched | 1.3 | 1.5 | 0.9 | 0 of 30 | 0 of 5 | 1.1 | 1.2 | Same | 4.6 | 6.5 |
| Faster | overview | Workout overview at rest, 3 s | #164, #169, #170 | 1.3 | 1.4 | 0.9 | 0 of 30 | 0 of 5 | 1.1 | 1.2 | Same | 3.1 | 4.6 |
| Faster | settings | Settings page: slow scroll | #168 | 1.3 | 1.6 | 0.8 | 0 of 305 | 0 of 5 | 1.5 | 1.9 | Same | 5.3 | 5.9 |
| Faster | exercises | Exercises (Movement): slow scroll | New, #168 | 1.3 | 1.6 | 0.8 | 0 of 204 | 0 of 5 | - | - | New | 4.9 | 4.9 |
| Faster | feed | Edit graph sheet: close | #164 | 1.3 | 1.5 | 1.0 | 0 of 74 | 0 of 5 | 1.2 | 1.8 | Same | 2.2 | 3.2 |
| Faster | start | Notice swiped away | #164, #170 | 1.3 | 1.6 | 1.0 | 0 of 158 | 0 of 5 | 1.2 | 1.2 | Same | 7.5 | 8.8 |
| Faster | edit workout | Edit workout menu: close | #164 | 1.3 | 1.5 | 0.9 | 0 of 44 | 0 of 5 | 1.1 | 1.1 | Same | 3.3 | 3.5 |
| Faster | feed | Graph exercise picker: close | #164 | 1.3 | 1.5 | 1.1 | 0 of 59 | 0 of 5 | 1.2 | 1.4 | Same | 5.5 | 5.6 |
| Faster | swap | Choose exercise page: slow scroll | #164, #170 | 1.3 | 1.5 | 0.7 | 0 of 306 | 0 of 5 | 1.2 | 1.3 | Same | 5.7 | 6.9 |
| Faster | exercises | Exercise group page: slow scroll | #162, #168 | 1.3 | 1.5 | 0.8 | 0 of 210 | 0 of 5 | 1.3 | 2.3 | Same | 4.7 | 5.0 |
| Faster | exercise page | Rest timer: counting down, 4 s | #162, #164, #169, #170 | 1.3 | 1.5 | 0.8 | 0 of 117 | 0 of 5 | 1.3 | 1.3 | Same | 6.0 | 6.0 |
| Faster | past workout | Past workout page: fling down | #164, #169 | 1.3 | 1.9 | 0.9 | 0 of 503 | 0 of 5 | 1.3 | 3.4 | Same | 2.8 | 2.8 |
| Faster | swap | Swap menu: close | #164 | 1.3 | 1.7 | 1.0 | 0 of 58 | 0 of 5 | 1.2 | 1.3 | Same | 5.9 | 7.7 |
| Faster | feed | Delete graph sheet: close | #164 | 1.3 | 1.5 | 0.9 | 0 of 74 | 0 of 5 | 1.2 | 1.5 | Same | 2.5 | 2.6 |
| Faster | exercises | Exercises (Recent): slow scroll | #162, #168 | 1.2 | 1.4 | 0.8 | 0 of 212 | 0 of 5 | 1.2 | 1.2 | Same | 4.8 | 5.4 |
| Faster | history | History: slow scroll | #169 | 1.2 | 1.5 | 0.6 | 0 of 195 | 0 of 5 | 1.2 | 1.3 | Same | 2.1 | 2.7 |
| Faster | edit workout | Edit workout, gym sheet: close | #164 | 1.2 | 1.5 | 1.0 | 0 of 69 | 0 of 5 | 1.1 | 1.2 | Same | 2.0 | 2.1 |
| Faster | start | Start view: slow scroll | #162, #170 | 1.2 | 1.6 | 0.6 | 0 of 303 | 0 of 5 | 1.2 | 1.2 | Same | 6.6 | 7.4 |
| Faster | history | History search results: slow scroll | Not touched | 1.2 | 1.7 | 0.7 | 0 of 200 | 0 of 5 | 1.2 | 1.3 | Same | 2.3 | 2.5 |
| Faster | start | Gym sheet: close (the gym sheet) | #164 | 1.2 | 2.5 | 1.0 | 0 of 70 | 0 of 5 | 1.1 | 1.2 | Same | 4.2 | 4.4 |
| Faster | edit workout | Edit workout, started sheet: close | #164, #169 | 1.2 | 1.7 | 1.1 | 0 of 69 | 0 of 5 | 1.2 | 1.7 | Same | 7.7 | 10.1 |
| Faster | edit workout | Delete workout sheet: close | #164, #169 | 1.2 | 1.5 | 0.9 | 0 of 69 | 0 of 5 | 1.1 | 1.4 | Same | 2.1 | 2.4 |
| Faster | overview | Workout menu: close | #164 | 1.2 | 1.6 | 0.9 | 0 of 50 | 0 of 5 | 1.2 | 1.3 | Same | 6.0 | 6.5 |
| Faster | past workout | Past workout menu: close | #164 | 1.2 | 1.4 | 0.9 | 0 of 45 | 0 of 5 | 1.1 | 5.8 | Same | 2.7 | 3.3 |
| Faster | exercise page | Exercise menu: close | #164 | 1.2 | 1.6 | 0.9 | 0 of 56 | 0 of 5 | 1.1 | 1.4 | Same | 6.7 | 8.0 |
| Faster | overview | Finish sheet: close | #164, #169 | 1.2 | 1.8 | 1.0 | 0 of 76 | 0 of 5 | 1.1 | 5.2 | Same | 3.5 | 3.8 |
| Faster | edit workout | Edit workout discard sheet: close | #164, #169 | 1.2 | 2.3 | 0.9 | 0 of 75 | 0 of 5 | 1.2 | 1.3 | Same | 2.1 | 2.6 |
| Faster | past workout | Past workout page: close | #164, #169 | 1.2 | 1.7 | 1.0 | 0 of 65 | 0 of 5 | 1.1 | 1.2 | Same | 2.0 | 2.4 |
| Faster | splits | Split menu: close | #164 | 1.2 | 1.5 | 1.0 | 0 of 45 | 0 of 5 | 1.4 | 3.2 | Same | 6.4 | 6.8 |
| Faster | splits | Import split page: slow scroll | Not touched | 1.2 | 1.6 | 0.7 | 0 of 298 | 0 of 5 | 1.3 | 1.3 | Same | 5.2 | 5.9 |
| Faster | feed | Add graph sheet: close | #164 | 1.2 | 1.8 | 0.9 | 0 of 75 | 0 of 5 | 1.2 | 1.2 | Same | 2.3 | 2.4 |
| Faster | overview | Discard workout sheet: close | #164 | 1.2 | 1.7 | 1.0 | 0 of 78 | 0 of 5 | 1.1 | 1.2 | Same | 3.0 | 4.8 |
| Faster | overview | Workout overview: slow scroll | #164, #169, #170 | 1.1 | 1.4 | 0.7 | 0 of 10 | 0 of 5 | 0.8 | 1.1 | Same | 2.6 | 4.0 |
| Faster | settings | Logging sets page: slow scroll | #170 | 1.1 | 1.9 | 0.7 | 0 of 200 | 0 of 5 | 1.4 | 5.3 | Same | 5.0 | 5.3 |
| Faster | feed | Feed: slow scroll | #164, #165, #169 | 1.1 | 1.1 | 0.7 | 0 of 196 | 0 of 5 | 1.0 | 1.0 | Same | 2.5 | 3.0 |
| Faster | shell | Workout tab at rest, 2 s | #162, #164, #169, #170 | 0.7 | 0.9 | 0.7 | 0 of 3 | 0 of 3 | 0.6 | 0.7 | - | - | - |
| Faster | shell | Splits tab at rest, 2 s | #162, #164 | 0.6 | 0.8 | 0.6 | 0 of 3 | 0 of 3 | 0.4 | 0.5 | - | - | - |
| Faster | shell | Exercises tab at rest, 2 s | #162, #168 | 0.6 | 0.8 | 0.6 | 0 of 3 | 0 of 3 | 0.4 | 0.5 | - | - | - |
| Faster | shell | History tab at rest, 2 s | #169 | 0.6 | 2.4 | 0.6 | 0 of 3 | 0 of 3 | 0.7 | 0.9 | - | - | - |
| Faster | shell | Feed tab at rest, 2 s | #164, #169 | 0.5 | 0.5 | 0.5 | 0 of 3 | 0 of 3 | 0.6 | 0.8 | - | - | - |
