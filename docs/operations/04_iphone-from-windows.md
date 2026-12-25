# Installing Tracker on an iPhone from Windows

One command, from the repository root:

```sh
pwsh ./install-on-iphone-from-windows.ps1
```

It builds the current commit, signs it, installs it on the iPhone plugged into
this PC and opens it. First proven end to end on 2026-12-15 (iPhone 14 Pro,
iOS 27.2.1, Flutter 3.50.0, xtool 1.24.0).

## Loop mode

Run without arguments, the script first asks whether to loop. `y` (or `-Loop`,
which skips the question) installs the app of the current branch as pushed,
then checks origin every minute and builds and installs each change to it, until
Ctrl+C. Anything else (or `-Loop:$false`) installs once.

- It follows the branch checked out when it started, as it is on origin: no
  pull needed, and unpushed work is not in it.
- A commit that does not change the app is skipped, see
  [Which commits get a build](#which-commits-get-a-build).
- Without an iPhone it still builds, then installs once one is plugged in.
- Other problems are printed and tried again every minute, except a failed
  build: that waits for a new commit (of any kind, since one can fix the tests)
  or for that build to run again (`gh run rerun`), which the loop picks up by itself.
- Each install closes Tracker on the iPhone and opens the new one.

## Which commits get a build

Only one that changes the iPhone app: anything under `tracker/` except tests,
benchmarks, docs and the other platforms' folders, or `ios.yml` (`$appPaths` in
the script). For any other commit the script, looping or not, reuses the IPA or
the GitHub build of an earlier commit with the same app. CI (`dart.yml`) is not
the signal: it ignores `tracker/ios/` and runs for changes to tests alone.

## How it works

Flutter only builds iOS apps on macOS, so nothing is compiled on this PC:

1. **Build**: `.github/workflows/ios.yml` runs on a GitHub macOS runner and
   uploads an unsigned IPA (artifact `tracker-ios`), while the jobs of `dart.yml`
   (analysis, generated code, tests) run beside it on Linux. If any of them or
   the build fails, the rest is cancelled and no IPA is kept. Started by hand like this
   it only uploads the artifact; for a `v*` tag, `release.yml` calls the same
   build, in a run this script does not look at.
2. **Link**: `usbipd` hands the iPhone's USB connection to WSL.
3. **Sign and install**: `xtool` in WSL signs the IPA with a free Apple ID and
   installs it.

Do not port the T3 Code procedure (`t3code-ios-build`), which compiles the app
inside WSL with a hand-written Xcode replacement. It exists because that app
had no macOS build. Only its USB and signing half applies here, and the script
already does it.

## Procedure for an agent

1. The commit must be pushed: GitHub builds the pushed branch, never the
   working tree. The script stops if `origin/<branch>` is not at `HEAD`. Ask
   before pushing.
2. No iPhone yet? Run `pwsh ./install-on-iphone-from-windows.ps1 -PrepareOnly`. It checks the
   tools and gets the IPA, so the rest takes a minute or two later.
3. Ask the user to plug the iPhone in and unlock it. It may lock again later:
   iOS installs on a locked iPhone, and only opening the app needs it unlocked.
   The script then prints `LOCKED`, waits 2 minutes (`-UnlockTimeoutSec`) and
   goes on by itself once it is unlocked.
4. Run `pwsh ./install-on-iphone-from-windows.ps1 '-Loop:$false'` (never the
   loop, it does not end). Allow 20 minutes: a new commit takes about 10
   to build, and one already built is reused. Run one at a time, in the
   background if your tool has a short timeout.
5. Read the exit code:

| Exit | Meaning | Do |
| --- | --- | --- |
| 0 | Installed and opened | Report it |
| 1 | Something failed | Find the message under [Failures](#failures) |
| 2 | A person has to act | Ask the user for exactly what the message says, then run it again |

Running it again is always safe. It picks up where it stopped, and installing
over the same app keeps its data.

### What only the user can do

- Plug in and unlock the iPhone, accept "Trust This Computer".
- First install, or first one after the certificate changes: Settings >
  General > VPN & Device Management > the Apple ID under Developer App > Trust.
- Turn on Developer Mode, once per iPhone: Settings > Privacy & Security.
- Accept the Windows admin prompt of the forced bind (once per iPhone).
- Sign in to xtool with an Apple ID (about once a year).

### Never, without asking

- **Remove an app from the iPhone.** That deletes its data, workouts included.
- Take a screenshot of the iPhone: it is a personal device.
- Change the bundle id: a free Apple ID gets few new ones per week, and a new
  id is a new, empty app.
- Write the Apple ID, the iPhone's UDID or a token in this repository: it is
  public.

## Limits of a free Apple ID

- The app stops opening **7 days** after it was signed. Run the script again;
  the data stays.
- At most **3** such apps on one iPhone, whoever signed them.
- xtool installs it as `XTL-<team>.me.raph.tracker`. iOS sees a Tracker signed
  any other way (Xcode, Sideloadly) as another app, with its own data.

## Failures

| Message | Cause and fix |
| --- | --- |
| `origin/<branch> is not at HEAD` | Push (ask first) or pull. |
| `gh could not start ios.yml` or cannot read the runs | `gh auth status`: the active account must be the owner of the repository. `gh auth switch`. |
| The build did not succeed | `gh run view <id> --log-failed`. A failing test or analysis cancels the build too, so the run can read `cancelled`: the job marked failed is the cause. For a flaky one: `gh run rerun <id>`, then run the script again (not `--failed`: it skips a build that had finished, and its IPA is deleted). |
| No iPhone on USB | Cable or port. Windows must list it: `usbipd list` shows `05ac:12a8`. |
| `Device busy (exported)`, Windows still owns the iPhone | The forced bind in the message, then **unplug and replug**: it only applies to a new connection. |
| The iPhone does not answer, `Mux error (-8)` | Unlock it. Then `wsl -d Ubuntu-26.04.1 -u root systemctl restart usbmuxd`, but never during an install. |
| `There are no current IOS devices on this team matching the provided device IDs` | Apple has not caught up with the registration xtool just made. The script tries again by itself; if it still fails, wait a few minutes. |
| `maximum number of installed apps using a free developer profile` | The message lists the 3 apps. The user picks one to remove, see [below](#removing-an-app). |
| Stuck at `[Connecting] 100%`; `message was too large (65536 bytes` in `journalctl -u usbmuxd` | The stock usbmuxd is running, not the patched one. See [usbmuxd](#usbmuxd). |
| `LOCKED`, the iPhone is locked | Tracker is installed. The user unlocks the iPhone and taps it. By hand: `ideviceinfo -k PasswordProtected` in WSL is `true` while locked, and a launch then hangs instead of failing. |
| iOS refused to open it | The developer is not trusted yet. |
| The iPhone vanishes between two commands | WSL stops seconds after its last command and drops the USB connection. The script holds it up for an hour; by hand, keep `wsl -d Ubuntu-26.04.1 -u root sleep 3600` running. |
| `C:/Program Files/Git/mnt/c/...: No such file` | Git Bash rewrites paths given to `wsl`: `export MSYS_NO_PATHCONV=1`. |

### Removing an app

Only the app the user named. An app signed for development can be copied off
first. In WSL (`wsl -d Ubuntu-26.04.1 -u root`):

```sh
export USBMUXD_SOCKET_ADDRESS=/var/run/usbmuxd PATH=/root/.local/bin:$PATH
pymobiledevice3 apps list -t User                       # the bundle ids
mkdir -p <folder on /mnt/c, outside the repository>
pymobiledevice3 apps pull <bundle id> /Documents <that folder>
pymobiledevice3 apps uninstall <bundle id>
```

Check that the copy holds `default.isar` before removing a Tracker.

## One-time setup

Already done on this PC. Only needed on a new one, or if the script says a
tool is missing.

1. Windows: `gh` (signed in), PowerShell 7, `usbipd-win`, WSL2 with an Ubuntu
   distro that runs systemd. The script expects `Ubuntu-26.04.1`; pass
   `-Distro` for another name.
2. In WSL, as root: `apt-get install -y usbmuxd libimobiledevice-utils`,
   [xtool](https://github.com/xtool-org/xtool) in `/usr/local/bin`, and
   `uv tool install pymobiledevice3`.
3. The user signs xtool in: `wsl -d Ubuntu-26.04.1 -u root xtool auth login`.
4. The patched usbmuxd, next.

### usbmuxd

Stock usbmuxd marks the end of some USB packets with an empty one. `usbipd`
loses those, so small requests work and every install hangs. The patch never
sends a packet that needs one. In WSL, as root, from the repository
(`/mnt/c/...`):

```sh
apt-get install -y git build-essential autoconf automake libtool pkg-config libusb-1.0-0-dev \
  libimobiledevice-dev libplist-dev libimobiledevice-glue-dev libsystemd-dev
PATCH=$PWD/tools/ios/usbmuxd-zlp.patch
mkdir -p /root/t3ios/src && cd /root/t3ios/src
git clone https://github.com/libimobiledevice/usbmuxd.git && cd usbmuxd
git checkout 78a75a31a6c016782a7aeb82cc14b331a7adbc83
git apply "$PATCH"
./autogen.sh --prefix=/usr/local && make -j8
mkdir -p /etc/systemd/system/usbmuxd.service.d
printf '[Service]\nExecStart=\nExecStart=/root/t3ios/src/usbmuxd/src/usbmuxd --user usbmux -f\n' \
  > /etc/systemd/system/usbmuxd.service.d/zlp.conf
systemctl daemon-reload && systemctl restart usbmuxd
```

Use `-f`, not the stock unit's `--systemd`, which this build rejects. The
folder is shared with the T3 Code build on this PC: do not delete it.

## Giving the iPhone back to Windows

While bound, iTunes and Apple Devices do not see the iPhone. As admin:
`usbipd unbind --hardware-id 05ac:12a8`, then replug. The next install needs
the forced bind again.
