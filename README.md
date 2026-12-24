<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="Lock Guard icon: a Jolly Roger over crossed keys">

# Lock Guard

**Tells you if someone touched your Mac while the screen was locked.**

A tiny menu bar app that keeps watch only while you're away. When you unlock, a ship's bell rings,<br>
a gruff voice growls *"Arrr! Scallywag aboard!"*, and you get a report of what happened.

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-23A08C?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/alex-quiterio/lock-guard/releases/latest/download/Lock-Guard.zip)
&nbsp;
[![Website](https://img.shields.io/badge/Website-0E4744?style=for-the-badge&logo=safari&logoColor=white)](https://alex-quiterio.github.io/lock-guard/)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![Universal](https://img.shields.io/badge/Apple_silicon_%26_Intel-universal-555)
![No network](https://img.shields.io/badge/network-none-23A08C)

</div>

---

> 🏴‍☠️ **Lock Guard**<br>
> Arrr, a scallywag laid hands on yer Mac! While ye were away 14:02:10–14:40:31: fingers on yer keys at 14:15:02–14:15:20; 2 wrong passwords tried (14:15:08, 14:15:14); a stranger's finger on yer Touch ID 1 time (14:14:51); plugged into yer ports: SanDisk Ultra (14:16:02)

Only the alerts talk like pirates. The log and the log window stay plain.

## 👀 What it watches

| | While locked | How |
|---|---|---|
| ⌨️ | **Keys and trackpad** | macOS keeps an idle counter (`HIDIdleTime`) that resets on any input, even at the lock screen. Lock Guard reads it every second while locked. It can't tell keyboard from mouse. |
| 🔑 | **Wrong passwords** | The lock screen logs `authFailWithMessage… INCORRECT password` for each wrong attempt. On unlock, Lock Guard reads those lines from the system log for the locked window. |
| 👆 | **Failed Touch ID** | An unrecognised finger logs `APEventTouchIDNoMatch`, followed in the same millisecond by that same `INCORRECT password` line. It counts as a failed Touch ID, not a wrong password. |
| 🔌 | **Things plugged in** | New USB (`IOUSBHostDevice`) and Thunderbolt (`IOThunderboltSwitch`) devices, by name. Devices arriving within 3 seconds of each other (a dock, a hub) are one plug-in. Devices already there when you lock don't count. |

### …and what it lets slide

```
🔒 lock ── 5 s ──┬──────────── on watch ────────────┬── 30 s ── 🔓 unlock
   you, walking off                                    probably you, back
```

- **The first 5 seconds** after the lock: that's you walking away.
- **The last 30 seconds** before the unlock: that's probably you. Those events still show in the log, marked `owner`.
- **Brief bumps**: input lasting under 3 seconds (a brushed trackpad, the lid opening or closing). It shows in the log, marked `brief`, but doesn't raise an alert by itself. Wrong passwords, failed Touch ID and new devices always do.
- **A lock with nothing to report** still gets a quiet notification ("No activity, all calm", no sound).

## 🧭 Use

A Jolly Roger flag in the menu bar. Click it:

| Flag | Meaning |
|---|---|
| Solid | **Guard while locked** is on |
| Outlined | Guard is off |
| **Red** | Something happened while locked. Clears when you open the menu. |

- **Guard while locked**: the on/off toggle.
- **Notifications**: banners and the "Arrr!" after each unlock (on by default). Turn it off to keep watch silently: reports still go to the log and the flag still turns red.
- **Only when someone touched it**: skip the quiet "all calm" banner and notify only on an alert (off by default).
- The last report, and **Show log…**: a window with every lock, the quiet ones too.
  - **Insights**: unlocks per day, your typical break, alerts, wrong passwords and the longest lock, with charts of unlocks per day, the hours you step away and how long you're away. Pick 7 days, 30 days or all.
  - **Days**: each day's numbers and its events, newest first. Tick "Only warnings and alerts" to hide the quiet ones.
  - Dark, Light or System in the toolbar (dark by default).
- **Open at login**: start the app when you log in.
- The flag starts just left of the battery. ⌘-drag it to move it; it remembers where.

## 📦 Install

1. **[Download Lock-Guard.zip](https://github.com/alex-quiterio/lock-guard/releases/latest/download/Lock-Guard.zip)**, unzip it, and drag **Lock Guard** into **Applications**.
2. **Allow it to open.** Lock Guard isn't notarized by Apple, so the first launch is blocked.
   Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. Or run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Lock Guard.app"
   ```
3. **Allow notifications** when macOS asks, to get banners with the Jolly Roger icon.
4. Click the flag, check **Guard while locked** is on, and tick **Open at login**.

### Build from source

Needs only the Xcode Command Line Tools.

```sh
git clone https://github.com/alex-quiterio/lock-guard.git
cd lock-guard
./scripts/install.sh     # builds, copies to ~/Applications, launches
./scripts/uninstall.sh   # quits, removes the app and the login item (the log stays)
```

## 📜 The log

Reports go to `~/Library/Logs/lock-guard.log`, newest first (`head -40 ~/Library/Logs/lock-guard.log` shows the latest). Each day has a heading and a summary line; each event is one row with its time, level and `key=value` fields:

```
── 2026-11-30 Monday ───────────────────────────────────────────────────────
   summary  unlocks=12  locked=19h02m  longest=16h27m  bad-pw=0  touch-id=1  devices=1  alerts=5

16:04:09  ALERT  unlock       locked=1h13m  inputs=2  bad-pw=0  touch-id=1  devices=1  verdict=TOUCHED
                 ├ input      15:16:20–15:16:26  unknown
                 ├ touch-id   15:16:24           unknown
                 ├ device     15:17:02           unknown  SanDisk Ultra
                 └ input      16:04:05           owner
14:51:00  INFO   lock
```

Levels: `INFO`, `WARN` (only your own wrong passwords, Touch ID misses or devices), `ALERT` (someone else touched it). The summary counts only the unlocks of that day. If a banner isn't shown, the log says why: `notify.fallback`, `notify.hidden`, or `notify.skipped` when Notifications is off or the unlock was calm and only alerts are wanted.

## 🔒 Privacy

Nothing leaves your Mac. Lock Guard has no network code and no accounts; everything it learns stays in that one log file.

## ⚠️ Limits

- Someone who knows your password can unlock it. Lock Guard sees the input, but if they unlock it themselves, the burst before the unlock looks like you.
- If the Mac sleeps (lid closed), nothing is polled until it wakes. Opening the lid counts as input, but as a brief bump.
- Someone who only taps a key or nudges the trackpad for a second or two is logged as `brief`, with no alert.
- A dock plugged in more than 30 seconds before you unlock reads as someone else's device.
- It tells you afterwards. It doesn't stop anyone.

## 🛠 Develop

```sh
swift build
./scripts/bundle.sh              # build/Lock Guard.app (UNIVERSAL=1 for arm64 + x86_64)
./scripts/check.sh               # self-test: idle counter, wrong passwords, failed Touch ID in the last 10 min
./scripts/check.sh 1 --notify    # …and send a sample alert
./scripts/check.sh 1 --devices 30  # print what gets plugged in during the next 30 s
./scripts/release.sh             # universal build, zip, and GitHub release
```

| Path | What lives there |
|---|---|
| `Sources/LockGuard/Guard.swift` | The guard. Listens for `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked`; posts the alerts. |
| `Sources/LockGuard/LogWindow.swift`, `LogModel.swift` | The log window (SwiftUI and Swift Charts). Reads the log file back and reloads on every write. |
| `Sources/LockGuard/MenuIcon.swift` | The menu bar flag, drawn in code. |
| `Sources/LockGuard/main.swift` | The menu bar app (AppKit). "Open at login" writes `~/Library/LaunchAgents/com.alex-quiterio.lock-guard.login.plist`. |
| `Support/` | What goes into the app bundle: `Info.plist`, the icon, `arrr.wav`, and `notify.applescript` (the fallback when notifications aren't allowed: the banner shows as Script Editor and the sound plays through `afplay`). |
| `scripts/` | Build, install, uninstall, check and release scripts, and the icon and sound generators. |
| `docs/` | The website, served by GitHub Pages. |

Notes:

- View state uses `ObservableObject` rather than `@State`, whose macro plugin ships only with Xcode, so the Command Line Tools build it.
- `"Lock Guard" --snapshot <dir>` saves PNGs of the log window, for checking the layout. They show your real log, so keep them out of the repo.
- Regenerate the sound: `swift scripts/make-sound.swift Support/arrr.wav` (two synthesized ship's-bell strikes, then macOS's "Ralph" voice).
- Regenerate the icon: `swift scripts/make-icon.swift /tmp/AppIcon.iconset && iconutil -c icns /tmp/AppIcon.iconset -o Support/AppIcon.icns`.
- With "Allow accessories to connect" set to ask (System Settings → Privacy & Security), macOS may keep a new accessory off the bus until you unlock, so it isn't seen while locked.

### Shipping a release

1. Bump `CFBundleShortVersionString` in `Support/Info.plist`.
2. Run `./scripts/release.sh`. It tags `v<version>` and uploads `Lock-Guard.zip`.
3. The download buttons point at `releases/latest/download/Lock-Guard.zip`, so they pick up the new build on their own.
