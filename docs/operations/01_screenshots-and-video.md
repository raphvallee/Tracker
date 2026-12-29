# Capturing screenshots and videos of the app

Fixed procedure for agents. Do not research capture methods - follow this
document.

One headless method covers almost every capture: a named scenario in
`tracker/test/ui/visual_screenshots/capture_scenario_test.dart` pumps the
real app on the sweep fixtures inside a widget test. Stills are
RepaintBoundary PNGs; videos are the frames that same pump renders,
encoded once with ffmpeg. No app window, no device, no sentinel file, and
the fake clock makes video timing exact. The sweep and a human-demo
fallback cover the rest.

| Need | How |
|---|---|
| Still of any page, dialog, sheet, or interaction state | `pwsh ./capture.ps1 -Scenario <name>` |
| Video of an agent-driven flow | `pwsh ./capture.ps1 -Scenario <name> -Mode video` |
| Every page at once (CI parity, overflow check, release) | `pwsh ./run-visual-tests.ps1` (add `-Size 375x667` for one size) |
| Before/after pair for a pull request | `pwsh ./capture.ps1 -Scenario <name> -Ref <ref>` |
| Video while a human demos (agent records a live app) | `capture-app-media.ps1`, see [Human demo](#human-demo-fallback-only) |

Always verify before delivering: Read still PNGs directly; for videos,
extract 2-3 frames (`ffmpeg -ss <t> -i video.mp4 -frames:v 1 frame.png`)
and Read them.

Outputs (all gitignored under `tracker/build/`):

- `capture.ps1`: `captures/<scenario>@<size>.png|mp4`; video frames stay in
  `captures/frames/` (one frame per pumped step, delete freely).
- Sweep: `test_screenshots/*.png` + `manifest.json`.
- Before/after pairs: `pr/` (`before-*`/`after-*` + `pr-body.md` snippet).

---

## Headless capture (default)

```powershell
pwsh ./capture.ps1 -Scenario settings                 # still, 375x667 @2x retina
pwsh ./capture.ps1 -Scenario exercise-keypad          # interaction state, no window needed
pwsh ./capture.ps1 -Scenario feed-tour -Mode video    # 30 fps MP4
pwsh ./capture.ps1 -Scenario settings -Size 800x600 -Out tracker/build/captures/my.png
```

| Parameter | Default | Notes |
|---|---|---|
| `-Scenario` | required | Name in `capture_scenario_test.dart`; an unknown name fails listing the known ones. |
| `-Mode` | `still` | `video` renders every pumped frame at `-Fps`. |
| `-Size` | `375x667` | One of `375x667`, `320x568`, `800x600`, `1280x720`. |
| `-Dpr` | `2` | Resolution multiplier. `1` is faster and smaller (and odd sizes are floored to even for video). |
| `-Fps` | `30` | Video frame rate; also the pump step, so holds need no `-Seconds` guessing. |
| `-Out` | `build/captures/<scenario>@<size>.<ext>` | Not combinable with `-Ref`. |
| `-Ref` | empty | Before/after pair, see below. |

Stills are captured at the requested DPR (750x1334 for the default), so
they stay sharp when GitHub scales them down. One scenario produces
exactly one still: the script fails if a scenario shoots zero or several
times - make a second scenario for a second state.

### Adding a scenario

One entry in the `scenarios` map in `capture_scenario_test.dart`. The
session (`tracker/testing/capture_harness.dart`) mirrors the sweep setup -
same fixtures, fonts and providers - so its stills match the sweep's.

```dart
// A page (push, capture, pop are handled; capture happens before the pop):
'settings': (s) => s.visit(
      'Settings page',
      const SettingsPage(),
      dataReady: () => hasText(s, 'Iron Temple'),
    ),

// An interaction (the old reason for real-window capture - not needed here):
'exercise-keypad': (s) async {
  await s.openPage(
    ExercisePage(exerciseId: s.fixtures.benchId),
    dataReady: () => hasText(s, '82.5'),
  );
  await s.tap(find.byWidgetPredicate(
    (w) => w is TextField && (w.controller?.text.isEmpty ?? false),
  ).first);
  await s.settle();
  await s.shot('Exercise page (keypad and steppers)');
  await s.closePage();
},

// A video flow (holds play every frame; shot() marks the key frame):
'feed-tour': (s) async {
  await s.hold(const Duration(seconds: 1));
  s.switchTab(1);
  await s.hold(const Duration(milliseconds: 1200));
},
```

Rules, all from the sweep's hard-won experience:

- Fake async: use `settle()`/`settleForData()`/`hold()`, never
  `pumpAndSettle` - loading spinners animate forever under the fake clock.
  `hold()` collapses to a settle for stills and plays (and records) every
  frame for video, so one scenario serves both modes.
- Capture before the pop: `visit()` does this; if you drive by hand with
  `openPage()`/`closePage()`, call `shot()` in between.
- Timers and tickers (rest clock, transitions, sheets) advance with the
  pumped durations, exactly. Real async (Isar streams) is flushed between
  frames during video holds; in stills `settle()` interleaves real delays.
- A state worth keeping forever also gets a `visit()` line in the sweep
  (`visual_screenshot_sweep.dart`); scenarios here are for one-off captures.

Limits: the platform is forced to Windows (as in the sweep), so
platform-only chrome and gestures (the iOS back swipe) do not show, and
nothing here exercises a real keyboard, camera or mouse. For those, use
the human-demo fallback or a device.

### Troubleshooting

- `Expected exactly one still` - the scenario shot zero or several times,
  or the test failed before the shot. The `flutter test` output above the
  error says which; a failed test still saves its PNG for inspection.
- `video frame capture returned no bytes` - the boundary was gone at a
  frame (page popped early). `shot()` after `closePage()` is the usual cause.
- Unknown `CAPTURE_SCENARIO` - the error lists the known names.
- A render overflow fails the test (the harness reports it at the end);
  the sweep additionally saves a `*_FAIL*.png` of the offending screen.

---

## The sweep (every page at once)

`pwsh ./run-visual-tests.ps1` renders every page and sheet at
375x667 (iPhone SE, 2nd gen), 320x568, 800x600 and 1280x720 with the locked
Inter/Lucide/Material fonts: ~71 PNGs per size plus `manifest.json`
(file -> label/size mapping) in `tracker/build/test_screenshots/`. It
fails on any render exception, overflow included. CI runs only 375x667;
`-Size <size>` runs one size by hand. Add `-NoClean` to keep previous
captures across runs.

Use it when every page matters: releases, theme or shared-widget changes,
overflow hunting. For one page, `capture.ps1` is the same render without
the other 70. A page not in the sweep yet: add one `visit()` line in
`visual_screenshot_sweep.dart` in the pushed-pages block, or a scenario in
`capture_scenario_test.dart` when it is a one-off. `*_FAIL*.png` files are
auto-captures of screens that threw; `SCREENSHOT-SWEEP:` lines map captures
to pages.

---

## Before and after for a pull request

[CONTRIBUTING.md](../../CONTRIBUTING.md#before-and-after) says when a pull
request needs them: images for what stands still, videos for what moves.

One command captures the pair the same way on both sides - current tree
(after) and `<ref>` in a throwaway worktree (before), with stable file
names so the pair matches by name alone:

```powershell
pwsh ./capture.ps1 -Scenario settings -Ref (git merge-base HEAD origin/main)
pwsh ./capture.ps1 -Scenario feed-tour -Mode video -Ref (git merge-base HEAD origin/main)
```

It writes `tracker/build/pr/before-<scenario>@<size>.png` and
`after-...`, plus a `pr-body.md` snippet (video references stay alone in
their paragraph, where GitHub plays them; images go in a table). The
worktree is removed afterwards. Each run rewrites `pr-body.md` for that
one scenario; for several scenarios, run per scenario and merge the
snippets. Files are gitignored - do not commit them. Sample-data dates are
relative to now, and the pair runs back to back, so timestamps line up.

The before side copies in only the four capture files (`capture.ps1`, the
harness, the screenshot helpers, the scenario test), so it works at refs
that predate them - as long as the ref has `tracker/testing/test_fixtures.dart`.
Older still: capture the before still with the sweep in that worktree.

Write the body as `tracker/build/pr/body.md` from
[the template](../../.github/pull_request_template.md), with the snippet under
"Before and after". Then attach every file it shows, from the repository root:

```bash
gh pr create --title "..." --body-file tracker/build/pr/body.md \
  --attach tracker/build/pr/before-settings@375x667.png \
  --attach tracker/build/pr/after-settings@375x667.png
```

`gh` uploads the files and replaces each reference with the uploaded one. A
reference is read from the folder of the body file, so `./before-...` works
here. `gh pr edit --body-file ... --attach ...` does the same later. If one
upload fails, the command exits with an error but the pull request exists:
add the missing file with `gh pr edit`.

Open the pull request and check that every image shows and every video
plays. For release before/after sets, [Releases](./05_release.md) has the
worktree commands, viewport choice and asset workflow; one-off release
stills can use `-Ref <previous-tag>` as above.

---

## Human demo (fallback only)

Recording a person driving the real app cannot be synthesized.
`capture-app-media.ps1` captures the visible `Tracker` desktop window with
ffmpeg gdigrab - requirements and traps:

```powershell
cd tracker && fvm flutter run -d windows   # or add -RunApp to the capture
pwsh ./capture-app-media.ps1 -Mode video -Seconds 60
```

- The window must be visible (never minimized or fully occluded) and the
  only app instance running; the script refuses concurrent runs with a
  mutex. Black frames mean it was occluded.
- It grabs the whole window including its frame in physical pixels, and a
  human's timing varies - never use it for agent-driven flows or
  before/after pairs. Its `-Test` mode (scripted integration test +
  sentinel file) is legacy: existing `tracker/integration_test/capture_*`
  tests still run through it, but do not write new ones - port the flow to
  a scenario above instead.
- Odd window sizes are scaled to even dimensions by the script (required
  for `yuv420p`); ffmpeg's log lands in `tracker/build/captures/`.
