#Captures stills or videos of the app, headlessly: `flutter test` pumps each
#scenario on the sweep fixtures, stills come from its RepaintBoundary and
#videos from the frames it renders. No app window. See
#docs/operations/01_screenshots-and-video.md.
#
#Usage:
#  pwsh ./capture.ps1 -Scenario settings
#  pwsh ./capture.ps1 -Scenario settings,exercise-keypad -Size 800x600
#  pwsh ./capture.ps1 -Scenario feed-tour -Mode video
#  pwsh ./capture.ps1 -Scenario settings,my-change -Ref origin/main   (before/after)
#
#A scenario is tracker/test/scratch/<name>_test.dart when that file exists (for
#one pull request, git ignores the folder), otherwise the one of that name in
#tracker/testing/capture_scenarios.dart.
#
#Name every scenario in one call: they compile once and run side by side.
#
#-Ref captures the same scenarios at <ref> too, in tracker/build/before, and
#writes before-*/after-* plus a pr-body.md snippet to tracker/build/pr/.
#Needs fvm on PATH, and ffmpeg too when -Mode video.
#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Scenario,

    [ValidateSet('still', 'video')][string]$Mode = 'still',

    [ValidateSet('375x667', '320x568', '800x600', '1280x720', '440x956', '402x874', '393x852')][string]$Size = '375x667',

    # The phone's text size setting: 2 is 200%. Empty leaves text as it is.
    [string]$TextScale = '',

    # The phone's Bold Text setting.
    [switch]$Bold,

    # Still/video resolution multiplier: 2 = retina (750x1334 at 375x667).
    [double]$Dpr = 2,

    # Video frames per second (frame step in the scenario harness).
    [int]$Fps = 30,

    # Output file, for one scenario without -Ref.
    # Default: tracker/build/captures/<scenario>@<size>.<ext>
    [string]$Out = '',

    # Before/after pairs against this git ref (e.g. origin/main, a tag).
    [string]$Ref = ''
)

$ErrorActionPreference = 'Stop'
$tracker = Join-Path $PSScriptRoot 'tracker'
$beforeRoot = Join-Path $tracker 'build/before'
$ext = $Mode -eq 'video' ? 'mp4' : 'png'
# `pwsh -File` hands over "a,b" as one text.
$names = @($Scenario -split ',' | ForEach-Object Trim | Where-Object { $_ } | Select-Object -Unique)

if ($Out -and ($Ref -or $names.Count -gt 1)) {
    throw '-Out takes one scenario and no -Ref: the other names are fixed.'
}
foreach ($name in $names) {
    if ($name -notmatch '^[\w-]+$') { throw "Not a scenario name: $name" }
}
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue)?.Source
if ($Mode -eq 'video' -and -not $ffmpeg) { throw 'ffmpeg is not on PATH, and it encodes the video.' }

function Test-Scratch([string]$name) {
    Test-Path -LiteralPath (Join-Path $tracker "test/scratch/${name}_test.dart")
}

# The test file that captures a scenario, from the package root.
function Get-Entry([string]$name) {
    (Test-Scratch $name) ? "test/scratch/${name}_test.dart" : "build/captures/entries/${name}_test.dart"
}

# Empties what the last run left and writes the entry of every named scenario.
# One file each: an Isar-backed case needs a process of its own.
function Initialize-Package([string]$package) {
    $captures = Join-Path $package 'build/captures'
    New-Item -ItemType Directory -Force -Path (Join-Path $captures 'entries') | Out-Null
    foreach ($name in $names) {
        foreach ($kind in 'stills', 'frames') {
            $folder = Join-Path $captures "$kind/$name"
            if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
        }
        if (Test-Scratch $name) { continue }
        Set-Content -LiteralPath (Join-Path $package (Get-Entry $name)) -Value @"
// Written by capture.ps1.
import '../../../testing/capture_scenarios.dart';

void main() => captureNamed('$name');
"@
    }
    if (-not (Test-Path -LiteralPath (Join-Path $package '.dart_tool/package_config.json'))) {
        Push-Location $package
        try {
            $log = fvm flutter pub get 2>&1
            if ($LASTEXITCODE -ne 0) { throw "pub get failed in ${package}:`n$($log -join "`n")" }
        } finally { Pop-Location }
    }
}

# <ref> in tracker/build/before, with the capture files of this tree. The folder
# stays for the next pair: its packages and its compiled app are what is slow.
function Initialize-Before {
    $commit = git -C $PSScriptRoot rev-parse --verify --quiet "$Ref^{commit}"
    if ($LASTEXITCODE -ne 0) { throw "Git ref not found: $Ref" }
    $package = Join-Path $beforeRoot 'tracker'
    $stamp = Join-Path $beforeRoot 'commit.txt'
    New-Item -ItemType Directory -Force -Path $package | Out-Null
    if (-not (Test-Path -LiteralPath $stamp) -or (Get-Content -LiteralPath $stamp) -ne $commit) {
        Get-ChildItem -LiteralPath $beforeRoot -Force -Exclude 'tracker' | Remove-Item -Recurse -Force
        Get-ChildItem -LiteralPath $package -Force -Exclude 'build' | Remove-Item -Recurse -Force
        Push-Location $beforeRoot
        try {
            git -C $PSScriptRoot archive --format=tar -o (Join-Path $beforeRoot 'tree.tar') $commit tracker
            if ($LASTEXITCODE -ne 0) { throw "git could not export $commit" }
            tar -xf tree.tar
            if ($LASTEXITCODE -ne 0) { throw 'tar could not unpack tree.tar' }
            Remove-Item -LiteralPath tree.tar
        } finally { Pop-Location }
        if (-not (Test-Path -LiteralPath (Join-Path $package 'testing/test_fixtures.dart'))) {
            throw "$Ref is older than tracker/testing/test_fixtures.dart. Capture it with the sweep in a worktree instead."
        }
        Set-Content -LiteralPath $stamp -Value $commit -NoNewline
    }
    $files = @('testing/capture_harness.dart', 'testing/simulated_keyboard.dart', 'testing/screenshot_helpers.dart', 'testing/capture_scenarios.dart')
    $files += $names | Where-Object { Test-Scratch $_ } | ForEach-Object { "test/scratch/${_}_test.dart" }
    foreach ($file in $files) {
        $copy = Join-Path $package $file
        New-Item -ItemType Directory -Force -Path (Split-Path $copy) | Out-Null
        Copy-Item -LiteralPath (Join-Path $tracker $file) -Destination $copy -Force
    }
    return $package
}

$sides = @(@{ Name = 'after'; Package = $tracker })
if ($Ref) { $sides += @{ Name = 'before'; Package = Initialize-Before } }
foreach ($side in $sides) { Initialize-Package $side.Package }

$env:CAPTURE_MODE = $Mode
$env:CAPTURE_SIZE = $Size
$env:CAPTURE_TEXT_SCALE = $TextScale
$env:CAPTURE_BOLD = $Bold ? '1' : ''
$env:CAPTURE_DPR = $Dpr.ToString([cultureinfo]::InvariantCulture)
$env:CAPTURE_FPS = $Fps
$entries = @($names | ForEach-Object { Get-Entry $_ })
Write-Host "Capturing $($names -join ', ') ($Mode, $Size @${Dpr}x)$($Ref ? ", and at $Ref" : '')..."
$jobs = foreach ($side in $sides) {
    Start-ThreadJob -ArgumentList $side.Package, $entries {
        param($package, $entries)
        Set-Location -LiteralPath $package
        fvm flutter test --no-pub @entries 2>&1 | ForEach-Object { "$_" }
    }
}
$logs = @($jobs | ForEach-Object { , @(Receive-Job $_ -Wait -AutoRemoveJob) })

# Turns what a scenario left behind into its file, or says why there is none.
function Save-Capture([string]$package, [string]$name, [string]$file) {
    New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
    $folder = Join-Path $package "build/captures/$($Mode -eq 'video' ? 'frames' : 'stills')/$name"
    $pngs = @(Get-ChildItem -LiteralPath $folder -Filter *.png -ErrorAction SilentlyContinue |
        Where-Object Name -NotLike '*_FAIL*')
    if ($Mode -eq 'still') {
        if ($pngs.Count -ne 1) { return "shot $($pngs.Count) stills, a still scenario shoots exactly one" }
        Copy-Item -LiteralPath $pngs[0].FullName -Destination $file -Force
        return
    }
    if ($pngs.Count -lt 2) { return "rendered $($pngs.Count) frames" }
    # Even dimensions: yuv420p cannot encode odd sizes (375x667 @1x).
    & $ffmpeg -hide_banner -loglevel error -framerate $Fps -i (Join-Path $folder 'frame_%05d.png') `
        -vf 'scale=trunc(iw/2)*2:trunc(ih/2)*2' `
        -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p `
        -movflags +faststart -r $Fps -y $file
    if ($LASTEXITCODE -ne 0) { return "ffmpeg failed ($LASTEXITCODE)" }
}

$stage = Join-Path $tracker 'build/pr'
$problems = @()
for ($i = 0; $i -lt $sides.Count; $i++) {
    $side = $sides[$i]
    $failed = $false
    foreach ($name in $names) {
        $file = $Ref ? (Join-Path $stage "$($side.Name)-$name@$Size.$ext") :
            $Out ? $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out) :
            (Join-Path $tracker "build/captures/$name@$Size.$ext")
        # A file of an earlier run would pass for this one's.
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        $why = Save-Capture $side.Package $name $file
        if ($why) { $problems += "$($side.Name) ${name}: $why"; $failed = $true }
        else { Write-Host ('Capture saved: {0} ({1:N0} KB)' -f (Get-Item -LiteralPath $file).FullName, ((Get-Item -LiteralPath $file).Length / 1KB)) }
    }
    $passed = $logs[$i] -match 'All tests passed!'
    if (-not $passed) { $problems += "$($side.Name): a scenario failed, see its output above" }
    if ($failed -or -not $passed) {
        Write-Host "--- $($side.Name): flutter test ---"
        $logs[$i] | Where-Object { $_ -notmatch '^\d\d:\d\d \+\d+( -\d+)?: (loading|capture)' } |
            Select-Object -First 60 | Write-Host
        if ($logs[$i] -match 'capture_scenarios\.dart:\d+:\d+: Error') {
            Write-Host "$Ref does not have what a scenario in capture_scenarios.dart uses. Put yours in tracker/test/scratch/: only that file has to compile there."
        }
    }
}

if ($Ref) {
    $body = if ($Mode -eq 'video') {
        foreach ($name in $names) {
            "### $name", '', 'Before:', '', "![](./before-$name@$Size.mp4)", '', 'After:', '', "![](./after-$name@$Size.mp4)", ''
        }
    } else {
        '| Before | After |', '| --- | --- |'
        foreach ($name in $names) {
            "| ![$name before](./before-$name@$Size.png) | ![$name after](./after-$name@$Size.png) |"
        }
    }
    $bodyPath = Join-Path $stage 'pr-body.md'
    Set-Content -LiteralPath $bodyPath -Value (@('## Before and after', '') + $body)
    Write-Host "Snippet for the pull request: $bodyPath"
}
if ($problems) {
    $problems | ForEach-Object { Write-Host "FAILED  $_" }
    exit 1
}
