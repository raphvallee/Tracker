# Capturing screenshots and videos of the app

Fixed procedure for agents. Do not research capture methods - follow this
document.

One headless method covers almost every capture: a named scenario pumps the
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
| Several of those | the same command with `-Scenario <name>,<name>` |
| Video while a human demos (agent records a live app) | `capture-app-media.ps1`, see [Human demo](#human-demo-fallback-only) |

Always verify before delivering: Read still PNGs directly; for videos,
extract 2-3 frames (`ffmpeg -ss <t> -i video.mp4 -frames:v 1 frame.png`)
and Read them.

**Name every scenario you need in one call.** They compile once and run side
by side: six in one call take less time than two calls.

Outputs (all gitignored under `tracker/build/`):

- `capture.ps1`: `captures/<scenario>@<size>.png|mp4`; video frames stay in
  `captures/frames/` (one frame per pumped step, delete freely).
- Sweep: `test_screenshots/*.png` + `manifest.json`.
- Before/after pairs: `pr/` (`before-*`/`after-*` + `pr-body.md` snippet).

---

## Headless capture (default)

```powershell
pwsh ./capture.ps1 -Scenario settings                 # still, 375x667 @2x retina
pwsh ./capture.ps1 -Scenario settings,exercise-keypad # two at once
pwsh ./capture.ps1 -Scenario feed-tour -Mode video    # 30 fps MP4
pwsh ./capture.ps1 -Scenario settings -Size 800x600 -Out tracker/build/captures/my.png
```

| Parameter | Default | Notes |
|---|---|---|
| `-Scenario` | required | One name or several, with commas. An unknown name fails listing the known ones. |
| `-Mode` | `still` | `video` renders every pumped frame at `-Fps`. |
| `-Size` | `375x667` | One of `375x667`, `320x568`, `800x600`, `1280x720`, `440x956`, `402x874` or `393x852`: an iPhone Pro Max, an iPhone 18 Pro and an iPhone 14 Pro with their safe areas and a phone's type, which is larger than the type of the other sizes. |
| `-TextScale` | `1` | The phone's text size: `2` is the largest the app follows. |
| `-Bold` | off | The phone's Bold Text setting. |
| `-Dpr` | `2` | Resolution multiplier. `1` is faster and smaller (and odd sizes are floored to even for video). |
| `-Fps` | `30` | Video frame rate; also the pump step, so holds need no `-Seconds` guessing. |
| `-Out` | `build/captures/<scenario>@<size>.<ext>` | For one scenario, without `-Ref`. |
| `-Ref` | empty | Before/after pair, see below. |

Stills are captured at the requested DPR (750x1334 for the default), so
they stay sharp when GitHub scales them down. One scenario produces
exactly one still: the script fails if a scenario shoots zero or several
times - make a second scenario for a second state.

### Adding a scenario

**For one pull request, write a file of its own**,
`tracker/test/scratch/<name>_test.dart`. Git ignores the folder, and
`capture.ps1` finds the file by its name:

```dart
import 'package:tracker/ui/settings/widgets/settings_page.dart';

import '../../testing/capture_harness.dart';

void main() => captureScenario(
  'my-change',
  (s) => s.visit(
    'Settings page',
    const SettingsPage(),
    dataReady: () => hasText(s, 'Iron Temple'),
  ),
);
```

Before/after pairs need this for anything new: the file is compiled at the old
commit too, and alone it only needs what it uses. It may not name something the
change adds.

A state that later pull requests will capture again goes in the `scenarios` map
in `tracker/testing/capture_scenarios.dart` instead. All of that file has to
compile at the old commit, whichever scenario you name.

The session (`tracker/testing/capture_harness.dart`) mirrors the sweep setup -
same fixtures, fonts and providers - so its stills match the sweep's, except
that the sweep never shows a keyboard.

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
- The phone's keyboard comes by itself: at the two phone sizes, a focused field
  brings up a drawn one, labelled as simulated, with the room it takes. Do not
  draw your own or set `viewInsets`. Close it with
  `FocusManager.instance.primaryFocus?.unfocus()`.
- A state worth keeping forever also gets a `visit()` line in the sweep
  (`visual_screenshot_sweep.dart`).

Limits: the platform is forced to Windows (as in the sweep), so
platform-only chrome and gestures (the iOS back swipe) do not show, and
nothing here exercises a real camera or mouse. The drawn keyboard is enough to
show what stays in view above it. Its timing is approximate and its keys do
nothing, so when a pull request changes the keyboard itself (how a page moves
with it, focus passing between fields, its type or its action key), also check
that on a simulator, an emulator or a phone, and say in the pull request
whether you did.

### Troubleshooting

- `shot 0 stills`, or several - the scenario shot zero or several times, or
  the test failed before the shot. The `flutter test` output above the error
  says which.
- `Method not found` or `Undefined name` on the before side - the old commit
  does not have what a scenario uses. Move yours to `tracker/test/scratch/`.
- `video frame capture returned no bytes` - the boundary was gone at a
  frame (page popped early). `shot()` after `closePage()` is the usual cause.
- A render overflow fails the test (the harness reports it at the end);
  the sweep additionally saves a `*_FAIL*.png` of the offending screen.

---

## The sweep (every page at once)

`pwsh ./run-visual-tests.ps1` renders every page and sheet at
375x667 (iPhone SE, 2nd gen), 320x568, 800x600 and 1280x720 with the locked
Inter/Lucide/Material fonts: ~71 PNGs per size plus `manifest.json`
(file -> label/size mapping) in `tracker/build/test_screenshots/`. It
fails on any render exception, overflow included. CI runs only 375x667,
once as it is and once at the largest text size with Bold Text;
`-Size <size>` runs one size by hand. Add `-NoClean` to keep previous
captures across runs.

Large text: `pwsh ./run-visual-tests.ps1 -Size 375x667 -TextScale 2 -Bold`
renders every page as an iPhone SE at the largest text size with Bold Text,
the tightest case there is. `-Size 393x852` does it as an iPhone 14 Pro and
`-Size 440x956` as an iPhone Pro Max. Those two and `402x874`, the iPhone 18 Pro
of the [release images](./05_release.md), run only when named.
`-TextScale` and `-Bold` work with every size, and with `-TextScale` 375x667
is drawn as the phone it is, with its status bar and a phone's type, instead
of as a window of that size. CI runs that case from a test file of its own,
`visual_screenshots_375x667_large_text_test.dart`, which sets the text size
itself and writes to `tracker/build/test_screenshots_large_text/`.

Use it when every page matters: releases, theme or shared-widget changes,
overflow hunting. For one page, `capture.ps1` is the same render without
the other 70. A page not in the sweep yet: add one `visit()` line in
`visual_screenshot_sweep.dart` in the pushed-pages block, or
[a scenario](#adding-a-scenario) when it is a one-off. `*_FAIL*.png` files are
auto-captures of screens that threw; `SCREENSHOT-SWEEP:` lines map captures
to pages.

---

## Before and after for a pull request

[CONTRIBUTING.md](../../CONTRIBUTING.md#before-and-after) says when a pull
request needs them: images for what stands still, videos for what moves.

One command captures the pair the same way on both sides - current tree
(after) and `<ref>` (before) side by side, with stable file names so the pair
matches by name alone:

```powershell
pwsh ./capture.ps1 -Scenario settings,my-change -Ref (git merge-base HEAD origin/main)
pwsh ./capture.ps1 -Scenario feed-tour -Mode video -Ref (git merge-base HEAD origin/main)
```

It writes `tracker/build/pr/before-<scenario>@<size>.png` and
`after-...`, plus a `pr-body.md` snippet (video references stay alone in
their paragraph, where GitHub plays them; images go in a table). Each run
rewrites `pr-body.md` for the scenarios it was given. Files are gitignored -
do not commit them. Sample-data dates are relative to now, and both sides run
at once, so timestamps line up.

The before side is a copy of `tracker/` at `<ref>` in `tracker/build/before`,
with the capture files of this tree. It stays there: the first pair in a
worktree compiles the app twice, and the next ones only what changed. It needs
a ref that has `tracker/testing/test_fixtures.dart`. For an older one, capture
the before still with the sweep in a worktree.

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
worktree commands, viewport choice and image upload; one-off release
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
