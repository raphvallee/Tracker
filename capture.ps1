#Captures one still or one video of the app, headlessly: a named scenario in
#tracker/test/ui/visual_screenshots/capture_scenario_test.dart is pumped on
#the sweep fixtures by `flutter test`, stills come from its RepaintBoundary
#and videos from the PNG frame sequence it renders (encoded here once).
#No app window, no ffmpeg gdigrab, no sentinel file. See
#docs/operations/01_screenshots-and-video.md.
#
#Usage:
#  pwsh ./capture.ps1 -Scenario settings
#  pwsh ./capture.ps1 -Scenario exercise-keypad -Size 800x600
#  pwsh ./capture.ps1 -Scenario feed-tour -Mode video
#  pwsh ./capture.ps1 -Scenario settings -Ref origin/main   (before/after pair)
#
#-Ref captures the same scenario at <ref> in a throwaway worktree (the four
#capture files are copied into it) and writes before-*/after-* plus a
#pr-body.md snippet under tracker/build/pr/. -Out is not combinable with -Ref.
#Needs fvm on PATH, and ffmpeg too when -Mode video.
#Requires -Version 7
[CmdletBinding()]
param(
    # Scenario name from capture_scenario_test.dart (feed lists them on error).
    [Parameter(Mandatory)][string]$Scenario,

    [ValidateSet('still', 'video')][string]$Mode = 'still',

    [ValidateSet('375x667', '320x568', '800x600', '1280x720')][string]$Size = '375x667',

    # Still/video resolution multiplier: 2 = retina (750x1334 at 375x667).
    [double]$Dpr = 2,

    # Video frames per second (frame step in the scenario harness).
    [int]$Fps = 30,

    # Output file. Default: tracker/build/captures/<scenario>@<size>.<ext>
    [string]$Out = '',

    # Before/after pair against this git ref (e.g. origin/main, a tag).
    [string]$Ref = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = $PSScriptRoot
$tracker = Join-Path $repoRoot 'tracker'
$capturesDir = Join-Path $tracker 'build\captures'
$stillDir = Join-Path $capturesDir 'single'
$framesDir = Join-Path $capturesDir 'frames'
$testFile = 'test/ui/visual_screenshots/capture_scenario_test.dart'

function Resolve-OutPath([string]$path, [string]$defaultName) {
    if (-not $path) { $path = Join-Path $capturesDir $defaultName }
    elseif (-not [System.IO.Path]::IsPathRooted($path)) {
        $path = Join-Path (Get-Location) $path
    }
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    $parent = Split-Path $resolved -Parent
    if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    return $resolved
}

function Invoke-Capture([string]$root, [string]$outPath) {
    $trackerDir = Join-Path $root 'tracker'
    $captureRoot = Join-Path $trackerDir 'build\captures'
    $still = Join-Path $captureRoot 'single'
    $frames = Join-Path $captureRoot 'frames'
    foreach ($d in @($still, $frames)) {
        if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $d | Out-Null
    }

    $defines = @(
        "--dart-define=CAPTURE_SCENARIO=$Scenario",
        "--dart-define=CAPTURE_MODE=$Mode",
        "--dart-define=CAPTURE_SIZE=$Size",
        "--dart-define=CAPTURE_DPR=$Dpr",
        "--dart-define=CAPTURE_FPS=$Fps",
        "--dart-define=CAPTURE_STILL_DIR=$still",
        "--dart-define=CAPTURE_FRAMES_DIR=$frames"
    )
    Write-Host "Capturing '$Scenario' ($Mode, $Size @${Dpr}x) headlessly..."
    Push-Location $trackerDir
    try {
        & fvm flutter test @defines $testFile
        $code = $LASTEXITCODE
    } finally { Pop-Location }

    if ($Mode -eq 'still') {
        $pngs = @(Get-ChildItem -LiteralPath $still -Filter *.png -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notlike '*_FAIL*' })
        if ($pngs.Count -ne 1) {
            throw "Expected exactly one still in $still, found $($pngs.Count). " +
                  "Test exit was $code; see the flutter test output above."
        }
        Copy-Item -LiteralPath $pngs[0].FullName -Destination $outPath -Force
    } else {
        $framesFound = @(Get-ChildItem -LiteralPath $frames -Filter 'frame_*.png' -ErrorAction SilentlyContinue)
        if ($framesFound.Count -lt 2) {
            throw "Expected video frames in $frames, found $($framesFound.Count). " +
                  "Test exit was $code; see the flutter test output above."
        }
        $ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue)?.Source
        if (-not $ffmpeg) { throw 'ffmpeg not found on PATH (needed to encode the video). Install it or add its bin dir to PATH.' }
        $seq = Join-Path $frames 'frame_%05d.png'
        # Even dimensions floor: yuv420p cannot encode odd sizes (375x667 @1x).
        & $ffmpeg -hide_banner -loglevel error -framerate $Fps -i $seq `
            -vf 'scale=trunc(iw/2)*2:trunc(ih/2)*2' `
            -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p `
            -movflags +faststart -r $Fps -y $outPath
        if ($LASTEXITCODE -ne 0) { throw "ffmpeg encode failed (exit $LASTEXITCODE)" }
        Write-Host "Frames kept in $frames ($($framesFound.Count) frames)"
    }

    $item = Get-Item -LiteralPath $outPath
    Write-Host ("Capture saved: {0} ({1:N0} KB)" -f $item.FullName, ($item.Length / 1KB))
    if ($code -ne 0) { throw "Capture test failed (exit $code); the file above is still saved for inspection." }
}

if ($Ref) {
    if ($Out) { throw '-Out cannot be combined with -Ref: the pair names are fixed (before-*/after-*).' }
    $ext = if ($Mode -eq 'video') { 'mp4' } else { 'png' }
    $stage = Join-Path $tracker 'build\pr'
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $slug = "$Scenario@$Size"
    $afterOut = Join-Path $stage "after-$slug.$ext"
    $beforeOut = Join-Path $stage "before-$slug.$ext"

    Invoke-Capture $repoRoot $afterOut

    git -C $repoRoot rev-parse --verify "$Ref^{commit}" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Git ref not found: $Ref" }
    $beforeRoot = Join-Path (Split-Path $repoRoot -Parent) "tracker-capture-before-$PID"
    if (Test-Path -LiteralPath $beforeRoot) { throw "Refusing to reuse existing worktree path: $beforeRoot" }
    try {
        git -C $repoRoot worktree add --detach $beforeRoot $Ref
        if ($LASTEXITCODE -ne 0) { throw "git worktree add failed for $Ref" }
        # The harness files, copied so the before tree captures the same
        # scenario. They only use testing/ helpers that predate them; a ref
        # older than test_fixtures.dart cannot be captured this way (use the
        # sweep in that tree instead, see the doc).
        $copyFiles = @(
            'capture.ps1',
            'tracker\testing\capture_harness.dart',
            'tracker\testing\screenshot_helpers.dart',
            'tracker\test\ui\visual_screenshots\capture_scenario_test.dart'
        )
        foreach ($rel in $copyFiles) {
            $dest = Join-Path $beforeRoot $rel
            New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
            Copy-Item -LiteralPath (Join-Path $repoRoot $rel) -Destination $dest -Force
        }
        if (-not (Test-Path -LiteralPath (Join-Path $beforeRoot 'tracker\testing\test_fixtures.dart'))) {
            throw "Ref $Ref predates tracker/testing/test_fixtures.dart; capture its stills with the sweep in that worktree instead."
        }
        Push-Location (Join-Path $beforeRoot 'tracker')
        try {
            & fvm flutter pub get
            if ($LASTEXITCODE -ne 0) { throw "fvm flutter pub get failed in the before worktree" }
        } finally { Pop-Location }

        # Run the copied script in the before tree (same scenario, same params).
        & pwsh (Join-Path $beforeRoot 'capture.ps1') -Scenario $Scenario -Mode $Mode `
            -Size $Size -Dpr $Dpr -Fps $Fps -Out $beforeOut
        if ($LASTEXITCODE -ne 0) { throw 'Before capture failed; see its output above.' }
    } finally {
        git -C $repoRoot worktree remove --force $beforeRoot 2>$null | Out-Null
    }

    $bodyPath = Join-Path $stage 'pr-body.md'
    if ($Mode -eq 'video') {
        $body = @"
## Before and after

Before:

![](./before-$slug.mp4)

After:

![](./after-$slug.mp4)
"@
    } else {
        $body = @"
## Before and after

| Before | After |
| --- | --- |
| ![${Scenario} before](./before-$slug.png) | ![${Scenario} after](./after-$slug.png) |
"@
    }
    Set-Content -LiteralPath $bodyPath -Value $body -NoNewline
    Write-Host "Before/after pair in $stage (snippet: $bodyPath)"
    return
}

$ext = if ($Mode -eq 'video') { 'mp4' } else { 'png' }
$outPath = Resolve-OutPath $Out "$Scenario@$Size.$ext"
Invoke-Capture $repoRoot $outPath
