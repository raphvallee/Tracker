#Checks a change: the analyzer, the app's own rules (tools/tracker_lints) and
#the tests it touches, side by side. Prints only what is wrong, and what
#tools/tracker_lints/hig.yaml only warns about in the files you changed.
#
#Usage:
#  pwsh ./check.ps1                          tests that changed or import what changed
#  pwsh ./check.ps1 test/domain test/ui/workout/workout_cubit_test.dart
#  pwsh ./check.ps1 -NoTests
#  pwsh ./check.ps1 -AllWarnings             the warnings of every file
#
#Test paths are relative to tracker/. Exit code 0 means all of it is clean.
#Requires -Version 7
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(ValueFromRemainingArguments)][string[]]$Tests,

    # The analyzer and the rules only.
    [switch]$NoTests,

    # Not only those in the files that changed.
    [switch]$AllWarnings,

    # What "changed" is measured from, besides what is not committed yet.
    [string]$Base = 'origin/main'
)

$ErrorActionPreference = 'Stop'
$tracker = Join-Path $PSScriptRoot 'tracker'
$lints = Join-Path $PSScriptRoot 'tools/tracker_lints'

# The Dart files of tracker/ this branch changed, from tracker/.
function Get-ChangedFiles {
    $from = git -C $PSScriptRoot merge-base HEAD $Base 2>$null
    if (-not $from) { $from = 'HEAD' }
    $changed = @(git -C $tracker diff --name-only --diff-filter=d --relative $from -- '*.dart') +
        @(git -C $tracker ls-files --others --exclude-standard -- '*.dart')
    $changed | Sort-Object -Unique
}

# A test is touched when it changed, or when it names a changed file in an import.
function Get-TouchedTests {
    $changed = @(Get-ChangedFiles)
    $touched = @($changed | Where-Object { $_ -match '^test/.*_test\.dart$' })
    $imports = @($changed | Where-Object { $_ -match '^(lib|testing)/' -and $_ -notmatch '\.g\.dart$' } |
        ForEach-Object { '/' + ($_ -replace '^(lib|testing)/', '') + "'" })
    if ($imports) {
        $patterns = $imports | ForEach-Object { '-e', $_ }
        $touched += @(git -C $tracker grep --untracked -lF @patterns -- 'test/*_test.dart')
    }
    # The sweeps render every page: run-visual-tests.ps1 runs them when wanted.
    $touched | Where-Object { $_ -notmatch 'visual_screenshots' } | Sort-Object -Unique
}

# The rules, compiled once for each version of them and of Dart, and shared by
# every worktree. It reads hig.yaml each time it runs, so that is no part of this.
function Get-RulesProgram {
    $sources = Get-ChildItem -LiteralPath $lints -Recurse -File -Include *.dart, pubspec.* |
        Where-Object FullName -NotMatch '[\\/](\.dart_tool|test)[\\/]' | Sort-Object FullName
    $versions = @($sources | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName).Hash }) +
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot '.fvmrc')).Hash
    $stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($versions -join ''))
    $key = (Get-FileHash -InputStream $stream).Hash.Substring(0, 16)
    Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "tracker_lints/$key$($IsWindows ? '.exe' : '')"
}

if (-not (Test-Path -LiteralPath (Join-Path $tracker '.dart_tool/package_config.json'))) {
    Push-Location $tracker
    try { fvm flutter pub get | Out-Null } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw 'fvm flutter pub get failed in tracker/' }
}

if (-not $NoTests -and -not $Tests) { $Tests = @(Get-TouchedTests) }
foreach ($path in $Tests) {
    if (-not (Test-Path -LiteralPath (Join-Path $tracker $path))) { throw "No such test in tracker/: $path" }
}

$jobs = [ordered]@{}
$jobs['analyze'] = Start-ThreadJob -ArgumentList $tracker {
    param($tracker)
    Set-Location -LiteralPath $tracker
    fvm flutter analyze --no-pub 2>&1 | ForEach-Object { "$_" }
    "exit $LASTEXITCODE"
}
$jobs['rules'] = Start-ThreadJob -ArgumentList $lints, $tracker, (Get-RulesProgram) {
    param($lints, $tracker, $program)
    if (-not (Test-Path -LiteralPath $program)) {
        Set-Location -LiteralPath $lints
        New-Item -ItemType Directory -Force -Path (Split-Path $program) | Out-Null
        $new = "$program.$PID"
        $log = @(fvm dart pub get 2>&1) + @(fvm dart compile exe bin/tracker_lints.dart -o $new 2>&1)
        if (-not (Test-Path -LiteralPath $new)) { $log | ForEach-Object { "$_" }; 'exit 2'; return }
        # Another worktree may have been first, and may be running it.
        if (Test-Path -LiteralPath $program) { Remove-Item -LiteralPath $new } else { Move-Item -LiteralPath $new $program }
    }
    & $program $tracker 2>&1 | ForEach-Object { "$_" }
    "exit $LASTEXITCODE"
}
if ($Tests -and -not $NoTests) {
    $jobs['test'] = Start-ThreadJob -ArgumentList $tracker, $Tests {
        param($tracker, $tests)
        Set-Location -LiteralPath $tracker
        fvm flutter test --no-pub -r failures-only @tests 2>&1 | ForEach-Object { "$_" }
        "exit $LASTEXITCODE"
    }
}

$changedFiles = @(Get-ChangedFiles)
# Warnings in files that did not change are only counted.
function Write-Findings($name, $lines) {
    # A test that checks the pages prints all of its own.
    $hidden = $AllWarnings -or $name -ne 'rules' ? @() :
        @($lines | Where-Object { $_ -match ' warn hig_lints/' -and ($_ -split ':')[0] -notin $changedFiles })
    $lines | Where-Object { $_ -notin $hidden } | Write-Host
    if ($hidden) { Write-Host "        $($hidden.Count) warnings in files you did not change: -AllWarnings" }
}

$failed = @()
foreach ($name in $jobs.Keys) {
    $output = @(Receive-Job $jobs[$name] -Wait -AutoRemoveJob)
    $what = $name -eq 'test' ? "test ($($Tests.Count) paths)" : $name
    if ($output[-1] -eq 'exit 0') {
        Write-Host "ok      $what"
        Write-Findings $name @($output -match ' warn hig_lints/')
        continue
    }
    $failed += $name
    Write-Host "FAILED  $what"
    Write-Findings $name @($output | Select-Object -SkipLast 1)
}
if (-not $NoTests -and -not $Tests) { Write-Host 'no test imports what changed' }
exit ($failed ? 1 : 0)
