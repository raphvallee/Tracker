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
   at the same viewport, then put the two images side by side in a Markdown
   table under the page's name.
4. A new page has `Not present` in the Before cell. A removed page has
   `Removed` in the After cell. A refactor with no visual difference keeps the
   pair and says `No visual change`.
5. If no UI changed, write `No user-facing UI changes in this release.` Do not
   leave the section ambiguous.
6. Create the release as a draft, upload every PNG as a release asset, update
   the notes, push the tag, wait for the `Release` workflow to attach the three
   builds, then publish. Never publish before that: publishing creates a
   missing tag, so the release would be public before its builds exist, and
   would stay so if they fail. With immutable releases, assets cannot be added
   after publishing at all.
7. Verify every image URL after publishing.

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
| `tracker/pubspec.yaml`, `tracker/assets/**`, fonts | Capture every screen that uses the changed asset or font. |
| `tracker/test/**`, `docs/**`, `.github/**` | Not UI by itself. Ignore unless the PR description says it changes what users see. |

For a shared widget, find its users instead of guessing:

```powershell
rg -l "ItemCard|showRestSheet|NumberKeypad" tracker/lib/ui
```

Then map those files to the screens below.

### Screenshots by feature

The sweep is `tracker/test/ui/visual_screenshots/visual_screenshot_sweep.dart`.
Each label below has one PNG per viewport in `manifest.json`. Capture the
page-level labels, including the variants in parentheses when the PR touches
that state.

| Feature folder | Capture |
|---|---|
| `tracker/lib/ui/feed/` | `Feed tab`, `Feed analytics` |
| `tracker/lib/ui/history/` | `History tab`, `History tab (restore strip)`, `History calendar sheet`, `Session detail page`, `Session detail page (folded)`, `Session edit page`, `Session edit page (edited set)`, `Session edit page (menu)`, `Session edit page (keypad)`, `Delete workout sheet`, `Discard changes sheet` |
| `tracker/lib/ui/workout/` | `Workout tab (in progress)`, `Workout tab (idle)`, `Workout tab (idle, long plan)`, `Workout tab (free workout)`, `Exercise page`, `Exercise page (keypad and steppers)`, `Exercise page (keypad and ruler)`, `Exercise page (errors)`, `Exercise page (compared with last time)`, `Exercise page (rest timer)`, `Exercise picker page`, `Train from sheet`, `End-workout dialog`, `Gym picker sheet`, `Gym factor sheet`, `Machine setup sheet` |
| `tracker/lib/ui/splits/` | `Splits tab`, `Splits tab (unsaved changes)`, `Split day editor`, `Split day editor (rest timer)`, `Split day editor (unsaved changes)`, `New split sheet`, `Split details sheet`, `Share split sheet`, `Review changes sheet`, `Set target sheet`, `Rep target sheet`, `Import split page`, `Split QR page` |
| `tracker/lib/ui/exercises/` | `Exercises tab`, `Exercises tab (movement)`, `Movement page`, `Exercise detail page`, `New exercise page` |
| `tracker/lib/ui/settings/` | `Settings page`, `Data settings page`, `Logging settings page`, `Logging settings page (ruler)`, `Logging settings page (phone keyboard)`, `Rest settings page`, `Rest settings page (timer)`, `Gyms page`, `Edit gym sheet`, `Settings choice sheet`, `Rest sheet` |
| `tracker/lib/ui/analytics/` | `Graph page`, `Progression page`, `Graph editor sheet`, `Feed analytics` |
| `tracker/lib/ui/core/ui/`, `tracker/lib/ui/core/themes/`, `tracker/lib/routing/`, `tracker/lib/main.dart` | All labels above |

Shared-file notes:

- `tracker/lib/ui/core/ui/rest_picker.dart` reaches `Rest sheet` and
  `Rest settings page (timer)`.
- `tracker/lib/ui/core/ui/segmented_control.dart` reaches every graph's
  range control, `Rest sheet` and the settings pages.
- `tracker/lib/ui/workout/widgets/rest_time.dart` reaches
  `Exercise page (rest timer)` and both `Rest settings page` captures.
- `tracker/lib/ui/settings/widgets/settings_list.dart` reaches
  `Settings choice sheet` and every settings page that opens it.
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
a window. The default release viewport is 800x600. Add 320x568 and 1280x720
when the PR changes responsive layout, text scaling, overflow, or a
small-screen-only state (CI runs only the 375x667 iPhone SE sweep; the other
sizes are manual captures).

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

```powershell
git worktree add "..\tracker-release-before-$tag" $prev
Push-Location "..\tracker-release-before-$tag"
if (-not (Test-Path .fvmrc)) {
  $flutter = (Select-String '^  flutter: (\d\S*)' tracker\pubspec.yaml).Matches[0].Groups[1].Value
  fvm use $flutter --force --skip-pub-get
}
Push-Location tracker
fvm flutter pub get
Pop-Location
fvm exec pwsh .\run-visual-tests.ps1
Pop-Location
Copy-Item "..\tracker-release-before-$tag\tracker\build\test_screenshots\*.png" "$stage\before\"
Copy-Item "..\tracker-release-before-$tag\tracker\build\test_screenshots\manifest.json" "$stage\before\"
```

If the previous tag cannot build with the installed Flutter SDK, use the last
tag that does build, note that base tag in the release notes, and capture from
it. Do not fake a before image by reverting files in the current tree.

### After: release commit

```powershell
pwsh .\run-visual-tests.ps1
Copy-Item tracker\build\test_screenshots\*.png "$stage\after\"
Copy-Item tracker\build\test_screenshots\manifest.json "$stage\after\"
```

Run before and after back to back on the same day. The sweep fixtures use
relative dates, so captures from different days will not line up. History and
workout screens show times relative to `DateTime.now()`, so small clock
differences between the two runs are expected and are not a visual change.

### Pick and rename the files

`manifest.json` maps every PNG to its label, size and dimensions. Filter by
label and width:

```powershell
$manifest = Get-Content "$stage\after\manifest.json" | ConvertFrom-Json
$manifest.entries |
  Where-Object { $_.label -eq 'Settings page' -and $_.width -eq 800 } |
  Select-Object file,label,size
```

Inspect the PNGs with the image reader. Use the same label and size in
`$stage\before`. If the label did not exist in the previous release, there is
no before image: that is a new page.

Rename the chosen files to stable, URL-safe names before uploading. The sweep
file name starts with an index that changes between runs; release URLs must not.

```powershell
function Get-Slug([string]$text) {
  ($text.ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
}

$slug = Get-Slug 'Settings page'
$before = Get-ChildItem "$stage\before\*_settings-page@800x600.png"
$after = Get-ChildItem "$stage\after\*_settings-page@800x600.png"
Copy-Item $before.FullName "$stage\upload\before-$slug-800x600.png"
Copy-Item $after.FullName "$stage\upload\after-$slug-800x600.png"
```

For one-off interaction states, use `capture.ps1 -Ref` from
[Screenshots and video](./01_screenshots-and-video.md), which captures both worktrees the same way.

Do not commit the PNGs. `tracker/build/` is gitignored; the images belong in
the release assets.

## 4. Upload the images and write the release body

`gh` has no `--attach` for releases. This is confirmed: the `--attach` flag
added in gh 2.99 covers issues, pull requests and comments, not
`gh release create` or `gh release edit`. For releases, upload the PNGs as
release assets and reference their public URLs in the Markdown body. This
works for draft releases too, which is what you want before publishing.

Create the draft if it does not exist yet:

```powershell
gh release create $tag --draft --title "Tracker $tag" --notes ""
```

This does not create the tag, so it starts no build. The tag pushed below
decides which commit is released.

Upload every before and after PNG. Use `--clobber` when re-running a draft:

```powershell
$images = Get-ChildItem "$stage\upload\*.png" | ForEach-Object FullName
gh release upload $tag $images --clobber
```

Build the asset base URL:

```powershell
$repo = gh repo view --json nameWithOwner -q .nameWithOwner
$assets = "https://github.com/$repo/releases/download/$tag"
```

Each image URL is `$assets/<file>`. Write the release notes with this shape.
Put the UI section near the top, before the PR list.

```markdown
# Tracker v0.0.4

## UI changes

### Settings page

Changed in [#97](https://github.com/raphvallee/Tracker/pull/97).

| Before (800x600) | After (800x600) |
| --- | --- |
| ![Settings page before](https://github.com/raphvallee/Tracker/releases/download/v0.0.4/before-settings-page-800x600.png) | ![Settings page after](https://github.com/raphvallee/Tracker/releases/download/v0.0.4/after-settings-page-800x600.png) |

### New page

New in this release.

| Before (800x600) | After (800x600) |
| --- | --- |
| Not present | ![New page after](https://github.com/raphvallee/Tracker/releases/download/v0.0.4/after-new-page-800x600.png) |

## What changed

...

## Pull requests

- [#97](https://github.com/raphvallee/Tracker/pull/97) feat(workout): add rest timer with per-exercise rest
```

Use one table per page. Keep pages in app order: Feed, History, Workout,
Splits, Exercises, Settings, Analytics, then sheets and dialogs. For a
responsive change, add one row per viewport or one table per viewport.

If you use `--generate-notes`, fetch the generated body first, prepend the UI
section, and then edit. Do not let a later edit drop the generated PR list.

Update the draft notes:

```powershell
gh release edit $tag --notes-file "$stage\release-notes.md"
```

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
`tracker-<version>-android.apk`, `tracker-<version>-windows-x64.zip` and every
image:

```powershell
gh release view $tag --json assets -q '.assets[].name'
gh release edit $tag --draft=false
```

The tag already exists, so publishing starts no second run.

### Verify

```powershell
gh release view $tag --json isDraft,body,assets `
  -q '{draft: .isDraft, assets: [.assets[].name]}'
gh release view $tag --json assets -q '.assets[] | [.name, .url] | @tsv'
gh release view $tag --web
```

Check each image renders, each table is side by side, and every URL points at
an asset that exists. Draft release assets require authentication, so a draft
preview may show broken images for anonymous viewers. Verify again after
publishing.

## 5. `gh` image support summary

| Target | Native inline images | How |
|---|---|---|
| Issue, PR, comment | Yes | `gh issue ... --attach`, `gh pr ... --attach`, repeatable, up to 50 files |
| PR review | Yes (gh 2.107+) | `gh pr review ... --attach` |
| Release body | No `--attach` | `gh release upload` plus Markdown asset URLs |
| Draft release | Same as release | Upload assets, push the tag, wait for the builds, then publish |

`--attach` rewrites a Markdown reference such as `![alt](./before.png)` in the
body to the uploaded URL. Release assets do not rewrite references, so use the
full `https://github.com/.../releases/download/...` URL.

For a pull request, follow
[Before and after for a pull request](./01_screenshots-and-video.md#before-and-after-for-a-pull-request).
Its attachments go to GitHub's attachment storage, not into a release.

## Troubleshooting

- An image 404s: copy the exact `url` from
  `gh release view "$tag" --json assets -q '.assets[] | [.name, .url] | @tsv'`.
  Tags with `+` or other characters are URL-encoded there.
- A draft preview shows broken images: draft release assets require
  authentication. Publish, then reload the release page.
- The previous tag does not build: use the last tag that builds, note the base
  tag in the release notes, and do not fake the before image.
- A sweep label is missing: the page may be new or renamed. Find the page class
  in the PR diff, add a `visit()` line to the sweep if it belongs there, and
  capture it from the release commit.
- `gh release upload` fails because an asset exists: add `--clobber` while the
  release is still a draft.

## Checklist

- [ ] `version:` in `pubspec.yaml` matches the tag, build number raised, merged.
- [ ] Previous tag identified and every merged PR in range inspected.
- [ ] UI PRs listed with their changed pages.
- [ ] Before captured from the previous tag.
- [ ] After captured from the release commit, same day and viewport.
- [ ] One Before/After table per changed page, including new, removed and no-visual-change pages.
- [ ] No UI changes stated explicitly when true.
- [ ] PNGs uploaded as release assets before publishing.
- [ ] Draft body updated with `gh release edit`.
- [ ] Tag pushed, `Release` run succeeded, all three builds on the draft.
- [ ] Release published.
- [ ] Every image URL renders and every asset exists.
