// The log window: Insights across days, and each day's numbers and events. Reads the log file and reloads on every write.
import AppKit
import Charts
import SwiftUI

// SwiftUI's @State is a compiler macro whose plugin ships only with Xcode, not the command line tools;
// view state lives in ObservableObjects instead, so `swiftc` alone builds the app.
final class Box<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

final class LogStore: ObservableObject {
    @Published private(set) var days: [LogDay] = []
    private var observer: NSObjectProtocol?

    init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: Report.didWrite, object: nil, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    func reload() {
        days = LogParser.parse((try? String(contentsOf: logFile, encoding: .utf8)) ?? "")
    }
}

enum LogWindow {
    private static var window: NSWindow?
    private static let store = LogStore()
    private static let page = Box<Page?>(.insights)
    static let theme = Box(Theme(rawValue: UserDefaults.standard.string(forKey: Theme.key) ?? "") ?? .dark)

    static func setTheme(_ value: Theme) {
        theme.value = value
        UserDefaults.standard.set(value.rawValue, forKey: Theme.key)
        window?.appearance = value.appearance
    }

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Lock Guard"
            w.toolbarStyle = .unified
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.contentViewController = NSHostingController(rootView: LogView(store: store, page: page, theme: theme))
            w.appearance = theme.value.appearance
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("LogWindow")
            window = w
        }

        store.reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // `--snapshot <dir>`: saves the Insights page and the latest day as PNGs, for checking the layout
    // without screen-recording permission.
    static func snapshot(to dir: URL) {
        show()
        let original = theme.value
        var shots: [(String, Page, Theme)] = [("insights-dark", .insights, .dark), ("insights-light", .insights, .light)]
        if let day = store.days.first(where: { $0.alerts > 0 }) ?? store.days.first { shots.append(("day-dark", .day(day.id), .dark)) }
        for (name, state) in [("menu-on", MenuIcon.State.on), ("menu-off", .off), ("menu-alert", .alert)] {
            let image = MenuIcon.image(state)
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 144, pixelsHigh: 144, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            if let rep {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                NSColor.white.setFill()
                NSRect(x: 0, y: 0, width: 144, height: 144).fill()
                image.draw(in: NSRect(x: 0, y: 0, width: 144, height: 144))
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }
        func next(_ i: Int) {
            guard i < shots.count else { return setTheme(original) }

            page.value = shots[i].1
            setTheme(shots[i].2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(shots[i].0).png"))
                }
                next(i + 1)
            }
        }
        next(0)
    }
}

enum Theme: String, CaseIterable {
    case dark, light, system
    static let key = "logTheme"

    var appearance: NSAppearance? {
        switch self {
        case .dark: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        case .system: nil
        }
    }

    var label: String { rawValue.capitalized }
}

// Dark teal for data and highlights; red (alert) and orange (warning) stay reserved for status.
extension Color {
    static let guardTeal = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.137, green: 0.627, blue: 0.549, alpha: 1)    // #23A08C on dark
            : NSColor(srgbRed: 0.055, green: 0.420, blue: 0.369, alpha: 1)    // #0E6B5E on light
    })
}


extension Color {
    // The window's base: near-black with a hint of teal on dark, a soft off-white on light.
    static let guardBase = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.055, green: 0.071, blue: 0.075, alpha: 1)    // #0E1213
            : NSColor(srgbRed: 0.957, green: 0.969, blue: 0.965, alpha: 1)    // #F4F7F6
    })
}

enum Page: Hashable {
    case insights
    case day(String)
}

private struct LogView: View {
    @ObservedObject var store: LogStore
    @ObservedObject var page: Box<Page?>
    @ObservedObject var theme: Box<Theme>

    var body: some View {
        NavigationSplitView {
            List(selection: $page.value) {
                SidebarInsightsRow().tag(Page.insights)
                Section("Days") {
                    ForEach(store.days) { day in
                        DayRow(day: day).tag(Page.day(day.id))
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top) { SidebarHeader() }
            .navigationSplitViewColumnWidth(min: 210, ideal: 240)
        } detail: {
            Group {
                if case .day(let id) = page.value, let day = store.days.first(where: { $0.id == id }) {
                    DayView(day: day)
                } else if store.days.isEmpty {
                    ContentUnavailableView("No reports yet", systemImage: "lock.shield",
                                           description: Text("Lock your screen and the first report shows up here."))
                } else {
                    InsightsView(days: store.days) { page.value = .day($0) }
                }
            }
            .frame(minWidth: 600, minHeight: 460)
            .background(Backdrop())
            .toolbar {
                ToolbarItem {
                    Menu {
                        Picker("Appearance", selection: Binding(get: { theme.value }, set: { LogWindow.setTheme($0) })) {
                            ForEach(Theme.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Appearance", systemImage: "circle.lefthalf.filled")
                    }
                    .help("Appearance")
                }
                ToolbarItem {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([logFile]) } label: {
                        Label("Show log file in Finder", systemImage: "doc.text.magnifyingglass")
                    }
                    .help("Show log file in Finder")
                }
            }
        }
        .tint(.guardTeal)
    }
}

// The detail background: the base colour with a soft teal glow from the top.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            Color.guardBase
            RadialGradient(colors: [Color.guardTeal.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
            RadialGradient(colors: [Color.guardTeal.opacity(0.08), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Sidebar

private struct SidebarInsightsRow: View {
    var body: some View {
        HStack(spacing: 10) {
            IconBadge(symbol: "chart.bar.xaxis", color: .guardTeal, size: 28)
            Text("Insights").fontWeight(.medium)
        }
        .padding(.vertical, 3)
    }
}

private struct DayRow: View {
    let day: LogDay

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: -1) {
                Text(day.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                Text(day.date.formatted(.dateTime.day()))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            .frame(width: 30, height: 30)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(Format.weekdayTitle(day.date)).fontWeight(.medium)
                Text("\(day.unlocks.count) unlock\(day.unlocks.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if day.alerts > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("\(day.alerts)")
                }
                .font(.caption2.bold())
                .foregroundStyle(.red)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.red.opacity(0.14), in: Capsule())
                .help("\(day.alerts) alert\(day.alerts == 1 ? "" : "s"): someone else touched it")
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Day

private struct DayView: View {
    let day: LogDay
    @StateObject private var onlyProblems = Box(false)

    private var events: [LogEvent] {
        onlyProblems.value ? day.events.filter { $0.level != "INFO" } : day.events
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .bottom) {
                    PageTitle(eyebrow: day.date.formatted(.dateTime.day().month(.wide).year()),
                              title: Format.weekdayTitle(day.date))
                    Spacer()
                    Toggle("Only warnings and alerts", isOn: $onlyProblems.value)
                        .toggleStyle(.switch).controlSize(.small)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    StatTile(symbol: "lock.open.fill", title: "Unlocks", value: "\(day.unlocks.count)")
                    StatTile(symbol: "hourglass", title: "Time locked", value: Clock.human(day.totalLocked))
                    StatTile(symbol: "moon.zzz.fill", title: "Longest lock", value: Clock.human(day.longest))
                    StatTile(symbol: "key.fill", title: "Wrong passwords", value: "\(day.badPasswords)",
                             status: day.badPasswords > 0 ? .warning : nil)
                    StatTile(symbol: "exclamationmark.shield.fill", title: "Alerts", value: "\(day.alerts)",
                             status: day.alerts > 0 ? .alert : nil)
                }

                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle(title: "Timeline", subtitle: "Newest first")
                        .padding(.bottom, 14)
                    if events.isEmpty {
                        ContentUnavailableView("Nothing to show", systemImage: "checkmark.shield",
                                               description: Text("No warnings or alerts on this day."))
                            .frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        TimelineRow(event: event, isLast: index == events.count - 1)
                    }
                }
                .card()
            }
            .padding(28)
        }
    }
}

private struct TimelineRow: View {
    let event: LogEvent
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(event.time)
                .font(.system(.callout, design: .rounded)).monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 66, alignment: .trailing)
                .padding(.top, 5)

            VStack(spacing: 0) {
                IconBadge(symbol: icon, color: color, size: 26)
                Rectangle()
                    .fill(.primary.opacity(isLast ? 0 : 0.1))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }

            Group {
                if event.isUnlock {
                    UnlockCard(event: event)
                } else {
                    Text(title).foregroundStyle(.secondary).padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var color: Color {
        switch event.level {
        case "ALERT": .red
        case "WARN": .orange
        default: event.isUnlock ? .guardTeal : .secondary
        }
    }

    private var icon: String {
        switch event.kind {
        case "lock": "lock.fill"
        case "unlock": event.isAlert ? "exclamationmark.shield.fill" : "lock.open.fill"
        case "app.start": "shield.fill"
        case "guard": "power"
        case "notifications": "bell"
        case "notify.skipped": "bell.slash"
        default: "doc.text"
        }
    }

    private var title: String {
        switch event.kind {
        case "lock": "Locked"
        case "app.start": "Lock Guard started · guard \(event.field("guard") ?? "on")"
        case "guard": "Guard turned \(event.field("state") ?? "on")"
        case "notifications":
            if let only = event.field("alerts-only") { "Notify only when someone touched it: \(only)" }
            else { "Notifications turned \(event.field("state") ?? "on")" }
        case "notify.skipped":
            event.field("reason") == "calm" ? "No banner: nothing to report" : "No banner: notifications are off"
        case "log.created": "Log created"
        default: event.kind
        }
    }
}

private struct UnlockCard: View {
    let event: LogEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Unlocked after \(Clock.human(event.lockedSeconds))").font(.headline)
                StatusPill(level: event.level)
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Chip(symbol: "keyboard", text: "\(event.inputs) input burst\(event.inputs == 1 ? "" : "s")")
                Chip(symbol: "key", text: "\(event.badPasswords) wrong password\(event.badPasswords == 1 ? "" : "s")")
                if event.touchIDFailures > 0 {
                    Chip(symbol: "touchid", text: "\(event.touchIDFailures) failed Touch ID")
                }
                if event.devices > 0 {
                    Chip(symbol: "cable.connector", text: "\(event.devices) device\(event.devices == 1 ? "" : "s") plugged in")
                }
            }
            if !event.details.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(event.details, id: \.self) { detail in
                        HStack(spacing: 8) {
                            Image(systemName: Self.symbol(detail.what))
                                .frame(width: 16)
                                .foregroundStyle(detail.isUnknown ? Color.red : Color.secondary)
                            Text(Self.label(detail))
                            Text(detail.when).font(.system(.callout, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(detail.isUnknown ? "Not you" : detail.note == "brief" ? "Brief bump" : "You, unlocking")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(detail.isUnknown ? Color.red : Color.secondary)
                        }
                        .font(.callout)
                    }
                }
                .padding(10)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(tint.opacity(event.level == "INFO" ? 0.0 : 0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(event.level == "INFO" ? Color.primary.opacity(0.07) : tint.opacity(0.35)))
    }

    private var tint: Color { event.isAlert ? .red : .orange }

    private static func symbol(_ what: String) -> String {
        switch what {
        case "input": "keyboard"
        case "touch-id": "touchid"
        case "device": "cable.connector"
        default: "xmark.circle"
        }
    }

    private static func label(_ detail: LogDetail) -> String {
        switch detail.what {
        case "input": "Input"
        case "touch-id": "Failed Touch ID"
        case "device": detail.name.isEmpty ? "Device plugged in" : "Plugged in: \(detail.name)"
        default: "Wrong password"
        }
    }
}

// MARK: - Insights

private struct InsightsView: View {
    let days: [LogDay]
    let openDay: (String) -> Void
    @StateObject private var range = Box(30)

    var body: some View {
        let insights = Insights(days: days, lastDays: range.value == 0 ? nil : range.value)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .bottom) {
                    PageTitle(eyebrow: "Lock Guard", title: "Insights", showsLogo: true)
                    Spacer()
                    PillPicker(selection: $range.value, options: [(7, "7 days"), (30, "30 days"), (0, "All")])
                }

                StatusHero(insights: insights)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
                    StatTile(symbol: "lock.open.fill", title: "Unlocks per day",
                             value: String(format: "%.1f", insights.unlocksPerDay),
                             caption: "\(insights.unlocks.count) in \(insights.dayCount) days",
                             spark: insights.perDay.map { Double($0.unlocks) })
                    StatTile(symbol: "cup.and.saucer.fill", title: "Typical break",
                             value: insights.typicalBreak.map(Clock.human) ?? "–",
                             caption: "median of locks under 8h")
                    StatTile(symbol: "key.fill", title: "Wrong passwords", value: "\(insights.badPasswords)",
                             caption: "\(insights.unknownBadPasswords) not by you",
                             status: insights.unknownBadPasswords > 0 ? .alert : nil)
                    StatTile(symbol: "moon.zzz.fill", title: "Longest lock",
                             value: insights.longest.map { Clock.human($0.lockedSeconds) } ?? "–",
                             caption: insights.longest.map { "ended \(Format.dayTitle($0.date))" } ?? "")
                }

                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(title: "Unlocks per day", subtitle: "Hover a bar for the day's numbers")
                    UnlocksChart(perDay: insights.perDay)
                }
                .card()

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 16) {
                        SectionTitle(title: "When you step away", subtitle: "Locks by hour of the day")
                        BucketChart(buckets: insights.locksByHour, unit: "lock", tickEvery: 3)
                    }
                    .card()
                    VStack(alignment: .leading, spacing: 16) {
                        SectionTitle(title: "How long you're away", subtitle: "Locks by duration")
                        BucketChart(buckets: insights.awayDurations, unit: "lock", tickEvery: 1)
                    }
                    .card()
                }

                if !insights.alerts.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Alerts", subtitle: "Locks where someone else touched the Mac")
                        VStack(spacing: 6) {
                            ForEach(insights.alerts) { alert in
                                AlertRow(alert: alert) { openDay(Format.dayID(alert.date)) }
                            }
                        }
                    }
                    .card()
                }
            }
            .padding(28)
        }
    }
}

// The banner at the top: is everything quiet, or did someone touch the Mac recently?
private struct StatusHero: View {
    let insights: Insights

    var body: some View {
        let recent = (insights.daysSinceLastAlert ?? .max) <= 1
        let color: Color = recent ? .red : .guardTeal
        HStack(spacing: 18) {
            ZStack {
                Circle().fill(color.opacity(0.18)).frame(width: 64, height: 64)
                Circle().strokeBorder(color.opacity(0.35), lineWidth: 1).frame(width: 64, height: 64)
                Image(systemName: recent ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.system(.title2, design: .rounded).weight(.semibold))
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(insights.alerts.count)")
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(insights.alerts.isEmpty ? Color.primary : Color.red)
                Text("alert\(insights.alerts.count == 1 ? "" : "s") in range").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .background(
            LinearGradient(colors: [color.opacity(0.22), color.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(color.opacity(0.25)))
    }

    private var headline: String {
        switch insights.daysSinceLastAlert {
        case nil: "All quiet"
        case 0: "Someone touched your Mac today"
        case 1: "Someone touched your Mac yesterday"
        case let n?: "Quiet for \(n) days"
        }
    }

    private var detail: String {
        guard let last = insights.alerts.first else { return "Nobody else touched your Mac in this range." }

        return "Last alert \(Format.dayTitle(last.date).lowercased()) at \(last.time) · \(insights.unlocks.count) unlocks checked"
    }
}

private struct UnlocksChart: View {
    let perDay: [Insights.DayCount]
    @StateObject private var selection = Box<Date?>(nil)

    private var hovered: Insights.DayCount? {
        guard let selected = selection.value else { return nil }

        return perDay.first { Calendar.current.isDate($0.date, inSameDayAs: selected) }
    }

    var body: some View {
        Chart {
            ForEach(perDay) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Unlocks", day.unlocks), width: .ratio(0.62))
                    .foregroundStyle(Format.barFill)
                    .opacity(hovered == nil || hovered?.id == day.id ? 1 : 0.35)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6))
            }
            if let hovered {
                RuleMark(x: .value("Day", hovered.date, unit: .day))
                    .foregroundStyle(.primary.opacity(0.08))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Tooltip(title: Format.dayTitle(hovered.date), lines: [
                            "\(hovered.unlocks) unlock\(hovered.unlocks == 1 ? "" : "s")",
                            hovered.alerts > 0 ? "\(hovered.alerts) alert\(hovered.alerts == 1 ? "" : "s")" : "no alerts",
                        ])
                    }
            }
        }
        .chartXSelection(value: $selection.value)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: perDay.count > 10 ? 7 : 1)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis { Format.yAxis }
        .frame(height: 210)
    }
}

private struct BucketChart: View {
    let buckets: [Insights.Bucket]
    let unit: String
    let tickEvery: Int
    @StateObject private var selection = Box<String?>(nil)

    var body: some View {
        let selected = selection.value
        return Chart {
            ForEach(buckets) { bucket in
                BarMark(x: .value("Bucket", bucket.label), y: .value("Count", bucket.count), width: .ratio(0.62))
                    .foregroundStyle(Format.barFill)
                    .opacity(selected == nil || selected == bucket.label ? 1 : 0.35)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6))
            }
            if let selected, let bucket = buckets.first(where: { $0.label == selected }) {
                RuleMark(x: .value("Bucket", bucket.label))
                    .foregroundStyle(.primary.opacity(0.08))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Tooltip(title: tickEvery == 1 ? bucket.label : "\(bucket.label):00–\(bucket.label):59",
                                lines: ["\(bucket.count) \(unit)\(bucket.count == 1 ? "" : "s")"])
                    }
            }
        }
        .chartXSelection(value: $selection.value)
        .chartXAxis {
            AxisMarks(values: buckets.enumerated().filter { $0.offset % tickEvery == 0 }.map(\.element.label)) { _ in
                AxisValueLabel()
            }
        }
        .chartYAxis { Format.yAxis }
        .frame(height: 190)
    }
}

private struct AlertRow: View {
    let alert: LogEvent
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                IconBadge(symbol: "exclamationmark.triangle.fill", color: .red, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Format.dayTitle(alert.date)), \(alert.time)").fontWeight(.medium)
                    Text("Locked \(Clock.human(alert.lockedSeconds)) · " + whatHappened)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("Show day")
                    Image(systemName: "chevron.right")
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.guardTeal)
            }
            .padding(10)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var whatHappened: String {
        var parts: [String] = []
        let n = alert.unknownInputs, p = alert.unknownBadPasswords
        if n > 0 { parts.append("\(n) input burst\(n == 1 ? "" : "s")") }
        if p > 0 { parts.append("\(p) wrong password\(p == 1 ? "" : "s")") }
        return parts.joined(separator: " and ") + " not by you"
    }
}

// MARK: - Pieces

private enum Status {
    case warning, alert

    var color: Color { self == .alert ? .red : .orange }
}

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.07)))
    }
}

private extension View {
    func card() -> some View { modifier(Card()) }
}

private struct PageTitle: View {
    let eyebrow: String
    let title: String
    var showsLogo = false

    var body: some View {
        HStack(spacing: 14) {
            if showsLogo { AppLogo(size: 58) }
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow.uppercased())
                    .font(.caption.weight(.semibold)).tracking(1.2)
                    .foregroundStyle(Color.guardTeal)
                Text(title).font(.system(size: 30, weight: .bold, design: .rounded))
            }
        }
    }
}

// The app icon (the Jolly Roger), as the bundle carries it.
private struct AppLogo: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityLabel("Lock Guard")
    }
}

private struct SidebarHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            AppLogo(size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text("Lock Guard").font(.system(.headline, design: .rounded))
                Text("Keeps watch while ye're away").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

private struct SectionTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(.headline, design: .rounded))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct IconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

private struct StatTile: View {
    let symbol: String
    let title: String
    let value: String
    var caption: String? = nil
    var status: Status? = nil
    var spark: [Double]? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconBadge(symbol: symbol, color: status?.color ?? .guardTeal, size: 26)
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            HStack(alignment: .lastTextBaseline) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(status?.color ?? .primary)
                Spacer(minLength: 0)
                if let spark, spark.count > 1 { Sparkline(values: spark).frame(width: 64, height: 24) }
            }
            if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .card()
    }
}

private struct Sparkline: View {
    let values: [Double]

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { i, v in
            AreaMark(x: .value("i", i), y: .value("v", v))
                .foregroundStyle(LinearGradient(colors: [Color.guardTeal.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            LineMark(x: .value("i", i), y: .value("v", v))
                .foregroundStyle(Color.guardTeal)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.catmullRom)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}

private struct Chip: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.primary.opacity(0.06), in: Capsule())
    }
}

private struct StatusPill: View {
    let level: String

    var body: some View {
        if level != "INFO" {
            Text(level == "ALERT" ? "Someone else touched it" : "Wrong password")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .foregroundStyle(level == "ALERT" ? Color.red : Color.orange)
                .background((level == "ALERT" ? Color.red : Color.orange).opacity(0.15), in: Capsule())
        }
    }
}

// A capsule segmented control: the selected option sits on a teal pill.
private struct PillPicker: View {
    @Binding var selection: Int
    let options: [(Int, String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                Button { selection = value } label: {
                    Text(label)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .foregroundStyle(selection == value ? Color.white : Color.secondary)
                        .background(selection == value ? Color.guardTeal : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(.primary.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.06)))
    }
}

private struct Tooltip: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.bold())
            ForEach(lines, id: \.self) { Text($0).font(.caption).monospacedDigit() }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
    }
}

private enum Format {
    static let barFill = LinearGradient(colors: [Color.guardTeal, Color.guardTeal.opacity(0.55)], startPoint: .top, endPoint: .bottom)

    static var yAxis: some AxisContent {
        AxisMarks(position: .leading) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(.primary.opacity(0.12))
            AxisValueLabel()
        }
    }

    static func dayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func weekdayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide))
    }

    static func dayID(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
