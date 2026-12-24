// Reads the log file back into days and events, and works out the numbers the log window shows.
import Foundation

struct LogDetail: Hashable {
    let what: String   // "input", "bad-pw", "touch-id" or "device"
    let when: String
    let note: String   // "owner", "unknown" or, for input too short to alert on, "brief"
    let name: String   // a device's name, else empty

    var isUnknown: Bool { note == "unknown" }
}

struct LogEvent: Identifiable {
    let id: String
    let date: Date
    let time: String
    let level: String
    let kind: String
    let fields: [(key: String, value: String)]
    let details: [LogDetail]

    func field(_ key: String) -> String? { fields.first { $0.key == key }?.value }

    var isUnlock: Bool { kind == "unlock" }
    var isAlert: Bool { level == "ALERT" }
    var lockedSeconds: TimeInterval { Clock.seconds(field("locked") ?? "") }
    var inputs: Int { Int(field("inputs") ?? "") ?? 0 }
    var badPasswords: Int { Int(field("bad-pw") ?? "") ?? 0 }
    var touchIDFailures: Int { Int(field("touch-id") ?? "") ?? 0 }
    var devices: Int { Int(field("devices") ?? "") ?? 0 }
    var unknownInputs: Int { details.filter { $0.what == "input" && $0.isUnknown }.count }
    var unknownBadPasswords: Int { details.filter { $0.what == "bad-pw" && $0.isUnknown }.count }
}

struct LogDay: Identifiable {
    let id: String     // yyyy-MM-dd
    let date: Date
    let events: [LogEvent]

    var unlocks: [LogEvent] { events.filter(\.isUnlock) }
    var alerts: Int { unlocks.filter(\.isAlert).count }
    var badPasswords: Int { unlocks.map(\.badPasswords).reduce(0, +) }
    var totalLocked: TimeInterval { unlocks.map(\.lockedSeconds).reduce(0, +) }
    var longest: TimeInterval { unlocks.map(\.lockedSeconds).max() ?? 0 }
}

enum LogParser {
    // The format Report.write produces: a "── yyyy-MM-dd Weekday ──" heading per day, a summary line,
    // event rows ("HH:mm:ss  LEVEL  event  key=value…") and detail rows ("├ input  10:08:28  owner").
    static func parse(_ text: String) -> [LogDay] {
        let dayFormat = DateFormatter()
        dayFormat.dateFormat = "yyyy-MM-dd"
        var days: [LogDay] = []
        var dayID: String?
        var dayDate: Date?
        var events: [LogEvent] = []

        func flush() {
            if let dayID, let dayDate { days.append(LogDay(id: dayID, date: dayDate, events: events)) }
            events = []
        }

        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let tokens = line.split(separator: " ").map(String.init)
            if line.hasPrefix("── "), tokens.count > 1, let date = dayFormat.date(from: tokens[1]) {
                flush()
                dayID = tokens[1]
                dayDate = date
            } else if let first = tokens.first, first == "├" || first == "└", tokens.count >= 3, let last = events.last {
                let detail = LogDetail(what: tokens[1], when: tokens[2], note: tokens.count > 3 ? tokens[3] : "",
                                       name: tokens.dropFirst(4).joined(separator: " "))
                events[events.count - 1] = LogEvent(id: last.id, date: last.date, time: last.time, level: last.level,
                                                    kind: last.kind, fields: last.fields, details: last.details + [detail])
            } else if tokens.count >= 3, isTime(tokens[0]), let dayDate, let dayID {
                let fields = tokens.dropFirst(3).compactMap { token -> (key: String, value: String)? in
                    let kv = token.split(separator: "=", maxSplits: 1)
                    return kv.count == 2 ? (String(kv[0]), String(kv[1])) : nil
                }
                events.append(LogEvent(id: "\(dayID)-\(index)", date: at(tokens[0], on: dayDate), time: tokens[0],
                                       level: tokens[1], kind: tokens[2], fields: fields, details: []))
            }
        }

        flush()
        return days
    }

    private static func isTime(_ s: String) -> Bool {
        s.count == 8 && s.enumerated().allSatisfy { i, c in i == 2 || i == 5 ? c == ":" : c.isNumber }
    }

    private static func at(_ time: String, on day: Date) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return day }

        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: parts[2], of: day) ?? day
    }
}

// The numbers across a range of days: what the Insights page shows.
struct Insights {
    struct DayCount: Identifiable {
        let date: Date
        let unlocks: Int
        let alerts: Int
        var id: Date { date }
    }

    struct Bucket: Identifiable {
        let label: String
        let count: Int
        var id: String { label }
    }

    static let breakLimit: TimeInterval = 8 * 3600   // longer than this is a night or a weekend, not a break

    let days: [LogDay]
    let perDay: [DayCount]
    let unlocks: [LogEvent]

    init(days allDays: [LogDay], lastDays: Int?) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        // Never earlier than the first logged day, so a young log doesn't show weeks of empty bars.
        let first = allDays.map(\.date).min() ?? today
        let start = lastDays.map { max(first, calendar.date(byAdding: .day, value: -($0 - 1), to: today) ?? today) } ?? first

        days = allDays.filter { $0.date >= start }
        unlocks = days.flatMap(\.unlocks)
        let byID = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        var counts: [DayCount] = []
        var day = start
        while day <= today {
            let logged = byID[day]
            counts.append(DayCount(date: day, unlocks: logged?.unlocks.count ?? 0, alerts: logged?.alerts ?? 0))
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? today.addingTimeInterval(86400)
        }

        perDay = counts
    }

    var dayCount: Int { max(perDay.count, 1) }
    var unlocksPerDay: Double { Double(unlocks.count) / Double(dayCount) }
    var alerts: [LogEvent] { unlocks.filter(\.isAlert).sorted { $0.date > $1.date } }
    var badPasswords: Int { unlocks.map(\.badPasswords).reduce(0, +) }
    var unknownBadPasswords: Int { unlocks.map(\.unknownBadPasswords).reduce(0, +) }
    var longest: LogEvent? { unlocks.max { $0.lockedSeconds < $1.lockedSeconds } }

    var typicalBreak: TimeInterval? {
        let breaks = unlocks.map(\.lockedSeconds).filter { $0 < Self.breakLimit }.sorted()
        return breaks.isEmpty ? nil : breaks[breaks.count / 2]
    }

    var daysSinceLastAlert: Int? {
        guard let last = alerts.first else { return nil }

        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last.date),
                                               to: Calendar.current.startOfDay(for: Date())).day
    }

    // Locks per hour of the day, from the unlock's start (unlock time minus time locked).
    var locksByHour: [Bucket] {
        var counts = Array(repeating: 0, count: 24)
        for unlock in unlocks {
            counts[Calendar.current.component(.hour, from: unlock.date.addingTimeInterval(-unlock.lockedSeconds))] += 1
        }

        return counts.enumerated().map { Bucket(label: String(format: "%02d", $0), count: $1) }
    }

    var awayDurations: [Bucket] {
        let edges: [(String, TimeInterval)] = [("<1m", 60), ("1–5m", 300), ("5–15m", 900), ("15–60m", 3600),
                                                ("1–8h", Self.breakLimit), ("8h+", .infinity)]
        var counts = Array(repeating: 0, count: edges.count)
        for unlock in unlocks {
            if let i = edges.firstIndex(where: { unlock.lockedSeconds < $0.1 }) { counts[i] += 1 }
        }

        return zip(edges, counts).map { Bucket(label: $0.0, count: $1) }
    }
}

extension Clock {
    // "45s", "4m 35s", "16h 52m": for people, where compact() is for the log.
    static func human(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s % 3600 / 60)m"
    }
}
