#Builds the Tracker iOS app and installs it on a plugged-in iPhone from this
#Windows PC. See docs/operations/04_iphone-from-windows.md for the setup, the traps and the fixes.
#Windows only (usbipd and WSL), and for a physical iPhone, not a simulator.
#
#GitHub Actions (ios.yml, a macOS runner) builds an unsigned IPA of the
#current commit; xtool in WSL signs it with the Apple ID it is logged in to
#and installs it over USB. Safe to run again at any point: a finished or
#running build of the same app is reused, whatever commit it was made from.
#
#Usage:
#  pwsh ./install-on-iphone-from-windows.ps1                # asks: loop, or one install
#  pwsh ./install-on-iphone-from-windows.ps1 -Loop          # install every change to the app, until Ctrl+C
#  pwsh ./install-on-iphone-from-windows.ps1 -Loop:$false   # build if needed, sign, install once
#  pwsh ./install-on-iphone-from-windows.ps1 -PrepareOnly   # everything that needs no iPhone
#  pwsh ./install-on-iphone-from-windows.ps1 -Ipa path.ipa  # install this IPA, build nothing
#
#Exit codes: 0 done, 1 failed, 2 a person has to act (the message says what).
#Requires -Version 7
[CmdletBinding()]
param(
    # An unsigned IPA to install instead of building the current commit.
    [string]$Ipa = '',

    # Stop once the IPA is ready and the tools are checked.
    [switch]$PrepareOnly,

    # Look every minute for a commit that changes the app on origin's copy of
    # the current branch and install it, until Ctrl+C. Without any argument the script asks; with
    # no one to ask (input is not a console) it installs once.
    [switch]$Loop,

    # How long to wait for the user to unlock a locked iPhone.
    [int]$UnlockTimeoutSec = 120,

    # The WSL distro that has xtool and the patched usbmuxd.
    [string]$Distro = 'Ubuntu-26.04.1'
)
$ErrorActionPreference = 'Stop'
$bundleId = 'me.raph.tracker'
# What ends up in the iPhone app. A new folder under tracker/ counts until it is
# excluded here: a build too many is better than a change that never arrives.
$appPaths = @('tracker', '.github/workflows/ios.yml') + @(
    'test', 'testing', 'integration_test', 'benchmark', 'docs', '*.md', '.run', '.claude',
    'android', 'macos', 'windows', 'linux' | ForEach-Object { ":(exclude)tracker/$_" })

function Write-Step([string]$Text) { Write-Host "==> $Text" }
function Stop-Script([string]$Text, [int]$Code = 1) {
    # The loop reports it and goes on.
    if ($script:looping) { throw $Text }
    Write-Host "STOPPED: $Text"
    exit $Code
}
# Arguments go to the program as they are: no shell, so no quoting or path
# rewriting.
function Invoke-Wsl { & wsl.exe -d $Distro -u root -e @args 2>&1 | ForEach-Object { "$_" } }

# The last commit up to this one that changed the app: two commits with the same
# answer hold the same app. Empty for a commit this clone does not have.
function Get-AppCommit([string]$Sha) { "$(git log -1 --format=%H $Sha -- @appPaths 2>$null)" }

function Get-CommitIpa([string]$Sha, [string]$App, [string]$Branch) {
    $dir = Join-Path $PSScriptRoot "tracker/build/ios-ipa/$App"
    $cached = Get-ChildItem $dir -Filter *.ipa -ErrorAction Ignore | Select-Object -First 1
    if ($cached) { return $cached.FullName }

    if (git status --porcelain --untracked-files=no -- tracker) {
        Write-Warning 'Uncommitted changes under tracker/ are NOT in this build: it is made from the pushed commit.'
    }
    $runs = gh run list --workflow ios.yml -L 30 --json databaseId,status,conclusion,headSha
    if ($LASTEXITCODE) { Stop-Script 'gh cannot read the runs. Check `gh auth status`: the account that owns the repository must be active.' }
    $runs = @($runs | ConvertFrom-Json | Where-Object { (Get-AppCommit $_.headSha) -eq $App })

    foreach ($run in $runs | Where-Object conclusion -EQ 'success') {
        if (Save-RunIpa $run.databaseId $dir) { return (Get-ChildItem $dir -Filter *.ipa)[0].FullName }
    }

    $running = $runs | Where-Object status -NE 'completed' | Select-Object -First 1
    $id = $running.databaseId
    $builtSha = $running.headSha
    if (-not $id) {
        $builtSha = $Sha
        if (-not $Branch) { Stop-Script 'Detached HEAD: check out a branch, the workflow runs on one.' }
        $remote = ((git ls-remote origin "refs/heads/$branch") -split '\s')[0]
        if ($remote -ne $sha) { Stop-Script "origin/$branch is not at HEAD ($sha). Push or pull first: GitHub builds the pushed branch." 2 }
        $started = gh workflow run ios.yml --ref $branch
        if ($LASTEXITCODE) { Stop-Script 'gh could not start ios.yml.' }
        $id = [regex]::Match("$started", 'runs/(\d+)').Groups[1].Value
        for ($i = 0; -not $id -and $i -lt 12; $i++) {
            Start-Sleep 5
            $id = gh run list --workflow ios.yml --commit $sha -L 1 --json databaseId -q '.[0].databaseId'
        }
        if (-not $id) { Stop-Script 'The build was started but its run did not show up. Run this again.' }
    }
    Write-Step "Waiting for build $id$(Get-LastBuildTime)"
    gh run watch $id --exit-status --interval 30 | Out-Null
    if ($LASTEXITCODE) {
        # A lost connection also ends the watch: only a build that is over and
        # failed is not worth trying again. An older commit's may be: a
        # failing test fails the build, and this commit can have fixed it.
        $conclusion = gh run view $id --json conclusion -q .conclusion
        if ($conclusion -and $conclusion -ne 'success') {
            $script:settledSha = $builtSha
            $script:failedRun = $id
        }
        Stop-Script "The build did not succeed. Read it with: gh run view $id --log-failed"
    }
    if (-not (Save-RunIpa $id $dir)) { Stop-Script "Build $id has no tracker-ios artifact to download." }
    return (Get-ChildItem $dir -Filter *.ipa)[0].FullName
}

# How long the last successful iOS build took, on any branch. Empty when there
# is none or gh cannot tell: not knowing must not stop the install.
function Get-LastBuildTime {
    $last = gh run list --workflow ios.yml --status success -L 1 --json startedAt,updatedAt | ConvertFrom-Json
    if (-not $last) { return '' }
    $took = $last[0].updatedAt - $last[0].startedAt
    return " (the last one took $([math]::Floor($took.TotalMinutes)) min $($took.Seconds) s)"
}

# Downloads beside the final folder and moves it in place, so a download cut
# short never passes for a finished one.
function Save-RunIpa($Id, [string]$Dir) {
    Write-Step "Downloading the IPA of build $Id"
    Remove-Item "$Dir.part", $Dir -Recurse -Force -ErrorAction Ignore
    gh run download $Id -n tracker-ios -D "$Dir.part" | Out-Null
    if ($LASTEXITCODE -or -not (Test-Path "$Dir.part/*.ipa")) { return $false }
    Move-Item "$Dir.part" $Dir
    return $true
}

function Get-Iphone {
    (usbipd state | ConvertFrom-Json).Devices |
        Where-Object { $_.BusId -and $_.InstanceId -match 'VID_05AC&PID_12[9A]' } |
        Select-Object -First 1
}

if ($PSBoundParameters.Count -eq 0 -and -not [Console]::IsInputRedirected) {
    $Loop = (Read-Host 'Loop mode: check every minute for a change to the app and install it, until you exit? [y/N]') -match '^\s*y'
}
if ($Loop -and ($Ipa -or $PrepareOnly)) { Stop-Script '-Loop does not go with -Ipa or -PrepareOnly.' }

# Two at once would fight over the download, the USB connection and the install.
$mutex = [Threading.Mutex]::new($false, 'Global\install-on-iphone-from-windows-tracker')
try { $alone = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $alone = $true }
if (-not $alone) { Stop-Script 'Another install-on-iphone-from-windows.ps1 is running. Wait for it to finish, or stop it if it runs in a loop.' }

# PasswordProtected is the lock itself, not whether a passcode is set: true
# while the iPhone is locked, false once it is unlocked.
function Test-Locked { "$(Invoke-Wsl timeout 10 ideviceinfo -k PasswordProtected)".Trim() -eq 'true' }

# iOS installs an app on a locked iPhone but does not open one: the request
# hangs.
function Wait-Unlocked {
    if (-not (Test-Locked)) { return }
    Write-Step "LOCKED: Tracker is installed. Unlock the iPhone to open it (waiting up to $UnlockTimeoutSec s)"
    $deadline = (Get-Date).AddSeconds($UnlockTimeoutSec)
    while (Test-Locked) {
        if ((Get-Date) -gt $deadline) { Stop-Locked }
        Start-Sleep 2
    }
    Write-Step 'Unlocked, going on'
}
function Stop-Locked {
    Stop-Script 'Tracker is installed, but the iPhone is locked, so it could not be opened. The user unlocks it and taps Tracker; nothing has to run again.' 2
}

# What the loop knows: the app (its Get-AppCommit) whose IPA is ready, the one
# on the iPhone, and the last commit that needs nothing more, because its app is
# installed or its build failed.
$readyApp = ''
$installedApp = ''
$settledSha = ''
# The failed build behind settledSha, if that is why it needs nothing more: a
# rerun of it (same run, same commit) makes the commit worth trying again.
$failedRun = ''
$looping = $false
$keepAlive = $null

function Install-Tracker([string]$Sha, [string]$Branch) {
    Write-Step 'Checking the tools'
    foreach ($tool in 'git', 'gh', 'wsl', 'usbipd') {
        if (-not (Get-Command $tool -ErrorAction Ignore)) { Stop-Script "$tool is not installed (docs/operations/04_iphone-from-windows.md, One-time setup)." }
    }
    # WSL stops a few seconds after its last command and takes the iPhone's
    # USB connection with it: this holds it up for an hour.
    $previous = $script:keepAlive
    $script:keepAlive = Start-Process wsl.exe -ArgumentList '-d', $Distro, '-u', 'root', '-e', 'sleep', '3600' -WindowStyle Hidden -PassThru
    if ($previous) { $previous | Stop-Process -ErrorAction Ignore }
    $auth = Invoke-Wsl xtool auth status
    if ("$auth" -notmatch 'Logged in') { Stop-Script "xtool is not logged in to an Apple ID in $Distro. The user has to run: wsl -d $Distro -u root xtool auth login" 2 }
    if ("$(Invoke-Wsl systemctl cat usbmuxd)" -notmatch '(?m)ExecStart=\S*/src/usbmuxd/src/usbmuxd') {
        Stop-Script 'The patched usbmuxd is not set up: installing would hang (docs/operations/04_iphone-from-windows.md, One-time setup).'
    }

    $app = Get-AppCommit $Sha
    if ($Ipa) { $Ipa = (Resolve-Path $Ipa).Path }
    elseif (-not $app) { Stop-Script "git cannot tell which commit last changed the app, up to $Sha." }
    else {
        Write-Step "The app was last changed by $(git log -1 --format='%h %s' $app)"
        $Ipa = Get-CommitIpa $Sha $app $Branch
    }
    $zip = [IO.Compression.ZipFile]::OpenRead($Ipa)
    try { $entries = $zip.Entries.FullName } finally { $zip.Dispose() }
    foreach ($file in 'Runner', 'Info.plist', 'Frameworks/App.framework/App', 'Frameworks/Flutter.framework/Flutter') {
        if ("Payload/Runner.app/$file" -notin $entries) { Stop-Script "$Ipa is not a complete app: $file is missing." }
    }
    Write-Step "IPA ready: $Ipa"
    $script:readyApp = $app
    if ($PrepareOnly) { return }

    $phone = Get-Iphone
    if (-not $phone) { Stop-Script 'No iPhone on USB. Plug it in, unlock it, then run this again.' 2 }
    if (-not $phone.IsForced) {
        Stop-Script ("Windows still owns the iPhone. The user accepts one admin prompt, then unplugs, replugs and unlocks it:`n" +
            "  Start-Process usbipd -ArgumentList 'bind','--busid','$($phone.BusId)','--force' -Verb RunAs -Wait") 2
    }
    if (-not $phone.ClientIPAddress) {
        Write-Step "Attaching the iPhone ($($phone.BusId)) to WSL"
        usbipd attach --wsl --busid $phone.BusId
        if ($LASTEXITCODE) { Stop-Script 'usbipd could not attach the iPhone. Unplug it, plug it back in, unlock it, then run this again.' 2 }
    }

    Write-Step 'Waiting for the iPhone to answer'
    $version = ''
    for ($i = 1; $i -le 20; $i++) {
        $version = "$(Invoke-Wsl timeout 10 ideviceinfo -k ProductVersion)".Trim()
        if ($version -match '^\d+(\.\d+)*$') { break }
        # A broken mux (error -8) only heals with a restart.
        if ($i -eq 8) { Invoke-Wsl systemctl restart usbmuxd | Out-Null }
        Start-Sleep 3
    }
    if ($version -notmatch '^\d+(\.\d+)*$') {
        Stop-Script "The iPhone does not answer: $version`nUnlock it and accept Trust This Computer, then run this again." 2
    }

    Write-Step "Signing and installing on iOS $version"
    $inWsl = "$(Invoke-Wsl wslpath -a ($Ipa -replace '\\', '/'))".Trim()
    for ($try = 1; $try -le 4; $try++) {
        & wsl.exe -d $Distro -u root -e timeout 900 xtool install --usb $inWsl 2>&1 | Tee-Object -Variable output
        $code = $LASTEXITCODE
        # Apple takes a moment to know an iPhone xtool has just registered,
        # which it has to do again once a free account's week is over.
        if ("$output" -notmatch 'no current IOS devices on this team') { break }
        Write-Step 'Apple does not know the iPhone yet, trying again in 20 seconds'
        Start-Sleep 20
    }
    if ($code -eq 124) { Stop-Script 'xtool hung for 15 minutes (docs/operations/04_iphone-from-windows.md, Failures).' }
    if ("$output" -match 'maximum number of installed apps') {
        Stop-Script 'The iPhone already has the 3 apps a free Apple ID allows (listed above). Ask the user which one to remove: removing an app deletes its data (docs/operations/04_iphone-from-windows.md, Failures).' 2
    }
    if ($code -or "$output" -notmatch 'Successfully installed') { Stop-Script "xtool install failed (exit $code), see its output above." }

    # xtool prefixes the bundle id with its team's.
    $phoneTool = 'env', 'USBMUXD_SOCKET_ADDRESS=/var/run/usbmuxd', '/root/.local/bin/pymobiledevice3'
    $apps = Invoke-Wsl @phoneTool apps list -t User
    $installed = [regex]::Match("$apps", "XTL-\w+\.$([regex]::Escape($bundleId))").Value
    if (-not $installed) { Stop-Script 'xtool reports success, but the app is not in the list of installed apps.' }
    Write-Step "Installed: $installed"
    $script:installedApp = $app
    $script:settledSha = $Sha
    $script:failedRun = ''

    Wait-Unlocked
    Write-Step 'Opening it'
    Invoke-Wsl timeout 120 @phoneTool mounter auto-mount | Out-Null
    $launch = Invoke-Wsl timeout 90 @phoneTool developer dvt launch $installed
    if ($LASTEXITCODE) {
        Write-Verbose ($launch -join "`n")
        if (Test-Locked) { Stop-Locked }
        Stop-Script ("Tracker is installed but iOS refused to open it. The user has to trust the developer: Settings > General >`n" +
            'VPN & Device Management > the Apple ID under Developer App > Trust. Then open Tracker or run this again.') 2
    }
    Write-Step 'DONE: Tracker is installed and open.'
}

# Installs the newest pushed app, then each change to it. The checkout is left
# alone: only origin's copy of the branch counts.
function Watch-Branch([string]$Branch) {
    $script:looping = $true
    $waiting = "Checking origin/$Branch every minute for a change to the app (Ctrl+C to stop)"
    Write-Step $waiting
    for (; ; Start-Sleep 60) {
        git fetch --quiet origin $Branch
        if ($LASTEXITCODE) {
            Write-Warning "Could not fetch origin/$Branch, trying again in a minute."
            continue
        }
        $sha = (git rev-parse "refs/remotes/origin/$Branch").Trim()
        if ($sha -eq $script:settledSha) {
            if (-not $script:failedRun) { continue }
            $run = gh run view $script:failedRun --json status,conclusion 2>$null | ConvertFrom-Json
            if (-not $run -or ($run.status -eq 'completed' -and $run.conclusion -ne 'success')) { continue }
            Write-Step "Build $($script:failedRun) runs again"
            $script:settledSha = ''
            $script:failedRun = ''
        }
        $app = Get-AppCommit $sha
        # Its IPA waits for the iPhone to be plugged in.
        if ($app -and $app -eq $script:readyApp -and $app -ne $script:installedApp -and -not (Get-Iphone)) { continue }
        if ($app -and $app -eq $script:installedApp) {
            Write-Step "$($sha.Substring(0, 7)) does not change the app, skipping it"
            $script:settledSha = $sha
            continue
        }
        Write-Step "$(Get-Date -Format 'HH:mm') Commit $(git log -1 --format='%h %s' $sha)"
        try { Install-Tracker $sha $Branch }
        catch {
            Write-Host "STOPPED: $_"
            if ($sha -ne $script:settledSha) { Write-Step 'The loop tries again by itself' }
            elseif ($script:failedRun) { Write-Step "The loop goes on when build $($script:failedRun) is run again or a new commit is pushed" }
        }
        Write-Step $waiting
    }
}

Push-Location $PSScriptRoot
try {
    $branch = "$(git branch --show-current)"
    if (-not $Loop) {
        Install-Tracker (git rev-parse HEAD).Trim() $branch
        exit 0
    }
    if (-not $branch) { Stop-Script 'Detached HEAD: check out the branch to watch.' }
    Watch-Branch $branch
}
finally {
    Pop-Location
    $mutex.ReleaseMutex()
}
