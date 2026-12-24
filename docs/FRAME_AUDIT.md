# Frame audit, 24 December 2026

The worst UI frame of every page and animation of the app, before and after the work of #172 to #176 to bring them to 4 ms. It replaces the audit of 23 December, whose table is in the history of this file.

| Of 449 rows | Before | After |
|---|---|---|
| Over 6 ms | 69 | 17 |
| Over 4 ms | 161 | 82 |

- **Setup:** profile builds, Pixel 10 Pro emulator (Android 17, 60 Hz, 1280x2856) pinned to the fast cores of the PC, test mode's sample data (14 months), light theme. Before is `5022a63` (#171).
- **Two runs make the table.** 167 rows (Repeats 4: the launch, History, Edit workout, number entry, records, the exercise page and Settings) compare `0a7a82c` (#176) with it in two launches of each build, control 1.6 ms on both sides. The 282 others (Repeats 2) compare `57806eb` (#175) in one launch of each, before first, and the PC was busier for the new build: control 1.5 before, 2.9 after. #176 changed little that these show.
- **Typical** is the median of the worst frame of each repeat, **highest** the worst of all repeats. With two repeats, a difference under 2 ms says little, and one slow frame can lift a row: scrolls and swipes that read 1.5 to 2.5 before and 3 to 5 after are most likely that. In the run with four repeats no row was slower beyond the noise.
- **Do not compare with numbers of another run or day**, only Before with After. Expect a phone to differ.
- **Not measured:** a cold start of the app process, the iOS back swipe, the QR scan camera, system share and file pickers, reduced motion, the dark theme beyond switching to it, and the time the GPU takes.

## Measuring a change

The worst frame in a typical run should take 4 ms or less. That is a target, not a gate: a row that cannot get there without changing how the page looks or behaves is reported, not worked around.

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

## Still over 4 ms, and why

- **The launch**: it is the first frame of the app.
- **A set is logged, opens or folds** (the dock, the keypad, PRs, the rest timer, supersets, Add a round): two rows change size on every frame, with their numbers, so both are laid out and painted again each time. That alone is 3.5 to 4.5 ms a frame, and less needs another motion. On the keypad the first frame also builds what the rows are about to show.
- **The theme changes**: all of the page in view and the bottom bar take new colors on every frame.
- **A page opens** (exercise, superset, day editor, Edit workout, import, choose exercise): the frame that builds what is in view is the first one seen, so it cannot come in over several frames. Spreading Edit workout and the import page further was measured and did not help.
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
- **Actions that wait less, not tried further:** ending an action once the app stands still saved 15% of a run, with the same frames caught. Not worth another rule in the test.

## Every page and animation

Milliseconds, slowest first.

| Area | Page or animation | Before, typical | After, typical | After, highest | Repeats |
|---|---|---|---|---|---|
| shell | launch: first frames, History prebuilt behind the Feed | 25.2 | 21.6 | 23.8 | 4 |
| records | PR: logged on the keypad, its row fills | 10.0 | 8.5 | 9.4 | 4 |
| number entry | Keypad with steppers: Log, it stays up and moves to the next set | 10.2 | 8.3 | 11.5 | 4 |
| number entry | Keypad with ruler: Log, it stays up and moves to the next set | 10.9 | 8.3 | 8.7 | 4 |
| day editor | Split day editor: open | 7.1 | 7.1 | 8.0 | 2 |
| settings | Date picker: open | 5.8 | 7.1 | 7.8 | 4 |
| superset editor | Split day editor: Superset with, from the menu | 7.7 | 6.8 | 8.1 | 2 |
| overview | Exercise picked: its page opens | 12.4 | 6.8 | 7.7 | 2 |
| superset | Superset page (list): open | 12.6 | 6.8 | 8.4 | 2 |
| records | PR: a heavier one logged from the dock, one row drains as the other fills | 9.3 | 6.6 | 8.8 | 4 |
| settings | Settings: theme to Dark | 12.8 | 6.4 | 9.6 | 4 |
| history | History search: open, keyboard up | 6.8 | 6.4 | 7.5 | 4 |
| history | History search: close | 5.5 | 6.4 | 6.7 | 4 |
| splits | Split name sheet: open, keyboard up | 6.4 | 6.3 | 7.4 | 2 |
| splits | Import split page: open | 4.6 | 6.3 | 7.3 | 2 |
| edit workout | Edit workout: keypad slides in | 6.1 | 6.2 | 9.1 | 4 |
| number entry | Phone keyboard: leaves | 7.4 | 6.2 | 10.5 | 4 |
| superset | Superset: Do separately today, one exercise is left on the page | 25.1 | 6.0 | 6.1 | 2 |
| settings | Settings: theme to Light | 12.2 | 5.9 | 7.0 | 4 |
| superset | Superset (list): Log on the keypad, it moves to the other exercise | 8.5 | 5.9 | 6.4 | 2 |
| superset | Superset (tabs): the round done, back to the first tab | 8.6 | 5.7 | 6.0 | 2 |
| day editor | Split day editor: name focused, keyboard up | 8.0 | 5.7 | 6.5 | 2 |
| exercise page | Exercise page: open | 11.8 | 5.6 | 6.6 | 4 |
| edit workout | Edit workout page: open | 8.9 | 5.4 | 5.7 | 4 |
| edit workout | Exercise picker (Edit workout): open | 5.7 | 5.4 | 5.6 | 4 |
| day editor | Set target sheet: open | 4.9 | 5.4 | 6.5 | 2 |
| splits | Splits: Duplicate, a split comes in | 5.5 | 5.4 | 6.9 | 2 |
| hold | Hold: Log | 7.4 | 5.4 | 5.7 | 2 |
| superset | Superset page (tabs): open | 11.4 | 5.3 | 6.1 | 2 |
| superset editor | Split day editor: taken out of the superset, the card splits | 8.0 | 5.3 | 6.5 | 2 |
| overview | Workout overview: an exercise swiped open on Delete | 1.6 | 5.3 | 9.0 | 2 |
| start | Start a workout: the overview comes in | 5.3 | 5.1 | 5.9 | 2 |
| swap | Swapped: its page slides in | 8.7 | 5.1 | 5.2 | 2 |
| overview | Exercise picker: search focused, keyboard up | 9.1 | 5.1 | 6.9 | 2 |
| superset | Superset (list): a set logged, on to the other exercise | 7.7 | 5.0 | 5.6 | 2 |
| superset | Superset (list): the round done, the rest clock comes in | 7.8 | 5.0 | 5.3 | 2 |
| start | Start view: another day opens (2) | 3.2 | 5.0 | 7.4 | 2 |
| edit workout | Edit workout note sheet: open | 6.7 | 4.9 | 9.1 | 4 |
| exercises | Exercises search: a letter typed (1) | 12.2 | 4.9 | 5.2 | 2 |
| superset | Superset (tabs): a set logged, the tabs slide over | 7.2 | 4.9 | 5.0 | 2 |
| day editor | Set target sheet: keypad slides in | 5.5 | 4.9 | 6.0 | 2 |
| exercises | Exercises (Equipment): fling down | 1.9 | 4.9 | 6.8 | 2 |
| exercise page | Rest timer: a set logged, the timer comes in | 7.4 | 4.8 | 6.2 | 4 |
| exercise page | Exercise page: log a set from the dock, the next opens | 8.1 | 4.8 | 5.5 | 4 |
| swap | Choose exercise page: open | 4.7 | 4.8 | 5.6 | 2 |
| day editor | Split day editor: an exercise held and moved down one | 6.7 | 4.8 | 4.9 | 2 |
| exercises | Edit exercise page: slow scroll | 2.4 | 4.8 | 7.7 | 2 |
| exercise page | Exercise page: another set opens, the first folds | 6.2 | 4.7 | 6.3 | 4 |
| hold | Hold: full screen, counting through its target, 7 s | 2.8 | 4.7 | 4.8 | 2 |
| superset | Superset (tabs): the other exercise tapped | 4.9 | 4.7 | 5.4 | 2 |
| feed | Graph exercise picker: open | 5.0 | 4.7 | 5.6 | 2 |
| overview | Workout: gym changed, last times convert | 3.0 | 4.7 | 5.7 | 2 |
| start | Notice: Undo | 4.7 | 4.7 | 5.1 | 2 |
| feed | Feed graphs: scope to Overall | 3.7 | 4.7 | 5.8 | 2 |
| superset | Superset menu: close | 4.6 | 4.7 | 4.8 | 2 |
| edit workout | Edit workout: Add set | 4.7 | 4.7 | 4.9 | 4 |
| exercise page | Exercise page: Next slides in the next exercise | 9.6 | 4.6 | 5.0 | 4 |
| superset editor | Split day editor: an exercise dropped on another, a superset is made | 6.5 | 4.6 | 4.6 | 2 |
| shell | first open of the Workout tab | 4.2 | 4.6 | 4.6 | 2 |
| edit workout | Edit workout, name sheet: open | 7.0 | 4.6 | 5.3 | 4 |
| number entry | Keypad with ruler: slides in | 4.6 | 4.5 | 8.4 | 4 |
| swap | Movement row: its exercises open | 6.0 | 4.5 | 4.9 | 2 |
| overview | Workout overview: an exercise held and moved up two | 4.1 | 4.5 | 4.7 | 2 |
| history | History search: a letter typed (1) | 5.6 | 4.5 | 5.0 | 4 |
| number entry | Keypad with steppers: Next, to the reps | 4.3 | 4.5 | 4.7 | 4 |
| settings | Logging sets page: open | 5.4 | 4.4 | 4.8 | 4 |
| feed | Graph page: open | 5.4 | 4.4 | 4.5 | 2 |
| swap | Choose exercise page: fling up | 1.8 | 4.4 | 7.0 | 2 |
| start | Gym sheet: Add a gym, keyboard up | 2.0 | 4.4 | 6.7 | 2 |
| feed | Feed graphs: range to 1Y | 4.8 | 4.4 | 5.2 | 2 |
| superset editor | Split day editor: a superset held and moved up one | 3.2 | 4.4 | 4.4 | 2 |
| exercises | Exercise profile with Across gyms: open | 3.5 | 4.3 | 4.8 | 2 |
| exercises | Exercises: to the Recent view | 7.2 | 4.3 | 4.9 | 2 |
| day editor | Split day editor: a removed exercise restored | 5.8 | 4.3 | 4.5 | 2 |
| exercise page | Set note sheet: open, keyboard up | 8.8 | 4.3 | 6.0 | 4 |
| exercises | Edit exercise page: open | 9.8 | 4.2 | 4.8 | 2 |
| hold | Hold: Add weight, the keypad comes in | 4.3 | 4.2 | 4.3 | 2 |
| superset | Superset (tabs): the switch dragged back | 4.1 | 4.2 | 4.2 | 2 |
| number entry | Phone keyboard: comes in with its bar | 9.3 | 4.2 | 7.5 | 4 |
| edit workout | Edit workout, started sheet: open | 5.4 | 4.2 | 4.6 | 4 |
| superset | Superset (list): Add a round | 8.7 | 4.1 | 4.4 | 2 |
| number entry | Keypad with ruler: the ruler flung | 4.0 | 4.1 | 6.6 | 4 |
| exercise page | Exercise menu: close | 4.2 | 4.0 | 4.6 | 4 |
| overview | Finish sheet: close | 2.9 | 4.0 | 6.7 | 2 |
| exercises | Exercise group page: open | 4.8 | 4.0 | 4.6 | 2 |
| exercises | New exercise page: open | 8.0 | 4.0 | 4.1 | 2 |
| day editor | Movement picker: open | 5.8 | 4.0 | 4.3 | 2 |
| feed | Progression page: slow scroll | 1.5 | 4.0 | 5.3 | 2 |
| superset | Workout overview: a superset held and moved to the top | 5.6 | 4.0 | 4.1 | 2 |
| day editor | Split day editor: a set held, dragged and dropped | 5.7 | 4.0 | 5.1 | 2 |
| feed | Graph exercise picker: fling down | 3.1 | 4.0 | 5.0 | 2 |
| exercises | Exercises search: a letter typed (2) | 5.5 | 4.0 | 4.1 | 2 |
| number entry | Keypad with steppers: slides in | 4.1 | 4.0 | 4.7 | 4 |
| number entry | Keypad with steppers: a step | 2.9 | 4.0 | 4.6 | 4 |
| edit workout | Edit workout: a set opens | 4.0 | 3.9 | 4.1 | 4 |
| number entry | Keypad with steppers: + held, steps repeat | 3.3 | 3.9 | 5.2 | 4 |
| history | Calendar: a day picked, the sheet leaves and the list glides | 4.4 | 3.9 | 6.9 | 4 |
| settings | Edit gym sheet: open | 3.7 | 3.9 | 4.5 | 4 |
| exercise page | Exercise page: the set before opens again | 4.3 | 3.9 | 4.0 | 4 |
| swap | Movement: Use, the exercise slides in | 12.8 | 3.9 | 4.1 | 2 |
| past workout | Past workout page: fling down | 1.9 | 3.9 | 5.1 | 2 |
| overview | Workout overview: an exercise swiped again, the sheet asks | 1.9 | 3.9 | 4.1 | 2 |
| overview | Exercise picker: open | 4.3 | 3.9 | 4.1 | 2 |
| swap | Gym factor sheet: open | 4.1 | 3.9 | 3.9 | 2 |
| feed | Feed graphs: range to 1M | 6.7 | 3.9 | 4.0 | 2 |
| exercise page | Set note sheet: keyboard down | 8.6 | 3.9 | 5.3 | 4 |
| number entry | Keypad with ruler: Next, to the reps | 4.4 | 3.9 | 10.8 | 4 |
| history | History filters sheet: close | 6.3 | 3.8 | 4.7 | 4 |
| history | History filters sheet: open | 6.0 | 3.8 | 4.1 | 4 |
| exercise page | Exercise page: switch a set to a warm-up | 6.9 | 3.8 | 4.1 | 4 |
| settings | New block sheet: open | 3.5 | 3.8 | 4.3 | 4 |
| exercise page | Exercise page: the last set logged, the dock turns to Next | 7.8 | 3.8 | 4.4 | 4 |
| start | Start view: another split shown | 3.7 | 3.8 | 4.3 | 2 |
| hold | Hold: the clock shrinks back | 4.2 | 3.8 | 4.2 | 2 |
| exercises | New exercise page: fling up | 2.7 | 3.8 | 4.9 | 2 |
| start | Finish with nothing logged: back to Start, the notice in | 2.7 | 3.8 | 4.9 | 2 |
| history | Discard workout: confirmed, back to Start | 3.7 | 3.8 | 8.1 | 4 |
| exercises | Exercises: to the Equipment view | 6.8 | 3.8 | 4.3 | 2 |
| feed | Graph page (1RM PR): range to All | 5.1 | 3.8 | 4.2 | 2 |
| settings | Settings page: open | 4.7 | 3.8 | 4.4 | 4 |
| records | Save workout with a PR: back to Start | 4.4 | 3.7 | 6.6 | 4 |
| exercise page | Exercise page: Add set | 8.2 | 3.7 | 4.7 | 4 |
| edit workout | Edit workout: first change, save bar slides up | 4.4 | 3.7 | 4.4 | 4 |
| swap | Machine setup sheet: open, keyboard up | 7.7 | 3.7 | 3.9 | 2 |
| splits | New split sheet: open | 4.2 | 3.7 | 4.4 | 2 |
| overview | Save workout: back to Start | 5.2 | 3.7 | 3.9 | 2 |
| feed | Graph page (1RM PR): range to 1Y | 5.5 | 3.7 | 4.1 | 2 |
| shell | first open of the History tab | 4.6 | 3.7 | 3.7 | 2 |
| past workout | Past workout page: open from History | 5.2 | 3.7 | 4.5 | 2 |
| feed | Feed graphs: scope to This block | 4.9 | 3.7 | 4.1 | 2 |
| history | Calendar sheet: open | 4.4 | 3.7 | 4.6 | 4 |
| settings | Rep target sheet: open | 3.0 | 3.7 | 3.9 | 4 |
| settings | Logging sets: number entry to Steppers, the preview crossfades | 6.3 | 3.7 | 4.3 | 4 |
| overview | Finish sheet: open | 2.5 | 3.6 | 4.8 | 2 |
| hold | Hold: Stop | 5.3 | 3.6 | 3.6 | 2 |
| superset editor | Superset rest sheet: open | 2.5 | 3.6 | 4.7 | 2 |
| feed | Graph page (volume): range to 3M | 6.1 | 3.6 | 3.9 | 2 |
| exercises | Exercise profile: every PR shown | 1.8 | 3.6 | 4.7 | 2 |
| edit workout | Edit workout, ended sheet: open | 4.2 | 3.6 | 4.4 | 4 |
| history | Calendar: glide back to this month | 3.3 | 3.6 | 4.0 | 4 |
| settings | Rest settings: to Timer, the default rest grows in | 4.8 | 3.6 | 4.8 | 4 |
| exercise page | Exercise page: switch it back | 6.2 | 3.5 | 3.7 | 4 |
| number entry | Keypad with ruler: the ruler dragged | 3.8 | 3.5 | 3.8 | 4 |
| exercises | Exercise profile: open | 3.4 | 3.5 | 4.3 | 2 |
| hold | Hold: the clock fills the screen | 4.1 | 3.5 | 4.4 | 2 |
| feed | Graph page: range to 3M | 5.0 | 3.5 | 3.7 | 2 |
| feed | Feed graphs: range to All | 4.7 | 3.5 | 4.3 | 2 |
| feed | Edit graph sheet: open | 3.0 | 3.5 | 3.9 | 2 |
| exercises | Exercises: to the Movement view | 7.3 | 3.5 | 3.6 | 2 |
| history | History: show earlier workouts | 3.4 | 3.5 | 4.0 | 4 |
| settings | Settings: weight unit to lb | 7.1 | 3.5 | 4.4 | 4 |
| history | History: restore a workout, to the Workout tab | 4.7 | 3.4 | 5.4 | 4 |
| edit workout | Edit workout: another set opens, the first folds | 3.6 | 3.4 | 4.1 | 4 |
| shell | first open of the Exercises tab | 14.3 | 3.4 | 3.4 | 2 |
| feed | Graph page: range to All | 5.2 | 3.4 | 3.5 | 2 |
| splits | Split QR page: close | 2.2 | 3.4 | 4.2 | 2 |
| exercises | Exercises search: focused, keyboard up | 5.0 | 3.4 | 3.5 | 2 |
| number entry | Keypad with steppers: flicked down | 2.9 | 3.4 | 4.2 | 4 |
| number entry | Keypad with ruler: slides out | 2.9 | 3.4 | 4.5 | 4 |
| history | History search: a letter typed (2) | 4.7 | 3.3 | 3.5 | 4 |
| edit workout | Edit workout: a set swiped away | 3.6 | 3.3 | 4.0 | 4 |
| records | Past workout page with a PR: open | 3.6 | 3.3 | 4.3 | 4 |
| settings | Backup and export page: open | 3.0 | 3.3 | 4.6 | 4 |
| feed | Graph page: range to 1M | 6.0 | 3.3 | 3.4 | 2 |
| day editor | Split day editor: an exercise swiped away | 6.0 | 3.3 | 3.6 | 2 |
| exercises | Movement page: open | 5.9 | 3.3 | 3.4 | 2 |
| settings | Gyms page: open | 3.3 | 3.3 | 3.8 | 4 |
| settings | Logging sets: number entry to Ruler, the preview crossfades | 6.8 | 3.2 | 3.9 | 4 |
| number entry | Keypad with steppers: the handle dragged up and down | 3.2 | 3.2 | 4.5 | 4 |
| number entry | Keypad with ruler: a digit typed | 3.0 | 3.2 | 3.5 | 4 |
| edit workout | Edit workout: Undo | 3.6 | 3.2 | 3.5 | 4 |
| feed | Graph page: range to 1Y | 5.9 | 3.2 | 3.5 | 2 |
| feed | Feed graphs: range to 3M | 4.0 | 3.2 | 3.6 | 2 |
| exercises | Exercise group page: slow scroll | 1.7 | 3.2 | 3.3 | 2 |
| feed | Graph page: fling down | 5.2 | 3.2 | 3.2 | 2 |
| exercises | Exercises (Movement): fling up | 2.9 | 3.2 | 4.6 | 2 |
| feed | Graph page (volume): range to 1Y | 6.5 | 3.2 | 3.2 | 2 |
| number entry | Phone keyboard: + beside the open set | 3.1 | 3.2 | 4.5 | 4 |
| edit workout | Edit workout: a keypad step | 3.5 | 3.2 | 3.5 | 4 |
| records | PR: the digit that beats the best, "over your best" comes in | 3.1 | 3.1 | 3.6 | 4 |
| feed | Graph page (1RM PR): range to 3M | 5.1 | 3.1 | 3.7 | 2 |
| exercises | Exercises search: a letter typed (4) | 4.4 | 3.1 | 3.3 | 2 |
| feed | Progression page: fling up | 1.8 | 3.1 | 4.0 | 2 |
| feed | Add graph sheet: open | 2.5 | 3.1 | 4.1 | 2 |
| start | Start view: another day opens (3) | 2.9 | 3.1 | 3.6 | 2 |
| splits | Splits: a day held and moved up one, unsaved strip in | 3.8 | 3.1 | 3.4 | 2 |
| edit workout | Edit workout: set switched to a warm-up | 3.4 | 3.0 | 3.5 | 4 |
| hold | Hold: a 5 second step | 2.9 | 3.0 | 3.4 | 2 |
| past workout | Past workout menu: open | 1.4 | 3.0 | 4.3 | 2 |
| splits | Splits: Make current, the splits slide | 6.3 | 3.0 | 3.6 | 2 |
| hold | Hold: Start hold, the clock grows over the row | 4.8 | 3.0 | 3.3 | 2 |
| day editor | Movement picker: close | 3.0 | 3.0 | 3.4 | 2 |
| feed | Graph page (volume): range to All | 5.2 | 3.0 | 3.0 | 2 |
| splits | Split QR page: open | 16.9 | 2.9 | 3.0 | 2 |
| edit workout | Edit workout, gym sheet: open | 2.6 | 2.9 | 3.4 | 4 |
| exercises | Exercise profile: fling down | 2.7 | 2.9 | 3.4 | 2 |
| exercises | Exercises: to the Muscle view | 5.9 | 2.9 | 2.9 | 2 |
| exercise page | Exercise page: fling up | 1.6 | 2.9 | 4.2 | 4 |
| history | Calendar: swipe to the month before (1) | 3.1 | 2.8 | 3.3 | 4 |
| history | History filters: a handle dragged on the length histogram | 2.9 | 2.8 | 2.9 | 4 |
| edit workout | Edit workout: keypad slides out | 3.3 | 2.8 | 4.2 | 4 |
| shell | first open of the Feed tab | 4.2 | 2.8 | 2.8 | 2 |
| feed | Progression page: open | 3.6 | 2.8 | 3.2 | 2 |
| past workout | Past workout page: fling up | 1.8 | 2.8 | 3.7 | 2 |
| number entry | Keypad with steppers: a digit typed | 2.8 | 2.8 | 2.8 | 4 |
| exercises | Edit exercise page: fling up | 4.8 | 2.8 | 3.0 | 2 |
| exercises | Exercise group page: fling down | 1.9 | 2.8 | 4.3 | 2 |
| settings | Logging sets: number entry to Phone, the preview crossfades | 6.1 | 2.7 | 3.1 | 4 |
| day editor | Split day editor: a set dragged onto the bin | 5.6 | 2.7 | 2.9 | 2 |
| splits | Split renamed in place: the field, keyboard up | 8.1 | 2.7 | 2.9 | 2 |
| shell | switch to the Workout tab | 3.0 | 2.7 | 2.7 | 2 |
| day editor | Split day editor: close | 2.7 | 2.7 | 2.8 | 2 |
| exercises | Exercises (Muscle): fling down | 1.6 | 2.7 | 3.3 | 2 |
| hold | Hold: the keypad leaves | 3.0 | 2.7 | 3.4 | 2 |
| splits | Import split page: fling up | 2.6 | 2.7 | 3.6 | 2 |
| number entry | Keypad with steppers: slides out | 2.5 | 2.6 | 3.1 | 4 |
| records | Finish sheet with a PR: open | 2.7 | 2.6 | 6.1 | 4 |
| number entry | Keypad with ruler: flicked down | 3.2 | 2.6 | 3.8 | 4 |
| settings | Training block page: open | 2.5 | 2.6 | 3.2 | 4 |
| history | Calendar: drag slowly to the month before | 2.6 | 2.6 | 2.9 | 4 |
| overview | Exercise picker: fling down | 2.8 | 2.6 | 2.7 | 2 |
| splits | Review changes sheet: open | 2.4 | 2.6 | 2.7 | 2 |
| exercises | Exercises search: a letter typed (3) | 2.7 | 2.6 | 2.9 | 2 |
| splits | Splits: Undo, the strip leaves | 3.7 | 2.6 | 2.7 | 2 |
| overview | Exercise picker: fling up | 1.8 | 2.6 | 3.3 | 2 |
| feed | Feed: fling up | 2.9 | 2.6 | 3.3 | 2 |
| exercises | New exercise page: slow scroll | 1.9 | 2.6 | 3.2 | 2 |
| day editor | Movement picker: fling up | 7.9 | 2.6 | 2.8 | 2 |
| shell | first open of the Splits tab | 6.0 | 2.6 | 2.6 | 2 |
| day editor | Split day editor: Add set, save bar slides up | 7.1 | 2.6 | 2.9 | 2 |
| splits | Share split sheet: open | 2.9 | 2.6 | 3.0 | 2 |
| records | Edit workout: the PR set turned into a warm-up, the mark moves | 3.1 | 2.6 | 2.8 | 4 |
| settings | Edit gym sheet: keyboard up | 3.9 | 2.5 | 3.1 | 4 |
| settings | Rest settings page: open | 2.9 | 2.5 | 3.1 | 4 |
| edit workout | Edit workout: rate a set | 3.1 | 2.5 | 2.8 | 4 |
| feed | Graph exercise picker: fling up | 1.7 | 2.5 | 3.2 | 2 |
| splits | Splits: a day swiped away | 3.6 | 2.5 | 3.1 | 2 |
| day editor | Rest sheet: open | 2.3 | 2.5 | 2.6 | 2 |
| superset | Superset page (list): fling down | 1.6 | 2.5 | 3.3 | 2 |
| exercises | Exercises search: cleared, the hub comes back | 5.4 | 2.5 | 2.8 | 2 |
| exercises | Edit exercise page: close | 1.7 | 2.5 | 2.9 | 2 |
| splits | Splits: fling up | 2.6 | 2.4 | 2.6 | 2 |
| swap | Exercise page with the gym conversion card: fling up | 3.5 | 2.4 | 2.4 | 2 |
| feed | Graph page: close | 2.4 | 2.4 | 2.8 | 2 |
| day editor | Set target sheet: keypad slides out | 3.0 | 2.4 | 2.6 | 2 |
| overview | Workout overview: the exercise removed, its row closes | 2.7 | 2.4 | 2.8 | 2 |
| superset | Superset page (list): fling up | 1.6 | 2.4 | 2.6 | 2 |
| edit workout | Delete workout sheet: open | 2.3 | 2.4 | 2.6 | 4 |
| exercise page | Exercise page: fling down | 1.8 | 2.3 | 3.0 | 4 |
| exercise page | Exercise page: a set swiped away | 7.4 | 2.3 | 3.5 | 4 |
| exercises | New exercise: Timed switched | 5.3 | 2.3 | 2.5 | 2 |
| splits | New split sheet: fling down | 2.9 | 2.3 | 3.0 | 2 |
| exercises | Edit exercise page: fling down | 2.3 | 2.3 | 2.4 | 2 |
| splits | Split renamed in place: Done | 4.7 | 2.3 | 2.4 | 2 |
| splits | Splits: fling down | 2.0 | 2.3 | 3.0 | 2 |
| day editor | Split day editor: keyboard down | 6.9 | 2.3 | 2.4 | 2 |
| exercises | Exercises (Movement): fling down | 4.1 | 2.3 | 2.7 | 2 |
| exercises | New exercise page: fling down | 2.8 | 2.3 | 2.4 | 2 |
| day editor | Rest sheet: close | 2.1 | 2.3 | 2.6 | 2 |
| day editor | Movement picker: one ticked | 2.5 | 2.3 | 2.5 | 2 |
| overview | Workout gym sheet: open | 2.4 | 2.3 | 2.6 | 2 |
| feed | Graph page: fling up | 4.7 | 2.3 | 2.4 | 2 |
| history | History search results: fling down | 2.3 | 2.3 | 2.7 | 4 |
| history | History filters: a split let go | 3.3 | 2.3 | 2.6 | 4 |
| settings | Logging sets: a switch (2) | 5.2 | 2.3 | 2.5 | 4 |
| exercise page | Exercise page: rate a set | 4.1 | 2.2 | 4.0 | 4 |
| history | Calendar: swipe to the month before (2) | 2.5 | 2.2 | 3.2 | 4 |
| history | History: fling up | 2.2 | 2.2 | 3.2 | 4 |
| overview | Exercise picker: every muscle group again | 2.8 | 2.2 | 2.3 | 2 |
| exercises | Exercise profile with Across gyms: fling down | 4.6 | 2.2 | 2.6 | 2 |
| exercises | Exercises (Equipment): fling up | 2.6 | 2.2 | 2.3 | 2 |
| day editor | Movement picker: fling down | 2.4 | 2.2 | 2.7 | 2 |
| past workout | Past workout: fold an exercise | 1.8 | 2.2 | 2.6 | 2 |
| start | Gym sheet: open | 2.3 | 2.2 | 2.4 | 2 |
| settings | Logging sets: a switch (1) | 5.1 | 2.2 | 2.4 | 4 |
| feed | Progression page: fling down | 1.6 | 2.2 | 2.5 | 2 |
| edit workout | Edit workout menu: open | 2.2 | 2.2 | 2.4 | 4 |
| overview | Exercise picker: a muscle group picked | 3.1 | 2.2 | 2.4 | 2 |
| exercises | New exercise page: close | 1.7 | 2.2 | 2.4 | 2 |
| exercises | Exercise profile with Across gyms: fling up | 3.4 | 2.2 | 2.7 | 2 |
| swap | Choose exercise page: fling down | 2.0 | 2.2 | 2.4 | 2 |
| settings | Settings page: close | 3.6 | 2.2 | 4.1 | 4 |
| settings | Logging sets: supersets to List | 4.4 | 2.2 | 4.1 | 4 |
| superset editor | Split day editor, exercise menu: open | 2.3 | 2.1 | 2.2 | 2 |
| exercises | Exercise profile: close | 1.6 | 2.1 | 2.3 | 2 |
| feed | Graph page menu: open | 2.0 | 2.1 | 2.2 | 2 |
| splits | Delete split sheet: close | 2.0 | 2.1 | 2.3 | 2 |
| feed | Feed: fling down | 3.6 | 2.1 | 2.8 | 2 |
| start | Train from sheet: open | 2.4 | 2.1 | 2.5 | 2 |
| start | Gym sheet: close (2) | 1.2 | 2.1 | 2.9 | 2 |
| splits | Split menu: open | 2.3 | 2.1 | 2.5 | 2 |
| exercises | Exercise group page: fling up | 4.2 | 2.1 | 2.3 | 2 |
| exercises | Exercises (Muscle): slow scroll | 1.3 | 2.1 | 2.8 | 2 |
| splits | Import split page: fling down | 4.2 | 2.1 | 2.5 | 2 |
| day editor | Split day menu: open | 1.4 | 2.1 | 2.2 | 2 |
| shell | tab glow dragged across the bar and let go | 3.7 | 2.1 | 2.3 | 2 |
| history | History search results: fling up | 2.3 | 2.0 | 6.6 | 4 |
| history | History: fling down | 2.0 | 2.0 | 5.6 | 4 |
| history | History search: a letter typed (3) | 2.2 | 2.0 | 2.8 | 4 |
| exercises | Exercises (Movement): slow scroll | 1.9 | 2.0 | 2.9 | 2 |
| day editor | Split day editor: slow scroll | 1.4 | 2.0 | 2.8 | 2 |
| splits | Splits: a removed day restored | 3.0 | 2.0 | 2.1 | 2 |
| splits | Delete split sheet: open | 1.5 | 2.0 | 2.1 | 2 |
| day editor | Split day editor: fling up | 3.8 | 2.0 | 2.4 | 2 |
| overview | Exercise picker: a letter typed (3) | 2.8 | 2.0 | 2.1 | 2 |
| day editor | Split day editor: an exercise swiped open on Delete | 1.7 | 2.0 | 2.3 | 2 |
| hold | Hold: counting on its row, 2 s | 2.2 | 2.0 | 2.0 | 2 |
| settings | Rest settings: to Stopwatch, it leaves | 4.1 | 2.0 | 2.2 | 4 |
| past workout | Past workout: unfold an exercise | 1.9 | 2.0 | 2.0 | 2 |
| swap | Choose exercise page: another one picked | 1.8 | 2.0 | 2.1 | 2 |
| splits | Split day peek card (mouse hover): in | 1.6 | 2.0 | 2.2 | 2 |
| superset | Superset menu: open | 1.9 | 2.0 | 2.1 | 2 |
| history | History filters: fling down | 2.1 | 1.9 | 2.0 | 4 |
| edit workout | Exercise picker (Edit workout): close | 2.2 | 1.9 | 1.9 | 4 |
| history | History filters: a split picked | 2.7 | 1.9 | 6.8 | 4 |
| edit workout | Edit workout discard sheet: open | 1.8 | 1.9 | 2.0 | 4 |
| overview | Workout menu: close | 1.3 | 1.9 | 2.4 | 2 |
| exercises | Exercise profile: fling up | 1.9 | 1.9 | 2.0 | 2 |
| day editor | Split day menu: close | 1.6 | 1.9 | 2.0 | 2 |
| history | History search: a letter typed (4) | 2.1 | 1.9 | 2.2 | 4 |
| edit workout | Edit workout: a set swiped open on Delete | 2.0 | 1.9 | 2.3 | 4 |
| overview | Exercise picker: a letter typed (1) | 3.1 | 1.9 | 1.9 | 2 |
| superset editor | Superset rest sheet: close | 1.9 | 1.9 | 2.0 | 2 |
| exercises | Exercise profile with Across gyms: close | 1.8 | 1.9 | 2.0 | 2 |
| feed | Feed: slow scroll | 1.1 | 1.9 | 2.5 | 2 |
| settings | Edit gym sheet: keyboard down | 3.1 | 1.8 | 7.2 | 4 |
| exercise page | Exercise page: close | 1.9 | 1.8 | 2.0 | 4 |
| history | switch to the History tab with a workout to restore | 2.8 | 1.8 | 2.1 | 4 |
| number entry | Keypad with ruler: dragged a little and let go, settles back | 2.7 | 1.8 | 1.9 | 4 |
| swap | Exercise page with the gym conversion card: slow scroll | 2.2 | 1.8 | 2.0 | 2 |
| feed | Graph exercise picker: slow scroll | 2.4 | 1.8 | 2.2 | 2 |
| feed | Feed graphs scope menu: open | 1.6 | 1.8 | 2.1 | 2 |
| splits | Import split page: slow scroll | 1.3 | 1.8 | 2.4 | 2 |
| start | Notice swiped away | 1.3 | 1.8 | 1.9 | 2 |
| overview | Exercise picker: slow scroll | 2.3 | 1.8 | 2.0 | 2 |
| overview | Workout menu: open | 1.9 | 1.8 | 1.9 | 2 |
| swap | Swap menu: open | 2.0 | 1.8 | 2.1 | 2 |
| splits | Import split page: close | 1.9 | 1.8 | 1.9 | 2 |
| shell | switch to the Exercises tab | 3.0 | 1.8 | 1.8 | 2 |
| settings | Logging sets: supersets to Tabs | 5.3 | 1.8 | 2.0 | 4 |
| day editor | Set target sheet: close | 1.7 | 1.8 | 2.0 | 2 |
| start | Start view: fling down | 1.7 | 1.8 | 1.8 | 2 |
| splits | Splits: a day swiped open on Delete | 2.9 | 1.8 | 1.8 | 2 |
| overview | Exercise picker: a letter typed (2) | 2.8 | 1.8 | 1.8 | 2 |
| exercises | Exercise profile: slow scroll | 2.2 | 1.8 | 2.0 | 2 |
| shell | switch to the History tab | 3.7 | 1.8 | 1.8 | 2 |
| edit workout | Edit workout, name sheet: close | 1.8 | 1.8 | 5.1 | 4 |
| settings | Logging sets page: fling down | 1.5 | 1.8 | 5.0 | 4 |
| edit workout | Edit workout, ended sheet: close | 1.3 | 1.8 | 2.9 | 4 |
| history | History filters: fling up | 1.9 | 1.7 | 2.1 | 4 |
| settings | Rest settings page: close | 1.5 | 1.7 | 4.3 | 4 |
| records | PR: back to the overview | 1.9 | 1.7 | 2.0 | 4 |
| number entry | Keypad with steppers: dragged a little and let go, settles back | 1.6 | 1.7 | 5.1 | 4 |
| records | Past workout with a PR: unfold the exercise | 1.8 | 1.7 | 2.1 | 4 |
| exercises | Exercises (Recent): fling down | 2.1 | 1.7 | 2.2 | 2 |
| superset editor | Split day editor, exercise menu: close | 2.3 | 1.7 | 1.8 | 2 |
| splits | Split day peek card (mouse hover): out | 1.7 | 1.7 | 2.0 | 2 |
| splits | New split sheet: fling up | 3.6 | 1.7 | 1.9 | 2 |
| feed | Graph page: slow scroll | 2.5 | 1.7 | 1.8 | 2 |
| shell | switch to the Feed tab | 5.0 | 1.7 | 1.7 | 2 |
| overview | Discard workout sheet: open | 2.5 | 1.7 | 1.9 | 2 |
| superset | Superset page (list): slow scroll | 2.7 | 1.7 | 1.9 | 2 |
| feed | Graph page (volume): read the chart with a finger | 2.8 | 1.7 | 2.0 | 2 |
| start | Gym sheet: close (1) | 1.3 | 1.7 | 2.0 | 2 |
| feed | Graph page: read the chart with a finger | 2.9 | 1.7 | 1.8 | 2 |
| exercises | Exercise group page: close | 1.9 | 1.7 | 1.7 | 2 |
| settings | Rep target sheet: close | 1.6 | 1.6 | 1.6 | 4 |
| edit workout | Edit workout page: fling down | 1.8 | 1.6 | 3.3 | 4 |
| exercise page | Remove exercise sheet: open | 1.9 | 1.6 | 2.4 | 4 |
| exercise page | Exercise page: a set swiped open on Delete | 1.7 | 1.6 | 2.1 | 4 |
| exercise page | Rest timer: runs out | 1.6 | 1.6 | 1.9 | 4 |
| settings | Settings page: fling down | 1.6 | 1.6 | 3.3 | 4 |
| settings | Date picker: close | 1.5 | 1.6 | 1.7 | 4 |
| day editor | Movement picker: slow scroll | 1.7 | 1.6 | 1.7 | 2 |
| exercises | Exercises (Muscle): fling up | 1.4 | 1.6 | 1.8 | 2 |
| feed | Graph page (1RM PR): read the chart with a finger | 2.8 | 1.6 | 1.7 | 2 |
| exercises | Exercise profile with Across gyms: slow scroll | 1.6 | 1.6 | 1.6 | 2 |
| exercises | Movement page: close | 2.1 | 1.6 | 1.8 | 2 |
| day editor | Split day editor: fling down | 2.8 | 1.6 | 1.7 | 2 |
| settings | Logging sets page: close | 1.6 | 1.6 | 2.0 | 4 |
| start | Start view: slow scroll | 1.6 | 1.6 | 1.6 | 2 |
| overview | Workout overview: fling up | 1.7 | 1.6 | 1.7 | 2 |
| edit workout | Edit workout page: fling up | 1.6 | 1.5 | 3.2 | 4 |
| history | History search results: slow scroll | 1.6 | 1.5 | 1.7 | 4 |
| settings | Settings page: fling up | 2.3 | 1.5 | 2.3 | 4 |
| exercise page | Set note sheet: close | 1.3 | 1.5 | 1.7 | 4 |
| edit workout | Edit workout discard sheet: close | 1.3 | 1.5 | 4.5 | 4 |
| settings | Edit gym sheet: close | 1.5 | 1.5 | 1.8 | 4 |
| edit workout | Edit workout note sheet: close | 1.3 | 1.5 | 1.7 | 4 |
| exercise page | Remove exercise sheet: close | 1.4 | 1.5 | 2.2 | 4 |
| exercise page | Exercise menu: open | 1.6 | 1.5 | 1.8 | 4 |
| start | Start view: fling up | 3.2 | 1.5 | 1.6 | 2 |
| feed | Add graph sheet: close | 1.2 | 1.5 | 1.6 | 2 |
| shell | switch to the Splits tab | 1.6 | 1.5 | 1.5 | 2 |
| feed | Progression page: close | 1.4 | 1.5 | 1.8 | 2 |
| feed | Delete graph sheet: open | 2.1 | 1.5 | 1.8 | 2 |
| swap | Swap menu: close | 1.8 | 1.5 | 1.6 | 2 |
| overview | Exercise picker: a letter typed (4) | 2.4 | 1.5 | 1.6 | 2 |
| history | History: slow scroll | 1.4 | 1.5 | 2.8 | 4 |
| exercises | Exercises (Equipment): slow scroll | 3.7 | 1.5 | 1.8 | 2 |
| feed | Graph exercise picker: close | 1.6 | 1.5 | 1.6 | 2 |
| exercises | Exercises (Recent): fling up | 4.1 | 1.5 | 1.5 | 2 |
| feed | Delete graph sheet: close | 1.2 | 1.5 | 1.6 | 2 |
| records | Past workout with a PR: fold the exercise | 1.6 | 1.5 | 1.8 | 4 |
| overview | Workout overview at rest, 3 s | 1.4 | 1.5 | 1.5 | 2 |
| start | Train from sheet: close | 1.3 | 1.5 | 1.5 | 2 |
| edit workout | Edit workout page: close | 1.4 | 1.5 | 1.7 | 4 |
| settings | Logging sets page: fling up | 1.5 | 1.4 | 1.6 | 4 |
| settings | Backup and export page: close | 1.3 | 1.4 | 1.5 | 4 |
| exercise page | Exercise page: slow scroll | 1.5 | 1.4 | 1.5 | 4 |
| swap | Exercise page with the gym conversion card: fling down | 2.0 | 1.4 | 1.5 | 2 |
| feed | Edit graph sheet: close | 1.4 | 1.4 | 1.6 | 2 |
| settings | Gyms page: close | 1.3 | 1.4 | 1.5 | 4 |
| swap | Machine setup sheet: close | 1.6 | 1.4 | 1.5 | 2 |
| exercises | Exercises (Recent): slow scroll | 1.5 | 1.4 | 1.5 | 2 |
| edit workout | Edit workout, started sheet: close | 1.3 | 1.4 | 2.9 | 4 |
| splits | Review changes sheet: close | 1.5 | 1.4 | 1.4 | 2 |
| settings | Training block page: close | 1.3 | 1.4 | 1.4 | 4 |
| swap | Choose exercise page: slow scroll | 1.3 | 1.4 | 1.5 | 2 |
| overview | Workout overview: slow scroll | 1.3 | 1.4 | 1.5 | 2 |
| exercise page | Rest timer: counting down, 4 s | 1.4 | 1.4 | 1.8 | 4 |
| exercise page | Exercise page at rest, 3 s | 1.4 | 1.4 | 1.6 | 4 |
| edit workout | Delete workout sheet: close | 1.3 | 1.3 | 1.6 | 4 |
| history | Calendar sheet: close | 1.3 | 1.3 | 1.5 | 4 |
| edit workout | Edit workout page: slow scroll | 1.3 | 1.3 | 1.4 | 4 |
| settings | Rest settings: the timer running, 3 s | 1.2 | 1.3 | 1.4 | 4 |
| settings | New block sheet: close | 1.3 | 1.3 | 1.4 | 4 |
| splits | Split name sheet: close | 1.2 | 1.3 | 1.4 | 2 |
| swap | Gym factor sheet: close | 1.4 | 1.3 | 1.4 | 2 |
| past workout | Past workout page: close | 1.2 | 1.3 | 1.4 | 2 |
| past workout | Past workout page: slow scroll | 1.4 | 1.3 | 1.4 | 2 |
| overview | Discard workout sheet: close | 1.5 | 1.3 | 1.4 | 2 |
| start | Start view: another day opens (1) | 1.6 | 1.3 | 1.4 | 2 |
| splits | Split menu: close | 1.3 | 1.3 | 1.4 | 2 |
| overview | Workout overview: fling down | 1.4 | 1.3 | 1.3 | 2 |
| settings | Settings page: slow scroll | 1.3 | 1.3 | 1.5 | 4 |
| splits | Splits: slow scroll | 1.4 | 1.3 | 1.3 | 2 |
| edit workout | Edit workout menu: close | 1.1 | 1.3 | 1.4 | 4 |
| settings | Logging sets page: slow scroll | 1.2 | 1.2 | 1.7 | 4 |
| edit workout | Edit workout, gym sheet: close | 1.3 | 1.2 | 1.5 | 4 |
| splits | New split sheet: slow scroll | 1.2 | 1.2 | 1.4 | 2 |
| past workout | Past workout menu: close | 2.7 | 1.2 | 1.3 | 2 |
| feed | Graph page menu: close | 1.3 | 1.2 | 1.2 | 2 |
| history | History filters: slow scroll | 1.6 | 1.0 | 1.2 | 4 |
| shell | History tab at rest, 2 s | 0.9 | 0.7 | 0.7 | 2 |
| shell | Workout tab at rest, 2 s | 0.6 | 0.7 | 0.7 | 2 |
| shell | Splits tab at rest, 2 s | 0.6 | 0.7 | 0.7 | 2 |
| shell | Exercises tab at rest, 2 s | 0.6 | 0.7 | 0.7 | 2 |
| shell | Feed tab at rest, 2 s | 0.7 | 0.7 | 0.7 | 2 |
