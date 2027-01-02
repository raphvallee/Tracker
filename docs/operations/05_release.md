# Creating a GitHub release (agent procedure)

Read this before creating or publishing a release. The release body is the
project's visual changelog: every release that includes UI changes MUST show a
before/after comparison for every changed screen. That makes it possible to
scan releases over time and pinpoint when a visual change happened.

## Rules

1. Find every PR merged since the previous release tag and inspect its files.
2. Treat a PR as a UI change when it touches `tracker/lib/ui/**`,
   `tracker/lib/routing/**`, `tracker/lib/main.dart`, or changes a label,
   format, empty state, validation message, icon, font or asset that a screen
   shows.
3. For every changed page, capture the previous release and the release commit
   at 402x874, an iPhone 18 Pro, then put the two images side by side in a
   Markdown table under the page's name.
4. A new page has `Not present` in the Before cell. A removed page has
   `Removed` in the After cell. A refactor with no visual difference keeps the
   pair and says `No visual change`.
5. If no UI changed, write `No user-facing UI changes in this release.` Do not
   leave the section ambiguous.
6. Images are GitHub attachments, the same as an image pasted in the release
   editor on the website. Never upload one as a release asset: the assets of a
   release are what people download, and hold the three builds only.
7. Create the release as a draft, upload the images, update the notes, push the
   tag, wait for the `Release` workflow to attach the three builds, then
   publish. Never publish before that: publishing creates a missing tag, so the
   release would be public before its builds exist, and would stay so if they
   fail. With immutable releases, assets cannot be added after publishing at
   all.
8. Verify every image URL after publishing.

## Bump the version first

`version:` in [`tracker/pubspec.yaml`](../../tracker/pubspec.yaml) names the
build files and the version at the foot of Settings. The tag does not change it.
Before anything is captured or tagged, set it to the tag without the `v`, and
raise the build number after the `+` by one (`0.0.3+4` becomes `0.0.4+5` for
`v0.0.4`). Merge that as `chore(release): bump version to 0.0.4+5`, then
release that commit or a later one.

## 1. Find the release range and its PRs

Run from the repository root. `$prev` is the previous release tag and `$tag` is
the tag being released.

```powershell
$prev = git describe --tags --abbrev=0
$tag  = "v0.0.4"   # replace
$prevDate = git log -1 --format=%cs $prev

gh pr list --state merged --search "merged:>=$prevDate" --limit 200 `
  --json number,title,url,mergedAt,files
```

Filter that list down to PRs that touch the UI or app shell:

```powershell
gh pr list --state merged --search "merged:>=$prevDate" --limit 200 `
  --json number,title,url,mergedAt,files |
  ConvertFrom-Json |
  Where-Object { $_.files.path -match '^tracker/lib/(ui/|routing/|main\.dart)' } |
  Select-Object number,title,url
```

This repository squash-merges with `(#123)` in the subject, so this is a useful
cross-check:

```powershell
git log "$prev..HEAD" --pretty=format:%s |
  Select-String -Pattern '#\d+' -AllMatches |
  ForEach-Object { $_.Matches.Value } | Sort-Object -Unique
```

If the release target is not `HEAD`, replace `HEAD` with the target SHA and use
the same range. Only PRs merged after the previous release belong in this
release. Ignore PRs outside the range, even if they are newer in the UI.

If a PR number appears in the commit range but not in `gh pr list`, inspect it
directly:

```powershell
gh pr view 97 --json number,title,url,mergedAt,files
```

## 2. Decide which screens changed

### Files that count as UI

| Path | What to do |
|---|---|
| `tracker/lib/ui/**` | UI. Map the feature folder to the screens below. |
| `tracker/lib/routing/**`, `tracker/lib/main.dart` | App shell. Capture every tab and the shell-level screens. |
| `tracker/lib/ui/core/ui/**` | Shared widgets. Capture every page that uses the changed widget. |
| `tracker/lib/ui/core/themes/**` | Global theme. Capture every tab plus representative pages and sheets. |
| `tracker/lib/domain/models/**`, `tracker/lib/domain/services/**` | Usually no direct visual change. Capture pages when the PR changes words, number formatting, validation, or ordering shown to the user. |
| `tracker/pubspec.yaml`, fonts | Capture every screen that uses the changed asset or font. |
| `tracker/test/**`, `docs/**`, `.github/**` | Not UI by itself. Ignore unless the PR description says it changes what users see. |

For a shared widget, find its users instead of guessing:

```powershell
rg -l "ItemCard|showRestSheet|NumberKeypad" tracker/lib/ui
```

Then map those files to the screens below.

### Screenshots by feature

The sweep is `tracker/test/ui/visual_screenshots/visual_screenshot_sweep.dart`.
Each label below has one PNG in `manifest.json`. Capture the page-level labels,
including the variants in parentheses when the PR touches that state.

| Feature folder | Capture |
|---|---|
| `tracker/lib/ui/feed/` | `Feed tab`, `Feed analytics` |
| `tracker/lib/ui/history/` | `History tab`, `History tab (restore strip)`, `History calendar sheet`, `Session detail page`, `Session detail page (folded)`, `Session edit page`, `Session edit page (edited set)`, `Session edit page (menu)`, `Session edit page (keypad)`, `Delete workout sheet`, `Discard changes sheet` |
| `tracker/lib/ui/workout/` | `Workout tab (in progress)`, `Workout tab (idle)`, `Workout tab (idle, long plan)`, `Workout tab (free workout)`, `Exercise page`, `Exercise page (keypad and steppers)`, `Exercise page (keypad and ruler)`, `Exercise page (errors)`, `Exercise page (compared with last time)`, `Exercise page (rest timer)`, `Exercise picker page`, `Train from sheet`, `End-workout sheet`, `Gym picker sheet`, `Machine setup sheet` |
| `tracker/lib/ui/splits/` | `Splits tab`, `Splits tab (unsaved changes)`, `Split day editor`, `Split day editor (rest timer)`, `Split day editor (unsaved changes)`, `New split sheet`, `Share split sheet`, `Review changes sheet`, `Set target sheet`, `Rep target sheet`, `Import split page`, `Split QR page` |
| `tracker/lib/ui/exercises/` | `Exercises tab`, `Exercises tab (movement)`, `Movement page`, `Exercise detail page`, `New exercise page` |
| `tracker/lib/ui/settings/` | `Settings page`, `Data settings page`, `Logging settings page`, `Logging settings page (ruler)`, `Logging settings page (phone keyboard)`, `Rest settings page`, `Rest settings page (timer)`, `Gyms page`, `Edit gym sheet`, `Rest sheet` |
| `tracker/lib/ui/analytics/` | `Graph page`, `Progression page`, `Graph editor sheet`, `Feed analytics` |
| `tracker/lib/ui/core/ui/`, `tracker/lib/ui/core/themes/`, `tracker/lib/routing/`, `tracker/lib/main.dart` | All labels above |

Shared-file notes:

- `tracker/lib/ui/core/ui/rest_picker.dart` reaches `Rest sheet` and
  `Rest settings page (timer)`.
- `tracker/lib/ui/core/ui/segmented_control.dart` reaches every graph's
  range control, `Rest sheet` and the settings pages.
- `tracker/lib/ui/workout/widgets/rest_time.dart` reaches
  `Exercise page (rest timer)` and both `Rest settings page` captures.
- `tracker/lib/ui/settings/widgets/settings_list.dart` reaches every settings
  page that uses it.
- `tracker/lib/ui/core/ui/number_keypad.dart` reaches
  `Exercise page (keypad and steppers)`, `Exercise page (keypad and ruler)`,
  `Session edit page (keypad)` and the `Logging settings page` captures.
- `tracker/lib/ui/core/ui/item_card.dart` reaches most Settings pages and
  every bottom sheet that uses a card of rows.

When a shared widget changes, include every screen the PR description and
tests show, plus the screens that use the widget. If the same widget reaches
every tab, include one before/after per tab and say `Shared widget` in the
caption.

## 3. Capture before and after

Use the sweep from [Screenshots and video](./01_screenshots-and-video.md). It renders deterministically without
a window. Release images have one size, 402x874 (iPhone 18 Pro). Do not run the
other sizes for a release: a layout at another size is the job of the pull
request that changes it.

Set up a staging directory (it is gitignored under `tracker/build/`):

```powershell
$stage = "tracker\build\release-ui\$tag"
New-Item -ItemType Directory -Force "$stage\before", "$stage\after", "$stage\upload" | Out-Null
```

### Before: previous release tag

Use a worktree so the working tree is untouched. `tracker/test/assets` carries
the Isar native libraries, so the worktree needs only its packages. A tag from
before FVM has no `.fvmrc`: `fvm use` gives it the version its `pubspec.yaml`
names, and `fvm exec` puts that version on the PATH for its older scripts.

v0.1.0 and older do not know 402x874. The `foreach` below gives them the size.

```powershell
$root = $PWD.Path
git worktree add "..\tracker-release-before-$tag" $prev
Push-Location "..\tracker-release-before-$tag"
if (-not (Test-Path .fvmrc)) {
  $flutter = (Select-String '^  flutter: (\d\S*)' tracker\pubspec.yaml).Matches[0].Groups[1].Value
  fvm use $flutter --force --skip-pub-get
}
Push-Location tracker
fvm flutter pub get
Pop-Location
$sweep = 'tracker\test\ui\visual_screenshots\visual_screenshots_402x874_test.dart'
if (-not (Test-Path $sweep)) {
  foreach ($file in $sweep, 'tracker\testing\screenshot_helpers.dart', 'run-visual-tests.ps1') {
    Copy-Item "$root\$file" $file
  }
}
fvm exec pwsh .\run-visual-tests.ps1 -Size 402x874
Pop-Location
Copy-Item "..\tracker-release-before-$tag\tracker\build\test_screenshots\*.png" "$stage\before\"
Copy-Item "..\tracker-release-before-$tag\tracker\build\test_screenshots\manifest.json" "$stage\before\"
```

If the previous tag cannot build with the installed Flutter SDK, use the last
tag that does build, note that base tag in the release notes, and capture from
it. Do not fake a before image by reverting files in the current tree.

### After: release commit

```powershell
pwsh .\run-visual-tests.ps1 -Size 402x874
Copy-Item tracker\build\test_screenshots\*.png "$stage\after\"
Copy-Item tracker\build\test_screenshots\manifest.json "$stage\after\"
```

Run before and after back to back on the same day. The sweep fixtures use
relative dates, so captures from different days will not line up. History and
workout screens show times relative to `DateTime.now()`, so small clock
differences between the two runs are expected and are not a visual change.

### Pick and rename the files

`manifest.json` maps every PNG to its label, size and dimensions. Filter by
label:

```powershell
$manifest = Get-Content "$stage\after\manifest.json" | ConvertFrom-Json
$manifest.entries |
  Where-Object { $_.label -eq 'Settings page' } |
  Select-Object file,label,size
```

Inspect the PNGs with the image reader. Use the same label in
`$stage\before`. If the label did not exist in the previous release, there is
no before image: that is a new page.

Give the chosen files readable names. The sweep file name starts with an index
that changes between runs, and the notes refer to each image by its file name.

```powershell
function Get-Slug([string]$text) {
  ($text.ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
}

$slug = Get-Slug 'Settings page'
$before = Get-ChildItem "$stage\before\*_settings-page@402x874.png"
$after = Get-ChildItem "$stage\after\*_settings-page@402x874.png"
Copy-Item $before.FullName "$stage\upload\before-$slug-402x874.png"
Copy-Item $after.FullName "$stage\upload\after-$slug-402x874.png"
```

For one-off interaction states, use `capture.ps1 -Size 402x874 -Ref` from
[Screenshots and video](./01_screenshots-and-video.md), which captures both versions the same way.

Do not commit the PNGs. `tracker/build/` is gitignored; the images go to
GitHub's attachment storage in the next step.

## 4. Write the release body and upload the images

Create the draft if it does not exist yet:

```powershell
gh release create $tag --draft --title "Tracker $tag" --notes ""
```

This does not create the tag, so it starts no build. The tag pushed below
decides which commit is released.

Write the notes as `$stage\release-notes.md` with this shape. Refer to each
image by its local path, `./upload/<file>`; the upload below replaces it. Put
the UI section near the top, before the PR list.

```markdown
# Tracker v0.0.4

## UI changes

### Settings page

Changed in [#97](https://github.com/raphvallee/Tracker/pull/97).

| Before (402x874) | After (402x874) |
| --- | --- |
| ![Settings page before](./upload/before-settings-page-402x874.png) | ![Settings page after](./upload/after-settings-page-402x874.png) |

### New page

New in this release.

| Before (402x874) | After (402x874) |
| --- | --- |
| Not present | ![New page after](./upload/after-new-page-402x874.png) |

## What changed

...

## Pull requests

- [#97](https://github.com/raphvallee/Tracker/pull/97) feat(workout): add rest timer with per-exercise rest
```

Use one table per page. Keep pages in app order: Feed, History, Workout,
Splits, Exercises, Settings, Analytics, then sheets and dialogs.

If you use `--generate-notes`, fetch the generated body first, prepend the UI
section, and then edit. Do not let a later edit drop the generated PR list.

### Upload the images

`gh release` has no `--attach`, unlike issues and pull requests. That flag posts
each file to an endpoint that `gh api` can call too, and the address it answers
with works in a release body. This uploads every image the notes name and writes
a copy of the notes with the real addresses:

```powershell
$repoId = gh api "repos/{owner}/{repo}" -q .id
$notes = Get-Content "$stage\release-notes.md" -Raw
$map = "$stage\attachments.json"
$urls = (Test-Path $map) ? (Get-Content $map -Raw | ConvertFrom-Json -AsHashtable) : @{}

$names = [regex]::Matches($notes, '\(\./upload/([^)]+\.png)\)') |
  ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
$names | Where-Object { -not $urls[$_] } | ForEach-Object -ThrottleLimit 4 -Parallel {
  $url = gh api --method POST `
    "https://uploads.github.com/user-attachments/assets?name=$_&content_type=image%2Fpng&repository_id=$using:repoId" `
    -H "Content-Type: application/octet-stream" --input "$using:stage\upload\$_" -q .url
  if ($LASTEXITCODE -eq 0 -and $url) { @{ name = $_; url = $url } }
} | ForEach-Object { $urls[$_.name] = $_.url }
$urls | ConvertTo-Json | Set-Content $map

$missing = $names | Where-Object { -not $urls[$_] }
if ($missing) { throw "Not uploaded, run this again: $missing" }
foreach ($name in $names) { $notes = $notes.Replace("(./upload/$name)", "($($urls[$name]))") }
Set-Content "$stage\release-notes.uploaded.md" $notes -NoNewline
gh release edit $tag --notes-file "$stage\release-notes.uploaded.md"
```

- `attachments.json` remembers what is uploaded, so a second run only sends what
  is missing. An attachment cannot be replaced or deleted with `gh`: to change
  an image, save it under a new name, or remove its line from the map.
- **Sample data only.** The repository is public, and so is every image, from
  the moment a release names it. Until then, its address answers 404 to anyone
  who is not signed in.
- The endpoint is the one `gh` uses, but GitHub does not document it. If it stops
  working, attach the images to a comment on the version bump's pull request
  (`gh pr comment <number> --attach <file>`, 50 files a comment) and use the
  addresses of that comment. Do not fall back to release assets.
- GitHub refuses a body over 125,000 characters. Every image costs about 200.

### Push the tag and wait for the builds

The tag starts `.github/workflows/release.yml`: the checks of a pull request
once, beside the iOS, Android and Windows builds. If all of them succeed, it
attaches the three files to the draft, which stays a draft. If anything fails,
it cancels the rest and attaches nothing.

```powershell
$sha = git rev-parse HEAD   # the release commit, the one captured as "after"
git tag $tag $sha
git push origin $tag

# The run shows up a few seconds after the push.
$run = gh run list --workflow release.yml --branch $tag -L 1 --json databaseId -q '.[0].databaseId'
gh run watch $run --exit-status
```

If the run fails, read it with `gh run view $run --log-failed`:

- A flaky test or a runner problem: `gh run rerun $run`. Not with `--failed`:
  the builds that had succeeded were deleted, so they have to run again too.
- A real problem: fix it on `main`, delete the tag
  (`git push origin ":refs/tags/$tag"` and `git tag -d $tag`), then tag the new
  commit. The draft stays as it is. Capture the "after" images again if the fix
  changes the UI.

### Publish

The draft must hold `tracker-<version>-ios.ipa`,
`tracker-<version>-android.apk` and `tracker-<version>-windows-x64.zip`, and
nothing else:

```powershell
gh release view $tag --json assets -q '.assets[].name'
gh release edit $tag --draft=false
```

The tag already exists, so publishing starts no second run.

### Verify

```powershell
gh release view $tag --json isDraft,assets -q '{draft: .isDraft, assets: [.assets[].name]}'

# Every image, as somebody who is not signed in. No output means all of them load.
$body = gh release view $tag --json body -q .body | Out-String
if ($body.Contains('./upload/')) { 'The notes still have local paths' }
[regex]::Matches($body, 'https://github\.com/user-attachments/assets/[0-9a-f-]+').Value |
  Sort-Object -Unique | ForEach-Object -ThrottleLimit 8 -Parallel {
    $code = curl.exe -sL -o NUL -w '%{http_code}' $_
    if ($code -ne '200') { "$code $_" }
  }

gh release view $tag --web
```

An image can answer 404 for the first seconds after the notes name it. Look at
the page too: each table is side by side.

## 5. `gh` image support summary

| Target | How |
|---|---|
| Issue, PR, comment, and PR review (gh 2.107+) | `--attach`, repeatable, up to 50 files. It rewrites a reference such as `![alt](./before.png)` in the body to the uploaded address |
| Release body, draft or published | No `--attach`. [Upload with `gh api`](#upload-the-images), which ends up in the same storage |

For a pull request, follow
[Before and after for a pull request](./01_screenshots-and-video.md#before-and-after-for-a-pull-request).

## Troubleshooting

- An image answers 404 when you are not signed in: nothing public names it yet,
  or the notes were saved a moment ago. Wait 15 seconds and try again.
- The upload answers 404: the token has no write access to the repository.
- The upload answers 429: too many at once. Wait, then run the block again.
- The previous tag does not build: use the last tag that builds, note the base
  tag in the release notes, and do not fake the before image.
- A sweep label is missing: the page may be new or renamed. Find the page class
  in the PR diff, add a `visit()` line to the sweep if it belongs there, and
  capture it from the release commit.

## Checklist

- [ ] `version:` in `pubspec.yaml` matches the tag, build number raised, merged.
- [ ] Previous tag identified and every merged PR in range inspected.
- [ ] UI PRs listed with their changed pages.
- [ ] Before captured from the previous tag.
- [ ] After captured from the release commit, same day, both at 402x874.
- [ ] One Before/After table per changed page, including new, removed and no-visual-change pages.
- [ ] No UI changes stated explicitly when true.
- [ ] Images uploaded as attachments, draft body updated with their addresses.
- [ ] Tag pushed, `Release` run succeeded, the three builds the only assets.
- [ ] Release published.
- [ ] Every image loads for somebody who is not signed in.
