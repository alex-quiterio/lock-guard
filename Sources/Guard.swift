// While the screen is locked, records keyboard/mouse input and wrong passwords, and reports them on unlock.
import Foundation
import IOKit
import UserNotifications

let graceAfterLock: TimeInterval = 5      // ignore your own input right after locking
let burstGap: TimeInterval = 10           // input closer than this is one burst
let ownerWindow: TimeInterval = 30        // a burst ending this close to the unlock is probably you
let logFile = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/lock-guard.log")

final class LockGuard {
    private var lockedAt: Date?
    private var lastIdle: TimeInterval = 0
    private var inputs: [Date] = []
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private let isEnabled: () -> Bool
    private let onReport: (Summary) -> Void

    init(isEnabled: @escaping () -> Bool, onReport: @escaping (Summary) -> Void) {
        self.isEnabled = isEnabled
        self.onReport = onReport
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in self.locked() }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in self.unlocked() }
    }

    private func locked() {
        guard isEnabled() else { return }

        lockedAt = Date()
        inputs = []
        lastIdle = HID.idleSeconds() ?? 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.poll() }
        // Keep App Nap from stretching the 1-second poll while nobody is at the Mac.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Watching the locked screen")
        Report.write(.info, "lock")
    }

    // Any input since the last poll (about 1 s ago) leaves the idle counter below the poll interval,
    // so steady typing counts too, not only the first key after a pause.
    private func poll() {
        guard let lockedAt, let idle = HID.idleSeconds() else { return }

        if idle < 1.1 || idle + 0.5 < lastIdle {
            let at = Date().addingTimeInterval(-idle)
            if at.timeIntervalSince(lockedAt) > graceAfterLock { inputs.append(at) }
        }

        lastIdle = idle
    }

    private func unlocked() {
        timer?.invalidate()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }

        activity = nil
        guard let lockedAt else { return }

        self.lockedAt = nil
        let unlockedAt = Date()
        let failures = Passwords.failures(from: lockedAt, to: unlockedAt)
        let summary = Summary(lockedAt: lockedAt, unlockedAt: unlockedAt, inputs: inputs, failures: failures)
        Report.write(summary.level, "unlock", summary.fields, details: summary.details)
        onReport(summary)
    }
}

struct Summary {
    let lockedAt: Date
    let unlockedAt: Date
    let bursts: [(start: Date, end: Date)]
    let failures: [Date]

    init(lockedAt: Date, unlockedAt: Date, inputs: [Date], failures: [Date]) {
        self.lockedAt = lockedAt
        self.unlockedAt = unlockedAt
        self.failures = failures
        var bursts: [(start: Date, end: Date)] = []
        for at in inputs.sorted() {
            if let last = bursts.last, at.timeIntervalSince(last.end) <= burstGap {
                bursts[bursts.count - 1].end = at
            } else {
                bursts.append((at, at))
            }
        }

        self.bursts = bursts
    }

    private func isOwner(_ date: Date) -> Bool {
        unlockedAt.timeIntervalSince(date) <= ownerWindow
    }

    private var otherBursts: [(start: Date, end: Date)] { bursts.filter { !isOwner($0.end) } }
    private var otherFailures: [Date] { failures.filter { !isOwner($0) } }

    var isSuspicious: Bool { !otherBursts.isEmpty || !otherFailures.isEmpty }

    // The notification and the menu's last report, in pirate. The log itself stays plain.
    var headline: String {
        isSuspicious ? "\(alertTitle) \(alertBody)" : "Calm seas \(Clock.span(lockedAt, unlockedAt)): no scallywags aboard"
    }

    var alertTitle: String { "\(Pirate.cry(for: unlockedAt))!" }

    // Every unlock gets a notification: the pirate alert when someone touched it, otherwise a quiet all-clear.
    var noticeTitle: String { isSuspicious ? alertTitle : "No activity, all calm" }
    var noticeBody: String {
        if isSuspicious { return alertBody }
        let owner = failures.isEmpty ? "" : " (\(failures.count) wrong password\(failures.count == 1 ? "" : "s") by ye)"
        return "Nobody touched yer Mac while ye were away \(Clock.span(lockedAt, unlockedAt))\(owner)"
    }

    var alertBody: String {
        var parts: [String] = []
        if !otherBursts.isEmpty {
            parts.append("fingers on yer keys at " + otherBursts.map { Clock.span($0.start, $0.end) }.joined(separator: ", "))
        }

        if !otherFailures.isEmpty {
            let n = otherFailures.count
            parts.append("\(n) wrong password\(n == 1 ? "" : "s") tried (\(otherFailures.map(Clock.time).joined(separator: ", ")))")
        }

        return "While ye were away \(Clock.span(lockedAt, unlockedAt)): " + parts.joined(separator: "; ")
    }

    // The unlock line with its numbers, then one row per input burst and wrong password, in time order.
    var level: Level { isSuspicious ? .alert : failures.isEmpty ? .info : .warn }

    var fields: [(String, String)] {
        [("locked", Clock.compact(unlockedAt.timeIntervalSince(lockedAt))), ("inputs", "\(bursts.count)"),
         ("bad-pw", "\(failures.count)"), ("verdict", isSuspicious ? "TOUCHED" : "clear")]
    }

    var details: [(what: String, when: String, note: String)] {
        let rows: [(at: Date, row: (what: String, when: String, note: String))] =
            bursts.map { ($0.start, ("input", Clock.span($0.start, $0.end), isOwner($0.end) ? "owner" : "unknown")) }
            + failures.map { ($0, ("bad-pw", Clock.time($0), isOwner($0) ? "owner" : "unknown")) }
        return rows.sorted { $0.at < $1.at }.map(\.row)
    }
}

enum HID {
    // HIDIdleTime resets on any keyboard or mouse event, including at the lock screen.
    static func idleSeconds() -> TimeInterval? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }

        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)
        guard let number = value?.takeRetainedValue() as? NSNumber else { return nil }

        return number.doubleValue / 1_000_000_000
    }
}

enum Passwords {
    // The lock screen logs this line once per wrong password. opendirectoryd's own failures are noisy:
    // macOS checks the password by itself on every lock, so we don't use them.
    static func failures(from start: Date, to end: Date) -> [Date] {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = [
            "show", "--style", "compact",
            "--start", fmt.string(from: start), "--end", fmt.string(from: end.addingTimeInterval(1)),
            "--predicate", "process == \"loginwindow\" AND eventMessage CONTAINS \"authFailWithMessage\" AND eventMessage CONTAINS \"INCORRECT password\"",
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        return output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ")
            guard fields.count > 1 else { return nil }

            return fmt.date(from: "\(fields[0]) \(fields[1].prefix(8))")
        }
    }
}

enum Clock {
    static func time(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt.string(from: date)
    }

    static func span(_ a: Date, _ b: Date) -> String {
        b.timeIntervalSince(a) < 1 ? time(a) : "\(time(a))–\(time(b))"
    }

    // "45s", "4m35s", "16h52m": one token, so it fits a key=value field and reads back with seconds(_:).
    static func compact(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m\(String(format: "%02d", s % 60))s" }
        return "\(s / 3600)h\(String(format: "%02d", s % 3600 / 60))m"
    }

    static func seconds(_ compact: String) -> TimeInterval {
        var total = 0, number = 0
        for ch in compact {
            if let d = ch.wholeNumberValue { number = number * 10 + d; continue }
            total += number * (ch == "h" ? 3600 : ch == "m" ? 60 : 1)
            number = 0
        }
        return TimeInterval(total)
    }
}

enum Level: String {
    case info = "INFO", warn = "WARN", alert = "ALERT"
}

// The log reads newest first. Each day has a heading and a summary line of that day's numbers,
// recomputed on every write; under it, one row per event: time, level, event, then key=value fields.
enum Report {
    static let didWrite = Notification.Name("LockGuardLogDidWrite")
    private static let width = 76
    private static let summaryPrefix = "   summary  "

    static func write(_ level: Level, _ event: String, _ fields: [(String, String)] = [],
                      details: [(what: String, when: String, note: String)] = []) {
        let now = Date()
        var lines = [row(Clock.time(now), level.rawValue, event, fields)]
        lines += details.enumerated().map { i, d in
            String(repeating: " ", count: 17) + (i == details.count - 1 ? "└ " : "├ ")
                + pad(d.what, 11) + pad(d.when, 19) + d.note
        }.map(trimmed)

        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd EEEE"
        let title = "── \(day.string(from: now)) "
        let heading = title + String(repeating: "─", count: max(3, width - title.count))

        let existing = ((try? String(contentsOf: logFile, encoding: .utf8)) ?? "").components(separatedBy: "\n")
        var rest = existing[...]
        if existing.first == heading {
            let next = existing.dropFirst().firstIndex { $0.hasPrefix("── ") } ?? existing.count
            lines += existing[1..<next].filter { !$0.isEmpty && !$0.hasPrefix(summaryPrefix) }
            rest = existing[next...]
        }

        let tail = rest.joined(separator: "\n").trimmingCharacters(in: .newlines)
        let out = [heading, daySummary(lines), ""] + lines + (tail.isEmpty ? [] : ["", tail])
        try? Data((out.joined(separator: "\n") + "\n").utf8).write(to: logFile, options: .atomic)
        NotificationCenter.default.post(name: didWrite, object: nil)
    }

    private static func row(_ time: String, _ level: String, _ event: String, _ fields: [(String, String)]) -> String {
        trimmed("\(time)  " + pad(level, 5) + "  " + pad(event, 13) + fields.map { "\($0)=\($1)" }.joined(separator: "  "))
    }

    // Unlocks, total and longest time locked, wrong passwords and alerts, read back from the day's unlock rows.
    private static func daySummary(_ lines: [String]) -> String {
        var unlocks = 0, alerts = 0, badPasswords = 0
        var total: TimeInterval = 0, longest: TimeInterval = 0
        for line in lines {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            guard cols.count > 2, cols[2] == "unlock" else { continue }

            unlocks += 1
            if cols[1] == "ALERT" { alerts += 1 }
            let fields = Dictionary(cols.dropFirst(3).compactMap { col -> (String, String)? in
                let kv = col.split(separator: "=", maxSplits: 1)
                return kv.count == 2 ? (String(kv[0]), String(kv[1])) : nil
            }, uniquingKeysWith: { a, _ in a })
            let locked = Clock.seconds(fields["locked"] ?? "")
            total += locked
            longest = max(longest, locked)
            badPasswords += Int(fields["bad-pw"] ?? "") ?? 0
        }
        return summaryPrefix + "unlocks=\(unlocks)  locked=\(Clock.compact(total))  longest=\(Clock.compact(longest))"
            + "  bad-pw=\(badPasswords)  alerts=\(alerts)"
    }

    private static func pad(_ s: String, _ n: Int) -> String {
        s.padding(toLength: max(n, s.count), withPad: " ", startingAt: 0)
    }

    private static func trimmed(_ s: String) -> String {
        String(s.reversed().drop { $0 == " " }.reversed())
    }

    static func askToNotify(then done: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in done?(granted) }
    }

    // Posted by the app itself, so the banner carries the Jolly Roger icon and plays arrr.wav (a ship's bell and an
    // "Arrr!"). If notifications aren't allowed, falls back to osascript (shown as Script Editor) and afplay.
    // `loud` plays arrr.wav; a quiet notice comes without sound. Each outcome is logged, so a missing banner
    // shows up in the log with the reason.
    static func notify(title: String, body: String, loud: Bool = true, done: (() -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                logNotify(.warn, "notify.fallback", [("reason", "not-allowed"), ("status", "\(settings.authorizationStatus.rawValue)")])
                notifyWithScript(title: title, body: body, loud: loud)
                done?()
                return
            }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if loud { content.sound = UNNotificationSound(named: UNNotificationSoundName("arrr.wav")) }
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
                if let error {
                    logNotify(.warn, "notify.fallback", [("reason", "error"), ("error", error.localizedDescription)])
                    notifyWithScript(title: title, body: body, loud: loud)
                } else if settings.alertSetting != .enabled {
                    logNotify(.warn, "notify.hidden", [("reason", "banners-off-in-settings")])
                }
                done?()
            }
        }
    }

    private static func logNotify(_ level: Level, _ event: String, _ fields: [(String, String)]) {
        DispatchQueue.main.async { write(level, event, fields) }
    }

    private static func notifyWithScript(title: String, body: String, loud: Bool) {
        if let script = Bundle.main.url(forResource: "notify", withExtension: "applescript") {
            run("/usr/bin/osascript", [script.path, "🏴‍☠️ " + title, body])
        }

        if loud, let sound = Bundle.main.url(forResource: "arrr", withExtension: "wav") {
            run("/usr/bin/afplay", [sound.path])
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try? process.run()
    }
}

enum Pirate {
    static let cries = [
        "Arrr, a scallywag laid hands on yer Mac",
        "Blimey, someone's been rummagin' in yer cabin",
        "Avast, landlubber fingers on yer keyboard",
        "Shiver me timbers, yer Mac had a visitor",
        "Yo ho no, a stowaway tried yer hatch",
    ]

    // Picked from the unlock time, so the same report always reads the same.
    static func cry(for date: Date) -> String {
        cries[Int(date.timeIntervalSince1970) % cries.count]
    }
}
