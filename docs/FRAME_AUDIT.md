# Frame audit, 24 December 2026

The worst UI frame of every page and animation of the app, before and after the work of #172 to #176 to bring them to 4 ms, then what brought the last six rows over 6 ms to about 3.

| Of 449 rows | Before | After |
|---|---|---|
| Over 6 ms | 59 | 6 |
| Over 4 ms | 143 | 58 |

- **Setup:** profile builds, Pixel 10 Pro emulator (Android 17, 60 Hz, 1280x2856) pinned to the fast cores of the PC, test mode's sample data (14 months), light theme. Before is `5022a63` (#171), after is `fb74c70` (#177).
- **One session makes the table:** two launches of each build in turns, two repeats in each, control 1.6 ms before and 1.3 after. No row was slower beyond the noise.
- **Typical** is the median of the worst frame of each repeat, **highest** the worst of all repeats. One slow frame can lift a row.
- **Do not compare with numbers of another run or day**, only Before with After. Expect a phone to differ.
- **Not measured:** the frames of a cold start of the app process, the iOS back swipe, the QR scan camera, system share and file pickers, reduced motion, the dark theme beyond switching to it, and the time the GPU takes.

## The last six rows over 6 ms

Measured after the table, each against `fb74c70` in one session, on a quieter PC (control 1.0 to 1.2 ms), which is why their Before is lower than in the table.

| Area | Page or animation | Before | After | Repeats |
|---|---|---|---|---|
| shell | launch: first frames, History prebuilt behind the Feed | 17.8 | 3.5 | 3 |
| settings | Settings: theme to Dark | 6.8 | 2.8 | 2 |
| records | PR: logged on the keypad, its row fills | 6.0 | 3.4 | 4 |
| number entry | Keypad with steppers: Log, it stays up and moves to the next set | 5.9 | 3.0 | 4 |
| number entry | Keypad with ruler: Log, it stays up and moves to the next set | 5.8 | 2.7 | 4 |
| day editor | Split day editor: open | 4.7 | 3.3 | 2 |

The same session measured 324 rows of 13 areas: 22 were over 4 ms before and 7 after. Three look up to 0.8 ms slower, on two repeats each: Superset: Do separately today (4.3 to 5.1), the weight unit to lb (1.8 to 2.5) and a set switched to a warm-up (2.5 to 3.1). The table below was not measured again.

**The launch's frames are shorter, the launch is not.** From the tap to the first screen took 1.39 s before and 1.38 s after (medians of 25 pairs of cold starts). The same work is spread out: some of it runs while the files open, and the rest over three frames behind the launch screen.

## Measuring a change

The worst frame in a typical run should take 4 ms or less. That is a target, not a gate: a row that cannot get there without changing how the page looks or behaves is reported, not worked around.

```bash
# Every action of these areas, this checkout (uncommitted changes included) against origin/main
pwsh ./compare-frame-times.ps1 -Areas 'splits','day editor'
# What takes the time in one action's heaviest frames
pwsh ./compare-frame-times.ps1 -Areas exercises -Trace 'to the Equipment view'
```

The script builds both sides, launches them in turns three times each, and lists what is slower, faster and over 4 ms, with a table in `tracker/build/frame_times/table.md`. The Area column below holds the names `-Areas` takes. Only one instance runs at a time on a PC, others wait. Do not build or run tests meanwhile, and start it from PowerShell: another shell hands `-Areas` over as one name, which measures the launch alone. An emulator that has run for hours can get slow by itself; restart it when the control does not come down. After each launch the script reads the control and stops with exit code 1 when it is over 3 ms: the PC was busy, or something shows or records the emulator's screen. T3 Code's Device panel does, and took the control from 2 to 5 ms; measure on another emulator then, with `-Device`.

The copies it builds, `tracker/build/frame_times/base` and `new`, can hold paths too long for `dart format`, which then stops the commit hook: delete both before committing.

While working on a change, measure only the areas it touches, with `-Rounds 1`. Use the default three rounds on a single area whose result is close. When the Flutter on the PATH is not the version in `tracker/pubspec.yaml`, pass the right one with `-Flutter`.

The test is `tracker/benchmark/frame_audit_device_test.dart`. When a change adds a page or an animation, or renames what the test taps, update it in the same pull request. Run it through the script: a bare `flutter drive` uninstalls the app when it ends, with the data of a Tracker you use on that device.

## Still over 4 ms, and why

- **A page opens** (exercise, superset, Edit workout, import, choose exercise): the frame that builds what is in view is the first one seen. The day editor stays off the screen for two more frames instead (`pushTo(offScreen:)`), which starts its slide 33 ms later; the others were not moved to that.
- **The day editor's cards** (Superset with, a superset made or taken apart, an exercise moved): cards join, split or change places, and all of those are built or laid out in one frame.
- **History search opens and closes**: a whole page of rows is built as it fades in. Over two frames it was no faster.
- **Sheets that open with the keyboard**: the sheet, its field and the keyboard come at once.
- **Not looked into**: menus closing, the first frame of the number keypad as it slides in, the date picker, the checkbox rows of the exercise forms.

The pull requests hold what was tried and measured for each page: #172 (shared code, Settings, Feed), #173 (Workout), #174 (Splits), #175 (Exercises, History), #176 (the slowest rows left).

## What made the difference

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
- **Two rows that change size need not be laid out on every frame.** A logged set's fields, labels and rating are laid out once, and render objects that read the animation move, clip and fade them (`set_row_motion.dart`). Building and laying them out again took 3.5 to 4.5 ms of every frame.
- **What a tap changes can come a part a frame.** Log ticks its row in the first frame, and the next row, the keypad, the dock and the waiting rows follow in the frames after. The rows start to move once both are built, 33 to 50 ms later than before.
- **A theme that changes color by color builds the whole app on each of its frames.** `LookFade` takes the new theme at once under a picture of the old screen and fades the picture out, the same colors at every moment. Under it, each part of the page takes the theme in a frame of its own (`HeldLook`).
- **The first text in a font costs far more than the ones after.** Loading Inter took 8.3 ms, each further weight about 1, and making the app's themes another 3.3. `warmUpLaunch` does all of it while the files open. The audit calls it too, so its launch row is without them.
- **What is built in a hidden tab before it is first opened can take its time.** `OpeningFrames.isFirst` is true there, so a `LaterFrame` spreads it as it does on a page that opens.
- **A setting that is a list is another list after every change.** The Feed's graphs were built again by any setting, until they were compared by their values.
- **Actions that wait less, not tried further:** ending an action once the app stands still saved 15% of a run, with the same frames caught. Not worth another rule in the test.

## Every page and animation

Milliseconds, slowest first.

| Area | Page or animation | Before, typical | After, typical | After, highest |
|---|---|---|---|---|
| shell | launch: first frames, History prebuilt behind the Feed | 22.5 | 17.7 | 20.2 |
| number entry | Keypad with steppers: Log, it stays up and moves to the next set | 10.1 | 7.9 | 9.8 |
| records | PR: logged on the keypad, its row fills | 10.6 | 7.7 | 8.4 |
| number entry | Keypad with ruler: Log, it stays up and moves to the next set | 9.5 | 7.0 | 10.3 |
| settings | Settings: theme to Dark | 14.4 | 6.7 | 9.0 |
| day editor | Split day editor: open | 8.0 | 6.3 | 10.5 |
| overview | Exercise picked: its page opens | 11.1 | 6.0 | 8.1 |
| superset | Superset (list): Log on the keypad, it moves to the other exercise | 9.3 | 5.8 | 6.2 |
| history | History search: close | 4.8 | 5.8 | 24.8 |
| settings | Date picker: open | 5.6 | 5.6 | 5.9 |
| records | PR: a heavier one logged from the dock, one row drains as the other fills | 8.1 | 5.5 | 7.1 |
| superset | Superset (list): Add a round | 9.7 | 5.5 | 6.5 |
| edit workout | Exercise picker (Edit workout): open | 5.1 | 5.4 | 5.7 |
| hold | Hold: Log | 5.7 | 5.4 | 5.9 |
| settings | Settings: theme to Light | 12.3 | 5.4 | 6.4 |
| superset | Superset (tabs): the round done, back to the first tab | 8.2 | 5.3 | 5.5 |
| start | Start a workout: the overview comes in | 5.8 | 5.3 | 5.7 |
| superset editor | Split day editor: Superset with, from the menu | 7.2 | 5.3 | 5.6 |
| superset | Superset: Do separately today, one exercise is left on the page | 23.0 | 5.3 | 6.8 |
| history | History search: open, keyboard up | 5.3 | 5.2 | 5.9 |
| splits | Import split page: open | 4.4 | 5.1 | 7.3 |
| edit workout | Edit workout page: open | 8.4 | 5.0 | 6.2 |
| superset | Superset (tabs): a set logged, the tabs slide over | 7.7 | 5.0 | 5.3 |
| superset | Superset page (tabs): open | 12.2 | 4.9 | 5.0 |
| exercise page | Exercise page: log a set from the dock, the next opens | 8.0 | 4.9 | 6.0 |
| start | Notice: Undo | 4.3 | 4.9 | 5.1 |
| superset | Superset menu: close | 4.6 | 4.8 | 4.9 |
| hold | Hold: Add weight, the keypad comes in | 4.1 | 4.8 | 5.6 |
| superset | Superset page (list): open | 11.4 | 4.8 | 4.9 |
| exercise page | Rest timer: a set logged, the timer comes in | 7.5 | 4.7 | 5.2 |
| superset | Superset (list): the round done, the rest clock comes in | 8.6 | 4.7 | 4.8 |
| swap | Movement row: its exercises open | 5.3 | 4.6 | 7.7 |
| day editor | Split day editor: an exercise held and moved down one | 6.8 | 4.6 | 5.6 |
| exercise page | Exercise page: open | 11.0 | 4.6 | 4.9 |
| superset | Workout overview: a superset held and moved to the top | 4.6 | 4.5 | 4.8 |
| feed | Graph exercise picker: open | 5.3 | 4.5 | 7.2 |
| exercises | Exercises search: a letter typed (1) | 11.7 | 4.5 | 4.8 |
| edit workout | Edit workout: keypad slides in | 4.7 | 4.5 | 4.6 |
| superset editor | Split day editor: taken out of the superset, the card splits | 6.9 | 4.5 | 5.1 |
| exercise page | Exercise page: Next slides in the next exercise | 8.8 | 4.4 | 4.9 |
| superset | Superset (tabs): the other exercise tapped | 4.4 | 4.4 | 8.0 |
| superset | Superset (list): a set logged, on to the other exercise | 8.7 | 4.4 | 4.8 |
| splits | Splits: Duplicate, a split comes in | 4.9 | 4.4 | 4.7 |
| exercises | Edit exercise page: open | 9.9 | 4.4 | 5.7 |
| exercise page | Exercise page: another set opens, the first folds | 5.4 | 4.4 | 4.7 |
| exercise page | Exercise menu: close | 4.4 | 4.3 | 6.1 |
| superset | Superset (tabs): the switch dragged back | 4.5 | 4.3 | 4.5 |
| day editor | Movement picker: open | 5.8 | 4.3 | 4.3 |
| superset editor | Split day editor: an exercise dropped on another, a superset is made | 7.2 | 4.3 | 4.5 |
| exercises | Exercises search: a letter typed (2) | 5.1 | 4.2 | 4.6 |
| history | History search: a letter typed (1) | 5.8 | 4.2 | 4.6 |
| swap | Choose exercise page: open | 4.3 | 4.2 | 5.1 |
| feed | Feed graphs: range to All | 4.1 | 4.2 | 4.9 |
| number entry | Keypad with steppers: slides in | 3.6 | 4.2 | 5.0 |
| day editor | Set target sheet: keypad slides in | 3.9 | 4.1 | 5.0 |
| feed | Graph page: open | 5.6 | 4.1 | 4.5 |
| day editor | Set target sheet: open | 4.6 | 4.1 | 4.7 |
| exercises | New exercise page: open | 8.3 | 4.1 | 4.4 |
| superset editor | Split day editor: a superset held and moved up one | 4.9 | 4.0 | 5.1 |
| exercise page | Exercise page: the set before opens again | 4.3 | 4.0 | 4.4 |
| day editor | Split day editor: a removed exercise restored | 5.9 | 4.0 | 4.4 |
| number entry | Keypad with ruler: the ruler flung | 4.1 | 4.0 | 4.5 |
| edit workout | Edit workout, started sheet: open | 4.9 | 4.0 | 4.4 |
| settings | Logging sets: number entry to Phone, the preview crossfades | 6.6 | 3.9 | 5.3 |
| overview | Exercise picker: open | 4.8 | 3.9 | 4.4 |
| overview | Workout overview: an exercise held and moved up two | 4.9 | 3.9 | 4.7 |
| exercise page | Exercise page: switch a set to a warm-up | 6.9 | 3.9 | 4.4 |
| settings | Logging sets page: open | 6.3 | 3.9 | 4.8 |
| history | Calendar: a day picked, the sheet leaves and the list glides | 4.0 | 3.9 | 6.4 |
| history | History: restore a workout, to the Workout tab | 4.3 | 3.9 | 5.2 |
| overview | Exercise picker: search focused, keyboard up | 5.1 | 3.8 | 4.6 |
| records | Save workout with a PR: back to Start | 4.3 | 3.8 | 4.9 |
| exercises | Exercise group page: open | 5.0 | 3.8 | 4.5 |
| day editor | Split day editor: an exercise swiped away | 6.0 | 3.8 | 4.1 |
| past workout | Past workout page: open from History | 4.9 | 3.8 | 4.1 |
| settings | Edit gym sheet: open | 4.4 | 3.8 | 4.0 |
| history | History search: a letter typed (2) | 4.2 | 3.8 | 4.2 |
| edit workout | Edit workout, ended sheet: open | 4.5 | 3.7 | 3.9 |
| edit workout | Edit workout: Add set | 4.5 | 3.7 | 3.8 |
| number entry | Keypad with ruler: slides in | 4.2 | 3.7 | 4.2 |
| number entry | Keypad with steppers: Next, to the reps | 3.3 | 3.7 | 4.1 |
| swap | Swapped: its page slides in | 8.8 | 3.7 | 3.9 |
| exercise page | Set note sheet: open, keyboard up | 6.6 | 3.7 | 4.7 |
| number entry | Keypad with ruler: the ruler dragged | 3.7 | 3.7 | 3.8 |
| edit workout | Edit workout note sheet: open | 7.2 | 3.6 | 4.9 |
| number entry | Keypad with ruler: Next, to the reps | 3.8 | 3.6 | 4.5 |
| settings | New block sheet: open | 3.7 | 3.6 | 3.7 |
| swap | Movement: Use, the exercise slides in | 10.3 | 3.6 | 4.6 |
| exercises | Exercise profile with Across gyms: open | 3.9 | 3.6 | 4.1 |
| number entry | Phone keyboard: comes in with its bar | 7.6 | 3.6 | 4.2 |
| swap | Gym factor sheet: open | 3.2 | 3.6 | 4.0 |
| exercise page | Exercise page: the last set logged, the dock turns to Next | 7.3 | 3.5 | 3.9 |
| feed | Feed graphs: range to 1Y | 5.4 | 3.5 | 4.7 |
| edit workout | Edit workout: a set opens | 3.7 | 3.5 | 4.0 |
| settings | Settings page: open | 4.8 | 3.5 | 4.1 |
| splits | Split renamed in place: the field, keyboard up | 4.2 | 3.5 | 4.4 |
| overview | Save workout: back to Start | 4.6 | 3.5 | 3.6 |
| feed | Feed graphs: scope to This block | 4.1 | 3.5 | 3.9 |
| edit workout | Edit workout: first change, save bar slides up | 4.0 | 3.5 | 4.2 |
| history | Discard workout: confirmed, back to Start | 3.4 | 3.5 | 4.0 |
| swap | Machine setup sheet: open, keyboard up | 7.3 | 3.5 | 4.0 |
| splits | New split sheet: open | 4.8 | 3.5 | 4.4 |
| number entry | Keypad with steppers: a step | 3.4 | 3.4 | 3.8 |
| exercises | Exercises search: a letter typed (4) | 4.3 | 3.4 | 3.9 |
| history | Calendar sheet: open | 3.4 | 3.4 | 4.1 |
| exercises | Exercises: to the Recent view | 6.6 | 3.4 | 5.8 |
| history | History filters sheet: close | 4.1 | 3.4 | 4.0 |
| exercises | Exercise profile: open | 3.6 | 3.3 | 4.2 |
| hold | Hold: Stop | 4.4 | 3.3 | 3.6 |
| number entry | Keypad with steppers: + held, steps repeat | 3.2 | 3.3 | 3.5 |
| feed | Graph page (1RM PR): range to 1Y | 5.5 | 3.3 | 3.6 |
| history | History filters sheet: open | 5.8 | 3.3 | 3.6 |
| settings | Rep target sheet: open | 3.3 | 3.3 | 4.2 |
| edit workout | Edit workout: another set opens, the first folds | 3.9 | 3.3 | 3.5 |
| splits | Split name sheet: open, keyboard up | 4.8 | 3.2 | 3.4 |
| number entry | Keypad with ruler: a digit typed | 3.2 | 3.2 | 3.4 |
| exercise page | Exercise page: switch it back | 6.0 | 3.2 | 4.2 |
| day editor | Split day editor: name focused, keyboard up | 8.0 | 3.2 | 4.0 |
| history | History: show earlier workouts | 2.6 | 3.2 | 3.4 |
| exercises | Exercises: to the Movement view | 7.7 | 3.2 | 3.4 |
| edit workout | Edit workout, name sheet: open | 5.9 | 3.2 | 4.2 |
| settings | Settings: weight unit to lb | 8.0 | 3.2 | 4.4 |
| settings | Gyms page: open | 3.7 | 3.2 | 3.4 |
| exercises | Exercises search: focused, keyboard up | 5.4 | 3.2 | 6.5 |
| edit workout | Edit workout: a keypad step | 3.2 | 3.2 | 3.5 |
| feed | Graph page: range to 1M | 5.3 | 3.2 | 4.2 |
| exercises | Movement page: open | 4.2 | 3.1 | 3.4 |
| edit workout | Edit workout: Undo | 3.3 | 3.1 | 4.5 |
| day editor | Split day editor: a set dragged onto the bin | 5.7 | 3.1 | 4.3 |
| feed | Feed graphs: range to 1M | 4.8 | 3.1 | 3.5 |
| records | Past workout page with a PR: open | 3.2 | 3.1 | 3.3 |
| splits | Split QR page: open | 16.8 | 3.1 | 3.5 |
| settings | Rest settings: to Timer, the default rest grows in | 5.1 | 3.1 | 3.2 |
| history | Calendar: glide back to this month | 3.0 | 3.1 | 3.2 |
| feed | Graph page (1RM PR): range to All | 5.0 | 3.1 | 3.3 |
| edit workout | Edit workout: set switched to a warm-up | 3.2 | 3.0 | 3.3 |
| feed | Graph page: range to 3M | 4.9 | 3.0 | 3.3 |
| number entry | Phone keyboard: leaves | 7.2 | 3.0 | 4.0 |
| feed | Graph page (volume): range to All | 5.1 | 3.0 | 3.2 |
| feed | Graph page (volume): range to 1Y | 5.2 | 3.0 | 3.1 |
| start | Start view: another split shown | 3.3 | 3.0 | 3.6 |
| feed | Graph page: range to All | 5.1 | 2.9 | 3.3 |
| settings | Logging sets: number entry to Ruler, the preview crossfades | 6.6 | 2.9 | 4.0 |
| records | PR: the digit that beats the best, "over your best" comes in | 2.9 | 2.9 | 3.2 |
| hold | Hold: a 5 second step | 2.8 | 2.9 | 3.2 |
| overview | Workout: gym changed, last times convert | 2.9 | 2.9 | 3.2 |
| feed | Graph page (volume): range to 3M | 5.0 | 2.9 | 3.4 |
| exercise page | Exercise page: Add set | 7.8 | 2.9 | 3.2 |
| exercises | New exercise page: fling up | 2.3 | 2.9 | 4.5 |
| day editor | Movement picker: close | 3.6 | 2.9 | 3.3 |
| settings | Backup and export page: open | 3.2 | 2.8 | 3.6 |
| start | Finish with nothing logged: back to Start, the notice in | 2.7 | 2.8 | 3.6 |
| number entry | Keypad with steppers: the handle dragged up and down | 3.2 | 2.8 | 3.2 |
| feed | Feed graphs: scope to Overall | 3.6 | 2.8 | 4.9 |
| edit workout | Edit workout: a set swiped away | 3.5 | 2.8 | 3.2 |
| feed | Graph page (1RM PR): range to 3M | 5.0 | 2.8 | 3.0 |
| hold | Hold: Start hold, the clock grows over the row | 4.6 | 2.8 | 3.9 |
| feed | Edit graph sheet: open | 3.4 | 2.8 | 3.0 |
| splits | Splits: a day held and moved up one, unsaved strip in | 4.0 | 2.8 | 3.2 |
| settings | Logging sets: number entry to Steppers, the preview crossfades | 6.9 | 2.8 | 3.2 |
| feed | Graph page: range to 1Y | 5.5 | 2.8 | 3.9 |
| records | Edit workout: the PR set turned into a warm-up, the mark moves | 2.8 | 2.8 | 2.9 |
| splits | Splits: Make current, the splits slide | 6.2 | 2.8 | 3.0 |
| day editor | Split day editor: a set held, dragged and dropped | 5.6 | 2.8 | 3.0 |
| exercises | Exercises: to the Equipment view | 6.8 | 2.7 | 3.9 |
| shell | first open of the History tab | 4.5 | 2.7 | 2.8 |
| shell | first open of the Exercises tab | 11.6 | 2.7 | 3.0 |
| number entry | Keypad with steppers: flicked down | 2.7 | 2.7 | 2.9 |
| exercises | New exercise: Timed switched | 5.2 | 2.7 | 2.9 |
| exercises | Edit exercise page: fling up | 2.3 | 2.7 | 6.5 |
| hold | Hold: the clock shrinks back | 4.4 | 2.7 | 2.9 |
| feed | Feed graphs: range to 3M | 3.9 | 2.7 | 3.2 |
| feed | Progression page: open | 2.8 | 2.7 | 3.3 |
| hold | Hold: the keypad leaves | 2.5 | 2.7 | 3.4 |
| exercises | Exercises: to the Muscle view | 5.9 | 2.7 | 3.7 |
| number entry | Keypad with ruler: slides out | 2.6 | 2.6 | 2.9 |
| splits | Splits: a day swiped away | 3.5 | 2.6 | 3.1 |
| exercise page | Exercise page: rate a set | 3.4 | 2.6 | 3.6 |
| splits | Splits: a removed day restored | 3.1 | 2.6 | 3.4 |
| feed | Add graph sheet: open | 2.7 | 2.6 | 3.1 |
| history | Calendar: swipe to the month before (1) | 2.5 | 2.6 | 2.9 |
| exercise page | Set note sheet: keyboard down | 6.5 | 2.6 | 3.3 |
| number entry | Keypad with ruler: flicked down | 3.3 | 2.6 | 2.8 |
| history | Calendar: drag slowly to the month before | 2.3 | 2.5 | 3.5 |
| records | Finish sheet with a PR: open | 2.8 | 2.5 | 2.8 |
| number entry | Phone keyboard: + beside the open set | 2.9 | 2.5 | 2.8 |
| number entry | Keypad with steppers: slides out | 2.4 | 2.5 | 4.3 |
| edit workout | Edit workout: keypad slides out | 2.8 | 2.5 | 3.0 |
| settings | Training block page: open | 2.7 | 2.5 | 2.7 |
| edit workout | Edit workout, gym sheet: open | 2.7 | 2.5 | 2.9 |
| settings | Edit gym sheet: keyboard up | 3.6 | 2.5 | 3.7 |
| edit workout | Edit workout: rate a set | 2.8 | 2.5 | 2.9 |
| settings | Settings page: close | 3.5 | 2.5 | 3.9 |
| number entry | Keypad with steppers: a digit typed | 2.8 | 2.5 | 2.6 |
| history | History filters: a handle dragged on the length histogram | 3.1 | 2.5 | 2.6 |
| exercises | Exercises search: cleared, the hub comes back | 5.5 | 2.5 | 2.6 |
| history | Calendar: swipe to the month before (2) | 2.3 | 2.5 | 2.7 |
| exercises | Exercises search: a letter typed (3) | 2.8 | 2.5 | 2.6 |
| shell | first open of the Workout tab | 4.2 | 2.4 | 2.7 |
| day editor | Split day editor: close | 2.5 | 2.4 | 2.7 |
| feed | Graph page: close | 2.3 | 2.4 | 2.4 |
| start | Start view: another day opens (2) | 3.5 | 2.4 | 2.8 |
| edit workout | Edit workout: a set swiped open on Delete | 1.8 | 2.4 | 3.3 |
| splits | Splits: a day swiped open on Delete | 1.7 | 2.4 | 3.0 |
| splits | Splits: Undo, the strip leaves | 3.2 | 2.4 | 3.0 |
| start | Start view: another day opens (3) | 3.0 | 2.4 | 2.6 |
| day editor | Split day editor: Add set, save bar slides up | 6.2 | 2.4 | 2.6 |
| hold | Hold: full screen, counting through its target, 7 s | 3.4 | 2.3 | 2.5 |
| shell | first open of the Splits tab | 7.6 | 2.3 | 2.5 |
| start | Gym sheet: Add a gym, keyboard up | 2.9 | 2.3 | 2.8 |
| superset editor | Superset rest sheet: open | 2.5 | 2.3 | 3.0 |
| day editor | Set target sheet: keypad slides out | 2.5 | 2.3 | 2.6 |
| splits | Share split sheet: open | 3.3 | 2.3 | 3.6 |
| settings | Rest settings page: open | 3.0 | 2.3 | 3.7 |
| day editor | Split day editor: keyboard down | 7.1 | 2.3 | 2.4 |
| history | History filters: a split picked | 2.4 | 2.3 | 2.5 |
| history | History search results: fling down | 3.2 | 2.2 | 2.5 |
| feed | Graph exercise picker: fling down | 2.1 | 2.2 | 3.4 |
| splits | Split renamed in place: Done | 4.3 | 2.2 | 3.2 |
| exercises | Edit exercise page: fling down | 2.5 | 2.2 | 3.8 |
| edit workout | Edit workout menu: open | 2.3 | 2.2 | 2.4 |
| feed | Graph page: fling down | 3.6 | 2.2 | 4.7 |
| overview | Finish sheet: open | 2.1 | 2.2 | 2.5 |
| overview | Exercise picker: a letter typed (3) | 2.7 | 2.2 | 2.6 |
| edit workout | Delete workout sheet: open | 2.6 | 2.2 | 2.4 |
| day editor | Rest sheet: open | 2.6 | 2.2 | 3.2 |
| exercises | Exercise profile: every PR shown | 1.9 | 2.2 | 2.7 |
| overview | Workout overview: the exercise removed, its row closes | 2.3 | 2.2 | 2.4 |
| history | History filters: a split let go | 2.7 | 2.1 | 2.4 |
| splits | Review changes sheet: open | 2.3 | 2.1 | 2.6 |
| feed | Graph page: fling up | 3.5 | 2.1 | 3.3 |
| overview | Exercise picker: a letter typed (2) | 2.7 | 2.1 | 2.3 |
| history | History: fling down | 2.2 | 2.1 | 3.7 |
| hold | Hold: the clock fills the screen | 3.8 | 2.1 | 2.4 |
| history | History search: a letter typed (3) | 2.1 | 2.1 | 2.3 |
| exercises | New exercise page: fling down | 2.3 | 2.1 | 3.2 |
| exercises | Exercise profile with Across gyms: fling up | 1.9 | 2.1 | 2.7 |
| settings | Logging sets: a switch (1) | 6.2 | 2.1 | 2.5 |
| overview | Exercise picker: a letter typed (1) | 3.5 | 2.1 | 2.4 |
| overview | Workout gym sheet: open | 2.7 | 2.1 | 2.4 |
| superset editor | Split day editor, exercise menu: open | 2.1 | 2.1 | 2.1 |
| day editor | Movement picker: one ticked | 2.8 | 2.1 | 2.3 |
| history | History search: a letter typed (4) | 2.3 | 2.1 | 2.2 |
| exercise page | Exercise page: a set swiped open on Delete | 1.7 | 2.0 | 3.3 |
| day editor | Rest sheet: close | 1.9 | 2.0 | 2.1 |
| exercises | New exercise page: close | 1.9 | 2.0 | 2.1 |
| shell | switch to the History tab | 3.4 | 2.0 | 2.4 |
| history | History filters: fling up | 1.8 | 2.0 | 2.3 |
| past workout | Past workout: unfold an exercise | 2.1 | 2.0 | 2.1 |
| history | History search results: fling up | 2.5 | 2.0 | 2.1 |
| settings | Rest settings: to Stopwatch, it leaves | 4.3 | 2.0 | 2.3 |
| start | Gym sheet: open | 2.5 | 2.0 | 2.2 |
| exercise page | Exercise page: a set swiped away | 6.5 | 2.0 | 2.2 |
| edit workout | Edit workout discard sheet: open | 1.8 | 2.0 | 2.1 |
| start | Train from sheet: open | 2.1 | 2.0 | 2.4 |
| exercises | Edit exercise page: close | 1.7 | 2.0 | 2.4 |
| overview | Exercise picker: a muscle group picked | 2.7 | 2.0 | 2.7 |
| history | switch to the History tab with a workout to restore | 2.5 | 2.0 | 2.4 |
| history | History: fling up | 2.0 | 2.0 | 2.1 |
| splits | Split QR page: close | 1.9 | 2.0 | 2.3 |
| day editor | Split day editor: an exercise swiped open on Delete | 1.8 | 1.9 | 2.4 |
| edit workout | Edit workout, name sheet: close | 1.5 | 1.9 | 2.7 |
| overview | Exercise picker: fling down | 2.1 | 1.9 | 2.9 |
| feed | Graph page menu: open | 1.9 | 1.9 | 2.2 |
| edit workout | Exercise picker (Edit workout): close | 2.0 | 1.9 | 2.0 |
| settings | Logging sets: a switch (2) | 6.2 | 1.9 | 2.0 |
| superset | Superset menu: open | 2.1 | 1.9 | 2.2 |
| overview | Exercise picker: every muscle group again | 2.4 | 1.9 | 2.5 |
| splits | Delete split sheet: close | 1.8 | 1.9 | 2.0 |
| superset editor | Superset rest sheet: close | 2.0 | 1.9 | 2.3 |
| feed | Delete graph sheet: open | 1.9 | 1.8 | 2.2 |
| shell | tab glow dragged across the bar and let go | 3.8 | 1.8 | 3.8 |
| exercises | Edit exercise page: slow scroll | 1.8 | 1.8 | 4.6 |
| overview | Workout overview: an exercise swiped again, the sheet asks | 2.0 | 1.8 | 2.3 |
| feed | Graph page (volume): read the chart with a finger | 2.7 | 1.8 | 1.9 |
| splits | Split menu: open | 1.7 | 1.8 | 2.1 |
| overview | Workout menu: open | 1.9 | 1.8 | 2.1 |
| number entry | Keypad with ruler: dragged a little and let go, settles back | 1.9 | 1.8 | 2.1 |
| splits | Import split page: close | 1.7 | 1.8 | 2.1 |
| superset editor | Split day editor, exercise menu: close | 2.1 | 1.8 | 1.8 |
| feed | Graph exercise picker: fling up | 2.1 | 1.8 | 1.9 |
| edit workout | Edit workout, started sheet: close | 1.3 | 1.8 | 2.2 |
| records | Past workout with a PR: unfold the exercise | 1.7 | 1.8 | 6.4 |
| day editor | Set target sheet: close | 1.8 | 1.8 | 2.1 |
| swap | Choose exercise page: another one picked | 2.2 | 1.8 | 2.2 |
| exercise page | Exercise page: fling up | 1.5 | 1.8 | 1.9 |
| history | History filters: fling down | 1.8 | 1.8 | 2.0 |
| past workout | Past workout page: fling down | 1.3 | 1.8 | 2.1 |
| splits | Delete split sheet: open | 1.9 | 1.8 | 1.9 |
| exercises | Exercises (Recent): fling up | 1.6 | 1.8 | 10.3 |
| swap | Exercise page with the gym conversion card: slow scroll | 1.8 | 1.7 | 2.5 |
| settings | Edit gym sheet: keyboard down | 2.3 | 1.7 | 2.6 |
| feed | Feed graphs scope menu: open | 1.7 | 1.7 | 1.8 |
| records | PR: back to the overview | 1.8 | 1.7 | 1.8 |
| exercises | New exercise page: slow scroll | 1.8 | 1.7 | 1.8 |
| superset | Superset page (list): fling down | 1.6 | 1.7 | 2.9 |
| swap | Swap menu: open | 1.8 | 1.7 | 2.2 |
| shell | switch to the Workout tab | 2.7 | 1.7 | 1.8 |
| splits | Splits: fling down | 1.6 | 1.7 | 4.5 |
| records | Past workout with a PR: fold the exercise | 1.6 | 1.7 | 1.8 |
| exercise page | Exercise page: close | 1.9 | 1.7 | 1.8 |
| settings | Logging sets: supersets to List | 4.9 | 1.7 | 2.0 |
| feed | Graph page: slow scroll | 2.5 | 1.7 | 1.9 |
| day editor | Split day menu: open | 1.5 | 1.7 | 1.9 |
| day editor | Split day menu: close | 1.5 | 1.7 | 1.9 |
| feed | Progression page: fling up | 1.4 | 1.7 | 2.3 |
| start | Start view: fling down | 1.7 | 1.7 | 2.6 |
| swap | Exercise page with the gym conversion card: fling up | 1.8 | 1.7 | 1.9 |
| feed | Graph exercise picker: close | 1.6 | 1.7 | 2.1 |
| splits | Splits: fling up | 1.5 | 1.7 | 5.8 |
| exercises | Exercise profile: close | 1.6 | 1.7 | 2.0 |
| edit workout | Edit workout page: fling down | 1.4 | 1.7 | 4.3 |
| overview | Exercise picker: fling up | 1.9 | 1.7 | 1.7 |
| number entry | Keypad with steppers: dragged a little and let go, settles back | 2.1 | 1.7 | 2.1 |
| exercises | Exercise group page: close | 1.5 | 1.7 | 1.9 |
| exercises | Movement page: close | 2.1 | 1.7 | 1.7 |
| splits | New split sheet: fling up | 1.4 | 1.6 | 1.9 |
| splits | Split day peek card (mouse hover): in | 1.7 | 1.6 | 2.3 |
| hold | Hold: counting on its row, 2 s | 2.2 | 1.6 | 1.9 |
| shell | switch to the Splits tab | 1.7 | 1.6 | 1.7 |
| day editor | Movement picker: fling down | 1.8 | 1.6 | 5.6 |
| feed | Graph page (1RM PR): read the chart with a finger | 2.9 | 1.6 | 2.1 |
| past workout | Past workout: fold an exercise | 1.7 | 1.6 | 2.0 |
| exercise page | Exercise page: fling down | 1.7 | 1.6 | 1.7 |
| day editor | Movement picker: fling up | 1.9 | 1.6 | 2.2 |
| feed | Graph page: read the chart with a finger | 2.8 | 1.6 | 2.0 |
| superset | Superset page (list): fling up | 1.8 | 1.6 | 1.8 |
| shell | switch to the Feed tab | 3.7 | 1.6 | 1.8 |
| swap | Exercise page with the gym conversion card: fling down | 1.6 | 1.6 | 1.9 |
| exercise page | Exercise menu: open | 1.6 | 1.6 | 1.8 |
| exercises | Exercises (Movement): fling down | 1.8 | 1.6 | 6.3 |
| day editor | Split day editor: fling down | 1.5 | 1.6 | 1.7 |
| splits | Split day peek card (mouse hover): out | 1.6 | 1.6 | 1.9 |
| splits | Import split page: fling up | 1.5 | 1.6 | 2.0 |
| overview | Discard workout sheet: open | 1.9 | 1.6 | 3.1 |
| exercises | Exercises (Movement): fling up | 1.9 | 1.6 | 1.9 |
| settings | Date picker: close | 1.6 | 1.6 | 4.1 |
| feed | Progression page: slow scroll | 1.4 | 1.6 | 2.0 |
| exercises | Exercises (Recent): fling down | 1.6 | 1.6 | 2.9 |
| settings | Logging sets: supersets to Tabs | 5.0 | 1.6 | 1.7 |
| edit workout | Edit workout page: fling up | 1.4 | 1.6 | 2.4 |
| settings | Logging sets page: fling down | 1.5 | 1.6 | 1.7 |
| overview | Exercise picker: slow scroll | 1.5 | 1.5 | 2.7 |
| exercises | Exercises (Equipment): slow scroll | 1.3 | 1.5 | 2.1 |
| exercises | Exercise profile with Across gyms: fling down | 1.6 | 1.5 | 1.6 |
| swap | Gym factor sheet: close | 1.4 | 1.5 | 2.2 |
| overview | Workout overview: an exercise swiped open on Delete | 2.0 | 1.5 | 1.7 |
| history | History search results: slow scroll | 1.6 | 1.5 | 3.0 |
| exercise page | Rest timer: runs out | 1.6 | 1.5 | 1.8 |
| past workout | Past workout menu: open | 1.8 | 1.5 | 2.0 |
| swap | Choose exercise page: fling up | 1.9 | 1.5 | 1.7 |
| edit workout | Edit workout, gym sheet: close | 1.4 | 1.5 | 1.7 |
| overview | Workout overview at rest, 3 s | 1.4 | 1.5 | 1.6 |
| day editor | Movement picker: slow scroll | 1.6 | 1.5 | 2.0 |
| swap | Choose exercise page: fling down | 2.0 | 1.5 | 1.5 |
| exercise page | Remove exercise sheet: open | 2.0 | 1.5 | 2.3 |
| shell | first open of the Feed tab | 3.8 | 1.5 | 1.5 |
| exercises | Exercise profile with Across gyms: close | 1.6 | 1.5 | 1.9 |
| shell | switch to the Exercises tab | 3.1 | 1.5 | 1.7 |
| settings | Training block page: close | 1.3 | 1.5 | 2.0 |
| settings | Settings page: fling up | 1.5 | 1.5 | 1.6 |
| exercises | Exercise profile with Across gyms: slow scroll | 1.8 | 1.5 | 1.7 |
| day editor | Split day editor: fling up | 1.6 | 1.5 | 1.5 |
| exercises | Exercises (Muscle): fling up | 1.9 | 1.5 | 2.0 |
| exercises | Exercise profile: fling up | 1.6 | 1.5 | 1.5 |
| exercises | Exercises (Muscle): fling down | 1.8 | 1.5 | 7.3 |
| splits | Import split page: fling down | 1.3 | 1.5 | 3.6 |
| overview | Workout overview: fling up | 1.6 | 1.5 | 1.6 |
| exercises | Exercises (Equipment): fling up | 1.5 | 1.5 | 1.8 |
| exercises | Exercise group page: fling up | 1.6 | 1.5 | 1.8 |
| edit workout | Edit workout, ended sheet: close | 1.8 | 1.4 | 3.5 |
| settings | Logging sets page: close | 1.6 | 1.4 | 1.5 |
| start | Start view: fling up | 1.5 | 1.4 | 2.5 |
| start | Gym sheet: close (1) | 1.3 | 1.4 | 1.5 |
| exercise page | Rest timer: counting down, 4 s | 1.3 | 1.4 | 1.5 |
| exercises | Exercise profile: fling down | 1.4 | 1.4 | 1.5 |
| settings | Settings page: fling down | 1.4 | 1.4 | 1.6 |
| overview | Finish sheet: close | 1.4 | 1.4 | 1.7 |
| feed | Delete graph sheet: close | 1.3 | 1.4 | 1.6 |
| exercise page | Remove exercise sheet: close | 1.7 | 1.4 | 1.5 |
| exercises | Exercises (Equipment): fling down | 1.4 | 1.4 | 1.7 |
| feed | Progression page: fling down | 1.4 | 1.4 | 2.3 |
| exercises | Exercise group page: fling down | 2.0 | 1.4 | 1.6 |
| edit workout | Edit workout note sheet: close | 1.3 | 1.4 | 1.4 |
| start | Gym sheet: close (2) | 1.3 | 1.4 | 1.8 |
| settings | Rep target sheet: close | 1.4 | 1.4 | 1.9 |
| start | Start view: slow scroll | 1.4 | 1.4 | 3.0 |
| feed | Graph exercise picker: slow scroll | 1.4 | 1.4 | 1.4 |
| overview | Exercise picker: a letter typed (4) | 2.3 | 1.4 | 2.0 |
| feed | Progression page: close | 1.4 | 1.4 | 1.6 |
| settings | Logging sets page: fling up | 1.4 | 1.4 | 1.7 |
| superset | Superset page (list): slow scroll | 1.5 | 1.4 | 1.7 |
| settings | New block sheet: close | 1.3 | 1.4 | 1.9 |
| exercises | Exercises (Movement): slow scroll | 1.3 | 1.4 | 4.3 |
| settings | Rest settings: the timer running, 3 s | 1.3 | 1.4 | 1.4 |
| exercise page | Exercise page at rest, 3 s | 1.4 | 1.4 | 1.4 |
| settings | Edit gym sheet: close | 1.5 | 1.4 | 1.5 |
| splits | New split sheet: fling down | 1.5 | 1.4 | 1.8 |
| exercises | Exercise profile: slow scroll | 1.4 | 1.4 | 1.4 |
| past workout | Past workout page: fling up | 1.4 | 1.4 | 1.6 |
| start | Notice swiped away | 1.4 | 1.4 | 1.4 |
| exercises | Exercises (Muscle): slow scroll | 1.4 | 1.3 | 1.6 |
| settings | Gyms page: close | 1.4 | 1.3 | 1.4 |
| splits | Review changes sheet: close | 1.3 | 1.3 | 1.5 |
| splits | Split name sheet: close | 1.6 | 1.3 | 1.9 |
| edit workout | Edit workout page: close | 1.3 | 1.3 | 1.4 |
| settings | Rest settings page: close | 1.4 | 1.3 | 1.5 |
| past workout | Past workout page: close | 1.3 | 1.3 | 1.4 |
| settings | Settings page: slow scroll | 1.2 | 1.3 | 1.4 |
| feed | Edit graph sheet: close | 1.3 | 1.3 | 1.4 |
| past workout | Past workout page: slow scroll | 1.3 | 1.3 | 1.4 |
| feed | Add graph sheet: close | 1.3 | 1.3 | 1.4 |
| swap | Machine setup sheet: close | 1.4 | 1.3 | 1.3 |
| feed | Feed: fling up | 1.5 | 1.3 | 1.5 |
| edit workout | Edit workout discard sheet: close | 1.4 | 1.3 | 1.4 |
| splits | Splits: slow scroll | 1.4 | 1.3 | 1.4 |
| feed | Feed: fling down | 1.5 | 1.3 | 1.6 |
| splits | Import split page: slow scroll | 1.3 | 1.3 | 1.4 |
| edit workout | Edit workout page: slow scroll | 1.3 | 1.3 | 1.5 |
| settings | Backup and export page: close | 1.3 | 1.3 | 1.4 |
| overview | Discard workout sheet: close | 1.3 | 1.3 | 1.5 |
| day editor | Split day editor: slow scroll | 1.3 | 1.3 | 1.4 |
| splits | Split menu: close | 1.2 | 1.3 | 1.6 |
| overview | Workout overview: fling down | 1.5 | 1.3 | 1.4 |
| history | Calendar sheet: close | 1.3 | 1.3 | 1.4 |
| exercise page | Exercise page: slow scroll | 1.4 | 1.3 | 1.4 |
| edit workout | Delete workout sheet: close | 1.3 | 1.3 | 1.3 |
| exercise page | Set note sheet: close | 1.4 | 1.2 | 1.3 |
| settings | Logging sets page: slow scroll | 1.2 | 1.2 | 1.3 |
| start | Start view: another day opens (1) | 1.4 | 1.2 | 1.7 |
| splits | New split sheet: slow scroll | 1.5 | 1.2 | 1.4 |
| start | Train from sheet: close | 1.3 | 1.2 | 1.4 |
| swap | Choose exercise page: slow scroll | 1.5 | 1.2 | 1.4 |
| swap | Swap menu: close | 1.5 | 1.2 | 1.2 |
| overview | Workout overview: slow scroll | 1.1 | 1.2 | 1.3 |
| feed | Feed: slow scroll | 1.2 | 1.2 | 1.4 |
| exercises | Exercise group page: slow scroll | 1.3 | 1.2 | 1.3 |
| edit workout | Edit workout menu: close | 1.2 | 1.2 | 1.4 |
| exercises | Exercises (Recent): slow scroll | 1.2 | 1.2 | 1.4 |
| past workout | Past workout menu: close | 1.2 | 1.2 | 1.3 |
| overview | Workout menu: close | 1.5 | 1.2 | 1.3 |
| history | History: slow scroll | 1.4 | 1.2 | 1.4 |
| feed | Graph page menu: close | 1.3 | 1.1 | 1.3 |
| shell | Workout tab at rest, 2 s | 0.6 | 1.0 | 1.1 |
| history | History filters: slow scroll | 1.5 | 0.9 | 1.0 |
| shell | Splits tab at rest, 2 s | 0.7 | 0.7 | 0.7 |
| shell | History tab at rest, 2 s | 0.6 | 0.6 | 0.7 |
| shell | Exercises tab at rest, 2 s | 0.8 | 0.6 | 0.7 |
| shell | Feed tab at rest, 2 s | 0.5 | 0.5 | 0.6 |
