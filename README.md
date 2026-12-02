# Lock Guard

Tells you if someone touched your Mac while the screen was locked.

It only watches while the screen is locked. When you unlock, if someone else touched it, a ship's bell rings, a gruff voice growls "Arrr! Scallywag aboard!", and you get a notification like:

> 🏴‍☠️ **Lock Guard**
> Arrr, a scallywag laid hands on yer Mac! While ye were away 14:02:10–14:40:31: fingers on yer keys at 14:15:02–14:15:20; 2 wrong passwords tried (14:15:08, 14:15:14); a stranger's finger on yer Touch ID 1 time (14:14:51); plugged into yer ports: SanDisk Ultra (14:16:02)

The log and the log window stay plain.

## Use

A Jolly Roger flag in the menu bar. Click it:

- **Guard while locked**: the on/off toggle. Solid flag = on, outlined flag = off.
- The last report, and **Show log…**: a window with every lock (also the quiet ones).
  - **Insights**: unlocks per day, your typical break, alerts, wrong passwords and the longest lock, with charts of unlocks per day, the hours you step away and how long you're away. Pick 7 days, 30 days or all.
  - **Days**: each day's numbers and its events, newest first. Tick "Only warnings and alerts" to hide the quiet ones.
  - Dark, Light or System in the toolbar (dark by default).
- **Open at login**: start the app when you log in.
- The flag starts just left of the battery. Cmd-drag it to move it; it remembers where.
- A **red** flag means something happened while it was locked. It clears when you open the menu.

```sh
./guard install     # build, copy to ~/Applications, and open
./guard uninstall   # quit, remove the app and the login item
./guard log         # the latest reports (the log is newest first)
./guard check       # self-test: idle counter, wrong passwords and failed Touch ID in the last 10 min
```

Needs the Xcode command line tools (`swiftc`). On first launch macOS asks whether Lock Guard may send notifications; allow it to get banners with the Jolly Roger icon. `./guard check` with `--notify` (run the app binary: `~/Applications/Lock\ Guard.app/Contents/MacOS/Lock\ Guard check 1 --notify`) sends a test alert.

## What it watches

- **Input:** any key press or mouse/trackpad movement. macOS keeps an idle counter (`HIDIdleTime`) that resets on any input, even at the lock screen. The agent reads it every second while locked. It can't tell keyboard from mouse.
- **Wrong passwords:** the lock screen logs `authFailWithMessage… INCORRECT password` for each wrong attempt. On unlock, the agent reads those lines from the system log for the locked window.
- **Failed Touch ID:** a finger the sensor doesn't recognise logs `APEventTouchIDNoMatch`, followed in the same millisecond by that same `INCORRECT password` line. The agent counts it as a failed Touch ID, not as a wrong password.
- **Devices plugged in:** while locked, the agent watches for new USB (`IOUSBHostDevice`) and Thunderbolt (`IOThunderboltSwitch`) devices, by name. Devices arriving within 3 seconds of each other (a dock, a hub) are one plug-in. Devices already plugged in when you lock don't count. With "Allow accessories to connect" set to ask (System Settings → Privacy & Security), macOS may keep a new accessory off the bus until you unlock, so it isn't seen while locked; `"Lock Guard" check 1 --devices 30` prints what gets plugged in during the next 30 seconds, to try it.

## What it ignores

- Input in the first 5 seconds after the lock (you walking away).
- Input, wrong passwords, failed Touch ID and devices in the last 30 seconds before the unlock: that is probably you. They still show in `./guard log`, marked `owner`.

A lock with nothing else to report still gets a quiet notification ("No activity, all calm", no sound). If a banner can't be shown, the log says why (`notify.fallback` or `notify.hidden`).

## How it works

- `Sources/Guard.swift`: the guard. It listens for the `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` notifications.
- `Sources/LogWindow.swift` and `Sources/LogModel.swift`: the log window (SwiftUI and Swift Charts). It reads the log file back and reloads on every write. View state uses `ObservableObject` rather than `@State`, whose macro plugin ships only with Xcode, so `swiftc` from the command line tools builds it. `"Lock Guard" --snapshot <dir>` saves PNGs of the window, for checking the layout.
- `Sources/MenuIcon.swift`: the menu bar flag, drawn in code.
- `Sources/main.swift`: the menu bar app (AppKit, no Xcode project). "Open at login" writes `~/Library/LaunchAgents/com.alex-quiterio.lock-guard.login.plist`.
- Alerts are posted by the app itself (`UserNotifications`). `Resources/notify.applescript` is the fallback when notifications aren't allowed: the banner then shows as Script Editor, and the sound plays through `afplay`.
- `Resources/arrr.wav`: the alert sound, made by `Resources/make-sound.swift` (`swift Resources/make-sound.swift Resources/arrr.wav`): two synthesized ship's-bell strikes, then macOS's "Ralph" voice.
- `Resources/AppIcon.icns`: the app icon (a Jolly Roger with a skull over crossed keys), drawn by `Resources/make-icon.swift` (`swift Resources/make-icon.swift /tmp/AppIcon.iconset && iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns`).
- `guard`: builds `build/Lock Guard.app` with `swiftc` and installs it.
- Reports go to `~/Library/Logs/lock-guard.log`, newest first. Each day has a heading and a summary line; each event is one row with its time, level and `key=value` fields:

```
── 2026-11-30 Monday ───────────────────────────────────────────────────────
   summary  unlocks=12  locked=19h02m  longest=16h27m  bad-pw=0  touch-id=1  devices=1  alerts=5

16:04:09  ALERT  unlock       locked=1h13m  inputs=2  bad-pw=0  touch-id=1  devices=1  verdict=TOUCHED
                 ├ input      15:16:20           unknown
                 ├ touch-id   15:16:24           unknown
                 ├ device     15:17:02           unknown  SanDisk Ultra
                 └ input      16:04:05           owner
14:51:00  INFO   lock
```

  Levels: `INFO`, `WARN` (only your own wrong passwords, Touch ID misses or devices), `ALERT` (someone else touched it). The summary counts only the unlocks of that day.

## Limits

- Someone who knows your password can unlock it. Lock Guard sees the input, but if they unlock it themselves, the burst before the unlock looks like you.
- If the Mac sleeps (lid closed), nothing is polled until it wakes. Opening the lid counts as input.
- A dock plugged in more than 30 seconds before you unlock reads as someone else's device.
