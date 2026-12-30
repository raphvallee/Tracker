#Measures frame times of this checkout against another commit, on the Android
#emulator, and prints what got slower, what got faster and what is still over
#the target. docs/operations/02_frame-times.md says how to use it and what spoils
#the numbers, 03_frame-audit.md beside it holds the last full table.
#
#Usage:
#  pwsh ./compare-frame-times.ps1 -Areas 'splits','day editor'
#  pwsh ./compare-frame-times.ps1                      every area, about 2.5 h
#  pwsh ./compare-frame-times.ps1 -Areas exercises -Trace 'to the Equipment view'
#
#Both builds are profile builds of the app driven by the same test, this
#checkout's tracker/benchmark/frame_audit_device_test.dart (its areas are the
#names -Areas takes), launched in turns so that a slow moment of the PC hits
#both. Uncommitted changes are measured too. They install under their own
#application id, so a Tracker already on the device keeps its data.
#
#Only one instance runs at a time on this PC: another one waits for its turn,
#because two would spoil each other's numbers. Do not build or run tests in the
#meantime either. A control (a box sliding on an empty page) shows whether the
#PC was quiet: its worst frame is usually 1 to 2 ms. The script stops after the
#first launch whose control is over 3 ms.
#
#-Trace measures nothing against the base. It lists what took the time in the
#heaviest frames of the actions whose name contains the text.
#
#Results go to tracker/build/frame_times/ (gitignored): table.md, trace.json.
#Exit code: 0 measured, 1 a step failed or the PC was too busy.
#Requires -Version 7
[CmdletBinding()]
param(
    # Areas of the test to run; none runs them all.
    [string[]]$Areas = @(),

    # What this checkout is measured against.
    [string]$Base = 'origin/main',

    # Launches of each build, and repeats of every action in a launch.
    [ValidateRange(1, 20)][int]$Rounds = 3,
    [ValidateRange(1, 20)][int]$Runs = 2,

    # The worst frame an action may have in a typical repeat, in ms.
    [double]$Target = 4,

    # Trace the actions whose "area | name" contains one of these instead.
    [string[]]$Trace = @(),

    [string]$Device = 'emulator-5554',

    # Processors the emulator may use while measuring. Windows otherwise moves
    # it to the slow cores of a hybrid CPU as it likes, which changes every
    # number several times over. The default is the fast cores of an i7-13700K.
    # macOS chooses the cores itself, so this does nothing there.
    [long]$Cores = 0xFFFF
)

$ErrorActionPreference = 'Stop'
# A native command that fails is read from its exit code, below.
$PSNativeCommandUseErrorActionPreference = $false

# Android Studio installs adb without putting it on the PATH.
if (-not (Get-Command adb -ErrorAction Ignore)) {
    $sdk = $env:ANDROID_HOME ? $env:ANDROID_HOME :
    $IsMacOS ? "$HOME/Library/Android/sdk" :
    $IsWindows ? "$env:LOCALAPPDATA/Android/Sdk" : "$HOME/Android/Sdk"
    $tools = Join-Path $sdk 'platform-tools'
    if (-not (Test-Path $tools)) { throw "adb is not on the PATH, and there is no $tools" }
    $env:PATH += [IO.Path]::PathSeparator + $tools
}

$root = $PSScriptRoot
$out = Join-Path $root 'tracker/build/frame_times'
$data = Join-Path $out 'data'
$benchId = 'me.raph.tracker.bench'
$deviceConfig = '/data/local/tmp/frame_audit.json'
$harness = 'tracker/benchmark/frame_audit_device_test.dart',
'tracker/benchmark/frame_audit_support.dart',
'tracker/benchmark/calendar_benchmark_support.dart',
'tracker/benchmark/drive/frame_audit_driver.dart'

function Invoke-Git {
    $result = git -C $root @args
    if ($LASTEXITCODE -ne 0) { throw "git $args failed" }
    $result
}

# This checkout as a tree, uncommitted and new files included, without touching
# its index.
function Get-WorkingTree {
    $index = Join-Path $out 'index'
    Remove-Item -LiteralPath $index -Force -ErrorAction Ignore
    $env:GIT_INDEX_FILE = $index
    try {
        Invoke-Git read-tree HEAD
        Invoke-Git add -A 2>$null
        Invoke-Git write-tree
    }
    finally {
        Remove-Item Env:GIT_INDEX_FILE
        Remove-Item -LiteralPath $index -Force -ErrorAction Ignore
    }
}

# Builds a commit or tree in its own copy, with this checkout's test. A copy
# that is still that very build is kept.
function Build-Copy([string]$Name, [string]$Tree) {
    $copy = Join-Path $out $Name
    $app = Join-Path $copy 'tracker'
    $stampFile = Join-Path $out "$Name.stamp"
    $stamp = (@(Invoke-Git rev-parse "${Tree}:tracker") + ($harness | ForEach-Object {
                (Get-FileHash -LiteralPath (Join-Path $root $_)).Hash })) -join ' '
    $apk = Join-Path $app 'build/app/outputs/flutter-apk/app-profile.apk'
    if ((Test-Path $stampFile) -and (Test-Path $apk) -and
        (Get-Content $stampFile -Raw).Trim() -eq $stamp) {
        Write-Host "$Name is already built"
        return
    }
    Remove-Item -LiteralPath $stampFile -Force -ErrorAction Ignore
    # Everything but what the last build left goes, deleted files included.
    if (Test-Path $app) {
        Get-ChildItem $app -Force |
            Where-Object Name -NotIn 'build', '.dart_tool' |
            Remove-Item -Recurse -Force
    }
    New-Item -ItemType Directory -Force $copy | Out-Null
    $tar = Join-Path $out "$Name.tar"
    # With its own .fvmrc, so that a new Flutter can be measured against the old
    # one. A commit from before FVM has none and takes this checkout's.
    Remove-Item -LiteralPath (Join-Path $copy '.fvmrc') -Force -ErrorAction Ignore
    $paths = @(Invoke-Git ls-tree --name-only $Tree tracker .fvmrc)
    Invoke-Git archive --format=tar -o $tar $Tree @paths
    # By relative path: the tar of Git for Windows reads "D:" as a host.
    Push-Location $copy
    try { tar -xf "../$Name.tar" }
    finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "tar could not unpack $tar" }
    Remove-Item -LiteralPath $tar
    foreach ($file in $harness) {
        $to = Join-Path $copy $file
        New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
        Copy-Item -LiteralPath (Join-Path $root $file) $to -Force
    }
    $gradle = Join-Path $app 'android/app/build.gradle.kts'
    $text = Get-Content $gradle -Raw
    $own = $text.Replace('applicationId = "me.raph.tracker"', "applicationId = `"$benchId`"")
    if ($own -eq $text) { throw "no application id to replace in $gradle" }
    Set-Content $gradle $own -NoNewline

    $abi = adb -s $Device shell getprop ro.product.cpu.abi
    $platform = $abi -match 'x86_64' ? 'android-x64' : 'android-arm64'
    Write-Host "building $Name ($Tree)"
    $log = Join-Path $out "$Name-build.log"
    Push-Location $app
    try {
        fvm flutter build apk --profile --target-platform $platform --target=benchmark/frame_audit_device_test.dart *> $log
        $code = $LASTEXITCODE
    }
    finally { Pop-Location }
    if ($code -ne 0) {
        Get-Content $log -Tail 20 | Write-Host
        throw "$Name does not build (exit $code). When the test uses something the base does not have, measure against a commit that has it."
    }
    Set-Content $stampFile $stamp
}

function Set-EmulatorCores([long]$Mask) {
    # .NET throws on macOS, which has no way to pin a process.
    if ($IsMacOS) { return }
    foreach ($process in Get-Process 'qemu-system-*' -ErrorAction Ignore) {
        $process.ProcessorAffinity = [IntPtr]$Mask
    }
}

# One launch of a build. Gives back what the test recorded.
function Invoke-Launch([string]$Name, [string]$Label, [hashtable]$Config, [string[]]$Flags = @()) {
    $file = Join-Path $out 'config.json'
    $Config | ConvertTo-Json -Compress | Set-Content $file
    adb -s $Device push $file $deviceConfig *> $null
    if ($LASTEXITCODE -ne 0) { throw "no device $Device" }
    adb -s $Device shell chmod 644 $deviceConfig
    # The emulator is a new process after a restart.
    Set-EmulatorCores ($Cores -band $allCores)
    Write-Host "$(Get-Date -Format HH:mm) $Label"
    $app = Join-Path $out "$Name/tracker"
    $result = Join-Path $app 'build/frame_audit.json'
    $log = Join-Path $data "$Label.log"
    Remove-Item -LiteralPath $result -Force -ErrorAction Ignore
    Push-Location $app
    try {
        fvm flutter drive @Flags --profile -d $Device --use-application-binary=build/app/outputs/flutter-apk/app-profile.apk --driver=benchmark/drive/frame_audit_driver.dart --target=benchmark/frame_audit_device_test.dart *> $log
        $code = $LASTEXITCODE
    }
    finally { Pop-Location }
    if ($code -ne 0 -or -not (Test-Path $result)) {
        Get-Content $log -Tail 15 | Write-Host
        throw "$Label failed (exit $code), see $log"
    }
    $recorded = Get-Content $result -Raw | ConvertFrom-Json
    foreach ($failure in $recorded.failures) { Write-Warning "$Label, not measured: $failure" }
    $script:failures += @($recorded.failures).Count
    Copy-Item $result (Join-Path $data "$Label.json")
    $recorded
}

# Adds a launch's repeats to $Into: the worst frame of each, in ms, by action.
# An action done several times in one repeat is a row per time.
function Add-Repeats($Into, $Recorded) {
    $times = @{}
    foreach ($run in $Recorded.runs) { $times["$($run.name)#$($run.repeat)"]++ }
    $several = @{}
    foreach ($run in $Recorded.runs) {
        if ($times["$($run.name)#$($run.repeat)"] -gt 1) { $several[$run.name] = $true }
    }
    $seen = @{}
    foreach ($run in $Recorded.runs) {
        if ($run.ui.Count -eq 0) { continue }
        $name = $run.name -replace '^baseline after', 'baseline'
        $place = ++$seen["$($run.name)#$($run.repeat)"]
        if ($several[$run.name]) { $name += " ($place)" }
        if (-not $Into.Contains($name)) { $Into[$name] = [Collections.Generic.List[double]]::new() }
        $Into[$name].Add(($run.ui | Measure-Object -Maximum).Maximum / 1000)
    }
}

function Get-Median($Values) {
    $sorted = @($Values | Sort-Object)
    $half = [math]::Floor($sorted.Count / 2)
    $sorted.Count % 2 ? $sorted[$half] : ($sorted[$half - 1] + $sorted[$half]) / 2
}

function Format-Ms($Value) { $Value.ToString('0.0', [cultureinfo]::InvariantCulture) }

$allCores = [Environment]::ProcessorCount -ge 63 ? [long]::MaxValue : ([long]1 -shl [Environment]::ProcessorCount) - 1
$failures = 0
# What the control may take in a launch, in ms: twice that of a quiet PC.
$controlLimit = 3
$mutex = [Threading.Mutex]::new($false, 'Global\tracker-frame-times')
$held = $false
try {
    try {
        $held = $mutex.WaitOne(0)
        if (-not $held) {
            Write-Host 'Another measurement is running, waiting for it to finish.'
            $held = $mutex.WaitOne()
        }
    }
    # The one before was killed: its turn is over all the same.
    catch [Threading.AbandonedMutexException] { $held = $true }

    New-Item -ItemType Directory -Force $out | Out-Null
    Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction Ignore
    New-Item -ItemType Directory -Force $data | Out-Null

    # Copies hold an app each: they must not reach the tree they are made from.
    Build-Copy 'new' (Get-WorkingTree)

    if ($Trace) {
        $recorded = Invoke-Launch 'new' 'trace' @{ areas = $Areas; trace = $Trace; runs = 1 } '--no-dds'
        $file = Join-Path $out 'trace.json'
        $recorded.traces | ConvertTo-Json -Depth 8 | Set-Content $file
        if (-not $recorded.traces) { Write-Warning 'nothing matched -Trace' }
        foreach ($action in $recorded.traces) {
            Write-Host "`n$($action.name)"
            $frame = $action.frames | Select-Object -First 1
            if (-not $frame) { continue }
            # Tracing itself costs time: read the shares, not the total.
            Write-Host "  heaviest frame, traced: $(Format-Ms ($frame.us / 1000)) ms"
            Write-Host "  by phase: $(($frame.phases.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)us" }) -join ', ')"
            Write-Host '  most time by itself:'
            $frame.self | Select-Object -First 15 | ForEach-Object { Write-Host "    $_" }
        }
        Write-Host "`nThe three heaviest frames of each: $file"
        exit ($failures ? 1 : 0)
    }

    $baseCommit = Invoke-Git rev-parse "$Base^{commit}"
    Build-Copy 'base' $baseCommit

    $areasToRun = $Areas ? @(@('baseline') + $Areas + 'baseline after') : @()
    $config = @{ areas = $areasToRun; runs = $Runs }
    $new = [ordered]@{}
    $old = [ordered]@{}
    for ($round = 1; $round -le $Rounds; $round++) {
        # Each build goes first every other round.
        foreach ($name in ($round % 2 ? @('base', 'new') : @('new', 'base'))) {
            $into = $name -eq 'new' ? $new : $old
            $recorded = Invoke-Launch $name "$name-$round" $config
            # Better one launch lost than an hour of numbers that mean nothing.
            $launch = [ordered]@{}
            Add-Repeats $launch $recorded
            $worst = @($launch.Keys | Where-Object { $_ -like 'baseline |*' } | ForEach-Object { $launch[$_] })
            if ($worst.Count -and (Get-Median $worst) -gt $controlLimit) {
                Write-Host "Stopped after ${name}-${round}: its control took $(Format-Ms (Get-Median $worst)) ms, over $controlLimit. The PC was busy, the emulator was on slow cores, or something shows or records its screen (T3 Code's Device panel does). Close that, or measure on another emulator with -Device."
                exit 1
            }
            Add-Repeats $into $recorded
        }
    }

    $rows = foreach ($name in @($new.Keys) + @($old.Keys | Where-Object { -not $new.Contains($_) })) {
        $after = $new[$name]
        $before = $old[$name]
        $change = 'Same'
        if (-not $before) { $change = 'New' }
        elseif (-not $after) { $change = 'Gone' }
        elseif ($after.Count -lt 3 -or $before.Count -lt 3) { $change = 'Too few runs' }
        else {
            $a = $after | Measure-Object -Minimum -Maximum
            $b = $before | Measure-Object -Minimum -Maximum
            $moved = (Get-Median $after) - (Get-Median $before)
            # No repeat of one build within the other's, and more than 1 ms.
            if ($a.Minimum -gt $b.Maximum -and $moved -gt 1) { $change = 'Slower' }
            elseif ($a.Maximum -lt $b.Minimum -and $moved -lt -1) { $change = 'Faster' }
        }
        [pscustomobject]@{
            Name    = $name
            Before  = $before ? (Get-Median $before) : $null
            After   = $after ? (Get-Median $after) : $null
            Highest = $after ? ($after | Measure-Object -Maximum).Maximum : $null
            Over    = $after ? "$(@($after | Where-Object { $_ -gt $Target }).Count) of $($after.Count)" : '-'
            Change  = $change
        }
    }
    $control = $rows | Where-Object Name -Like 'baseline |*'
    $rows = @($rows | Where-Object Name -NotLike 'baseline |*' | Sort-Object After -Descending)
    $ms = { param($value) $null -eq $value ? '-' : (Format-Ms $value) }
    $lines = $rows | ForEach-Object {
        $area, $what = $_.Name -split ' \| ', 2
        "| $area | $($what -replace '\|', '/') | $(& $ms $_.Before) | $(& $ms $_.After) | $(& $ms $_.Highest) | $($_.Over) | $($_.Change) |"
    }
    $over = @($rows | Where-Object { $_.After -gt $Target })
    $controlLine = "Control: $(& $ms $control.Before) ms before, $(& $ms $control.After) after, at most $(& $ms $control.Highest)."
    $table = Join-Path $out 'table.md'
    @(
        "Worst UI frame in milliseconds, $Rounds launches of each build, $Runs repeats in each. Before is ``$($baseCommit.Substring(0, 7))``. $controlLine"
        ''
        "| Area | Page or animation | Before, typical | After, typical | After, highest | Repeats over $Target ms | Change |"
        '|---|---|---|---|---|---|---|'
        $lines
    ) | Set-Content $table

    foreach ($change in 'Slower', 'Faster') {
        $of = @($rows | Where-Object Change -EQ $change)
        Write-Host "`n$change than ${Base}: $($of.Count)"
        $of | ForEach-Object { Write-Host "  $(& $ms $_.Before) to $(& $ms $_.After)  $($_.Name)" }
    }
    Write-Host "`nOver $Target ms in a typical repeat: $($over.Count) of $($rows.Count)"
    $over | ForEach-Object { Write-Host "  $(& $ms $_.After)  $($_.Name)" }
    Write-Host "`n$controlLine"
    Write-Host "Table: $table"
    exit ($failures ? 1 : 0)
}
finally {
    if ($held) {
        Set-EmulatorCores $allCores
        adb -s $Device shell rm -f $deviceConfig 2>$null
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
