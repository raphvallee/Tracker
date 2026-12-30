# Measuring frame times

`compare-frame-times.ps1` measures this checkout, uncommitted changes included, against `origin/main` on the Android emulator. Use it when a change can make a frame longer: a new page or animation, or something that builds more often.

The target is a worst frame of 4 ms or less in a typical run. It is a target, not a gate: a page that cannot get there without looking or behaving differently is reported, not worked around. [Performance](../internals/12_performance.md) explains what makes frames long, and the [frame audit](./03_frame-audit.md) holds the last full table.

## Run it

```powershell
# Every action of these areas
pwsh ./compare-frame-times.ps1 -Areas 'splits','day editor'

# What takes the time in one action's heaviest frames
pwsh ./compare-frame-times.ps1 -Areas exercises -Trace 'to the Equipment view'
```

The names `-Areas` takes are those in the Area column of the frame audit. Without `-Areas` it runs everything, which takes about 2.5 hours.

The script builds both sides, launches them in turns three times each, and lists what is slower, faster and over 4 ms. The table is written to `tracker/build/frame_times/table.md`.

- **While working on a change**, measure only the areas it touches, with `-Rounds 1`. Use the default three rounds for a single area whose result is close.
- **When a change adds a page or an animation**, or renames what the test taps, update `tracker/benchmark/frame_audit_device_test.dart` in the same pull request.

## What spoils the numbers

- **Start it from PowerShell.** Another shell hands `-Areas` over as one name, which measures the launch alone.
- **Leave the PC alone.** Do not build or run tests meanwhile. Only one instance runs at a time; others wait.
- **Never compare the numbers of two sessions.** Only the two sides of one run are comparable.
- **Never run `fvm flutter drive` yourself.** It uninstalls the app when it ends, with the data of a Tracker you use on that device.

After each launch the script reads a control, a box sliding on an empty page, and stops with exit code 1 when its worst frame is over 3 ms:

| Cause | Fix |
| --- | --- |
| The PC was busy | Run it again when nothing else runs |
| Something shows or records the emulator's screen. T3 Code's Device panel does, and took the control from 2 to 5 ms | Measure on another emulator, with `-Device` |
| The emulator has run for hours | Restart it |
| The emulator draws in software or has one core. Without a window it picks software by itself | Start it with `-gpu host -cores 4` |
| The emulator runs without a window (`-no-window`). Even drawing on the GPU, single frames took up to 15 ms on an idle Windows PC | Start it with its window, and leave that open |
