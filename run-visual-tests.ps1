#Runs the visual screenshot sweep and lists every captured PNG.
#
#Usage:  pwsh ./run-visual-tests.ps1 [-NoClean] [-Size 375x667] [-TextScale 2] [-Bold]
#
#Renders every app page/sheet at 375x667 (iPhone SE, 2nd gen), 320x568,
#800x600 and 1280x720 with real Inter text and Lucide/Material icon fonts,
#writing PNGs plus manifest.json to tracker/build/test_screenshots/
#(gitignored). CI runs the 375x667 sweep, and again at the largest text
#size with Bold Text; the other sizes are manual.
#-Size runs just one size (about a quarter of the time) - enough when only
#that viewport matters. For one page, capture.ps1 is faster still.
#-Size 440x956 is an iPhone Pro Max, 402x874 an iPhone 18 Pro (release images)
#and 393x852 an iPhone 14 Pro, each with its safe areas, and they run only when
#named. -TextScale and -Bold set the
#phone's text size and Bold Text, to see the app as somebody with large text
#does. With -TextScale, 375x667 is drawn as an iPhone SE, the tightest case:
#  pwsh ./run-visual-tests.ps1 -Size 375x667 -TextScale 2 -Bold
#Exit code = flutter test exit code. Files suffixed _FAIL are auto-captures
#of a screen that threw a render exception.
#Requires -Version 7
[CmdletBinding()]
param(
    # Keep existing screenshots (deterministic names overwrite same states).
    [switch]$NoClean,

    # Run one size only instead of all four. Empty means all four.
    [ValidateSet('', '375x667', '320x568', '800x600', '1280x720', '440x956', '402x874', '393x852')][string]$Size = '',

    # The phone's text size setting: 2 is 200%. Empty leaves text as it is.
    [string]$TextScale = '',

    # The phone's Bold Text setting.
    [switch]$Bold
)

$ErrorActionPreference = 'Stop'
$shots = Join-Path $PSScriptRoot 'tracker\build\test_screenshots'

if (-not $NoClean) {
    if (Test-Path -LiteralPath $shots) {
        Remove-Item -LiteralPath $shots -Recurse -Force -Confirm:$false
    }
}

$env:CAPTURE_TEXT_SCALE = $TextScale
$env:CAPTURE_BOLD = $Bold ? '1' : ''
Push-Location (Join-Path $PSScriptRoot 'tracker')
try {
    # One file per size (one Isar-backed case per process); run them one at a
    # time so each process can merge its entries into manifest.json.
    if ($Size) {
        fvm flutter test test/ui/visual_screenshots/visual_screenshots_${Size}_test.dart
    } else {
        # The four everyday sizes. A phone's size (440x956, 402x874, 393x852) runs only
        # when -Size asks for it: nobody waits for it otherwise.
        $all = '375x667', '320x568', '800x600', '1280x720' |
            ForEach-Object { "test/ui/visual_screenshots/visual_screenshots_${_}_test.dart" }
        fvm flutter test --concurrency=1 @all
    }
    $code = $LASTEXITCODE
}
finally {
    Pop-Location
}

if ($code -ne 0) {
    Write-Host "flutter test FAILED (exit $code) — inspect the *_FAIL*.png captures next to the passing shots." -ForegroundColor Red
}

$pngs = @(Get-ChildItem -LiteralPath $shots -Filter *.png -ErrorAction SilentlyContinue | Sort-Object Name)
Write-Host ''
Write-Host "=== $($pngs.Count) screenshots in $shots ==="
$pngs | ForEach-Object { Write-Host $_.FullName }
Write-Host "Manifest: $(Join-Path $shots 'manifest.json')"

exit $code
