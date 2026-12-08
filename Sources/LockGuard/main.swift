// The menu bar app: a shield icon with an on/off toggle, the last report, the log and "Open at login".
import AppKit
import UserNotifications

let enabledKey = "enabled"
let notificationsKey = "notifications"
let alertsOnlyKey = "alertsOnly"
let statusItemName = "lock-guard"
let loginAgentLabel = "com.alex-quiterio.lock-guard.login"
let loginAgentPlist = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/LaunchAgents/\(loginAgentLabel).plist")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var lockGuard: LockGuard!
    private var lastReport: Summary?
    private var hasAlert = false

    private var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    // Off: reports are still logged and the flag still turns red, but no banner and no sound.
    private var notificationsOn: Bool {
        get { UserDefaults.standard.object(forKey: notificationsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: notificationsKey) }
    }

    // On: a calm unlock gets no banner; only the pirate alert is posted.
    private var alertsOnly: Bool {
        get { UserDefaults.standard.bool(forKey: alertsOnlyKey) }
        set { UserDefaults.standard.set(newValue, forKey: alertsOnlyKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        if notificationsOn { Report.askToNotify() }
        placeNextToBattery()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = statusItemName
        statusItem.isVisible = true
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        lockGuard = LockGuard(isEnabled: { [unowned self] in isEnabled }, onReport: { [unowned self] in report($0) })
        lockGuard.start()
        Report.write(.info, "app.start", [("guard", isEnabled ? "on" : "off")])
        refreshIcon()
        if CommandLine.arguments.contains("--show-log") { LogWindow.show() }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            LogWindow.snapshot(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        }
    }

    // Show the banner even when the log window is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    // A new icon lands furthest left, which a full menu bar hides behind the notch. Start next to the battery
    // (positions count points from the right edge); a Cmd-drag afterwards overwrites this and is kept.
    private func placeNextToBattery() {
        let key = "NSStatusItem Preferred Position \(statusItemName)"
        guard UserDefaults.standard.object(forKey: key) == nil else { return }

        let battery = UserDefaults(suiteName: "com.apple.controlcenter")?
            .object(forKey: "NSStatusItem Preferred Position Battery") as? Double ?? 400
        UserDefaults.standard.set(battery + 16, forKey: key)
    }

    private func report(_ summary: Summary) {
        lastReport = summary
        if summary.isSuspicious {
            hasAlert = true
            refreshIcon()
        }

        guard notificationsOn else {
            Report.write(.info, "notify.skipped", [("reason", "notifications-off")])
            return
        }
        guard summary.isSuspicious || !alertsOnly else {
            Report.write(.info, "notify.skipped", [("reason", "calm")])
            return
        }

        Report.notify(title: summary.noticeTitle, body: summary.noticeBody, loud: summary.isSuspicious)
    }

    private func refreshIcon() {
        statusItem.button?.image = MenuIcon.image(hasAlert ? .alert : isEnabled ? .on : .off)
        statusItem.button?.appearsDisabled = !isEnabled && !hasAlert
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = NSMenuItem(title: "Guard while locked", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.state = isEnabled ? .on : .off
        menu.addItem(toggle)
        let notifications = NSMenuItem(title: "Notifications", action: #selector(toggleNotifications), keyEquivalent: "")
        notifications.state = notificationsOn ? .on : .off
        menu.addItem(notifications)
        let only = NSMenuItem(title: "Only when someone touched it", action: notificationsOn ? #selector(toggleAlertsOnly) : nil, keyEquivalent: "")
        only.state = alertsOnly ? .on : .off
        only.indentationLevel = 1
        menu.addItem(only)
        menu.addItem(.separator())
        let last = NSMenuItem(title: lastReport?.headline ?? "No report since the app started", action: nil, keyEquivalent: "")
        last.isEnabled = false
        menu.addItem(last)
        menu.addItem(NSMenuItem(title: "Show log…", action: #selector(showLog), keyEquivalent: "l"))
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = FileManager.default.fileExists(atPath: loginAgentPlist.path) ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "Quit Lock Guard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.items.forEach { if $0.action != nil && $0.target == nil && $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard hasAlert else { return }

        hasAlert = false
        refreshIcon()
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
        Report.write(.info, "guard", [("state", isEnabled ? "on" : "off")])
        refreshIcon()
    }

    @objc private func toggleNotifications() {
        notificationsOn.toggle()
        Report.write(.info, "notifications", [("state", notificationsOn ? "on" : "off")])
        if notificationsOn { Report.askToNotify() }
    }

    @objc private func toggleAlertsOnly() {
        alertsOnly.toggle()
        Report.write(.info, "notifications", [("alerts-only", alertsOnly ? "on" : "off")])
    }

    @objc private func showLog() {
        if !FileManager.default.fileExists(atPath: logFile.path) { Report.write(.info, "log.created") }

        LogWindow.show()
    }

    // A plain launchd plist that runs `open` on this app at login; removing it turns that off.
    @objc private func toggleLogin() {
        if FileManager.default.fileExists(atPath: loginAgentPlist.path) {
            try? FileManager.default.removeItem(at: loginAgentPlist)
            return
        }

        let plist: [String: Any] = [
            "Label": loginAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
            "RunAtLoad": true,
        ]
        try? FileManager.default.createDirectory(at: loginAgentPlist.deletingLastPathComponent(), withIntermediateDirectories: true)
        (plist as NSDictionary).write(to: loginAgentPlist, atomically: true)
    }
}

// `Lock Guard check [minutes] [--notify] [--devices [seconds]]` reads the idle counter, the recent wrong passwords
// and failed Touch ID, then exits. `--devices` watches the ports for a while and prints what gets plugged in.
// `--notify` also sends a sample alert, built from a made-up report the same way a real one is.
let args = CommandLine.arguments
if args.count > 1 && args[1] == "check" {
    let minutes = Double(args.count > 2 ? args[2] : "10") ?? 10
    print("idle for \(String(format: "%.1f", HID.idleSeconds() ?? -1))s")
    let attempts = Passwords.attempts(from: Date().addingTimeInterval(-minutes * 60), to: Date())
    print("wrong passwords in the last \(Int(minutes)) min: \(attempts.passwords.count)", attempts.passwords.map(Clock.time))
    print("failed Touch ID in the last \(Int(minutes)) min: \(attempts.touchID.count)", attempts.touchID.map(Clock.time))
    if let i = args.firstIndex(of: "--devices") {
        // Prints each device plugged in during the next N seconds, grouped the way a locked report groups them.
        let seconds = Double(i + 1 < args.count ? args[i + 1] : "30") ?? 30
        print("plug something in within \(Int(seconds))s…")
        var plugged: [(at: Date, name: String)] = []
        let devices = Devices()
        devices.start { name in
            print("  \(Clock.time(Date()))  \(name)")
            plugged = Devices.merge(name, at: Date(), into: plugged)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        devices.stop()
        print("devices plugged in: \(plugged.count)", plugged.map { "\(Clock.time($0.at)) \($0.name)" })
    }
    if args.contains("--notify") {
        // Waits for the permission answer (asked once) and for the banner to be handed to macOS.
        let done = DispatchSemaphore(value: 0)
        Report.askToNotify { granted in
            UNUserNotificationCenter.current().getNotificationSettings { s in
                print("notifications: allowed=\(granted) status=\(s.authorizationStatus.rawValue) banners=\(s.alertSetting.rawValue)",
                      "(status 2 = authorized, banners 2 = enabled)")
            }
            // A made-up 30-minute lock with someone typing 10 minutes in, sent exactly as a real alert is.
            let now = Date()
            let sample = Summary(lockedAt: now.addingTimeInterval(-1800), unlockedAt: now,
                                 inputs: [now.addingTimeInterval(-1200), now.addingTimeInterval(-1195)],
                                 failures: [now.addingTimeInterval(-1190), now.addingTimeInterval(-1185)],
                                 touchIDFailures: [now.addingTimeInterval(-1210)],
                                 devices: [(now.addingTimeInterval(-1180), "SanDisk Ultra")])
            Report.notify(title: sample.alertTitle, body: sample.alertBody) { done.signal() }
        }
        _ = done.wait(timeout: .now() + 60)
    }

    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
