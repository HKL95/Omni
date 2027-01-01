import SwiftUI
import UIKit

/// Counts how long each game is played. A game that takes over Omni's process counts itself (StrataGuestControls);
/// games shown in their own process and web games are counted here, only while they are in front.
@MainActor final class StrataPlaytime: ObservableObject {
    static let shared = StrataPlaytime()
    static let enabledKey = "StrataPlaytime"
    @Published private(set) var log = StrataPlaytimeLog()
    /// The game Omni shows in front from its own process, if any.
    var front: (() -> String?)?
    /// The web game that is open, if any.
    var web: String?
    private var current: StrataPlaytimeLog.Stretch?
    private var counted = CACurrentMediaTime()
    private var level: Float = -1
    private var saved = CACurrentMediaTime()
    private var timer: Timer?

    private static var root: URL? {
        LCSharedUtils.appGroupID().flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?.appendingPathComponent("Library/StrataPlaytime", isDirectory: true)
    }
    private static var folder: URL? { root?.appendingPathComponent("Sessions", isDirectory: true) }
    private static var file: URL? { root?.appendingPathComponent("log.json") }
    private var enabled: Bool { LCUtils.appGroupUserDefault.object(forKey: Self.enabledKey) as? Bool ?? true }

    private init() {
        if let url = Self.file, let data = try? Data(contentsOf: url), let old = try? JSONDecoder().decode(StrataPlaytimeLog.self, from: data) { log = old }
        reload()
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in Task { @MainActor in StrataPlaytime.shared.reload() } }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolatedCompat { StrataPlaytime.shared.finish() } }
        let timer = Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolatedCompat { StrataPlaytime.shared.tick() } }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func tick() {
        let now = CACurrentMediaTime(), passed = min(10, now - counted)
        counted = now
        let key = enabled && UIApplication.shared.applicationState == .active ? web ?? front?() : nil
        if let current, current.key != key { finish() }
        guard let key else { return }
        let time = Date().timeIntervalSince1970
        if current == nil { current = .init(id: UUID().uuidString, key: key, start: time, updated: time, seconds: 0, done: false); saved = now; level = Self.battery(); return }
        current?.seconds += passed; current?.updated = time
        let next = Self.battery()
        if next >= 0, level >= 0 {
            let used = (current?.battery ?? 0) + Double(max(0, level - next)) * 100, off = (current?.drained ?? 0) + passed
            current?.battery = used; current?.drained = off
        }
        level = next
        if now - saved > 30 { saved = now; write() }
    }
    /// 0 to 1, or -1 while charging or unknown.
    private static func battery() -> Float {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        return device.batteryState == .unplugged ? device.batteryLevel : -1
    }
    private func write() {
        guard let current, let folder = Self.folder, let data = try? JSONEncoder().encode(current) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(current.id + ".json"), options: .atomic)
    }
    private func finish() {
        guard current != nil else { return }
        current?.done = true; write(); current = nil
        reload()
    }
    /// Adds up the finished stretches of play.
    func reload() {
        guard let folder = Self.folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        let now = Date().timeIntervalSince1970
        var next = log, used: [URL] = []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let stretch = try? JSONDecoder().decode(StrataPlaytimeLog.Stretch.self, from: data) else { continue }
            guard stretch.id != current?.id, stretch.finished(now) else { continue }
            next.add(stretch); used.append(file)
        }
        if next != log {
            guard store(next) else { return }
            log = next
        }
        for file in used { try? FileManager.default.removeItem(at: file) }
    }
    private func store(_ value: StrataPlaytimeLog) -> Bool {
        guard let url = Self.file, let data = try? JSONEncoder().encode(value) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }
    func forget(_ key: String) {
        var next = log; next.forget(key)
        if store(next) { log = next }
    }
    func forgetAll() {
        var next = StrataPlaytimeLog(); next.counted = log.counted
        if store(next) { log = next }
    }
}
extension MainActor {
    /// Timers and main-queue notifications already run on the main thread.
    static func assumeIsolatedCompat(_ work: @escaping @MainActor () -> Void) {
        if #available(iOS 17.0, *) { MainActor.assumeIsolated { work() } } else { Task { @MainActor in work() } }
    }
}

/// "12 h 5 min" beside a game's name; nothing until it has been played.
struct StrataPlaytimeLabel: View {
    let key: String
    @ObservedObject private var playtime = StrataPlaytime.shared
    var body: some View {
        if let seconds = playtime.log.totals[key], seconds >= 60 {
            Label(StrataPlaytimeLog.text(seconds), systemImage: "clock").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                .accessibilityLabel("Played " + StrataPlaytimeLog.text(seconds))
        }
    }
}

struct StrataWeekBars: View {
    let week: [(date: Date, seconds: Double)]
    var body: some View {
        let most = max(week.map { $0.seconds }.max() ?? 0, 60)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(week.indices, id: \.self) { index in
                VStack(spacing: 4) {
                    GeometryReader { geometry in
                        VStack { Spacer(minLength: 0); bar(week[index].seconds, most, geometry.size.height, today: index == week.count - 1) }
                    }
                    Text(week[index].date, format: .dateTime.weekday(.narrow)).font(.system(size: 11, weight: .medium)).opacity(0.7)
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel(week[index].date.formatted(.dateTime.locale(StrataLanguageChoice.locale).weekday(.wide)) + ", " + StrataPlaytimeLog.text(week[index].seconds))
            }
        }
    }
    private func bar(_ seconds: Double, _ most: Double, _ height: CGFloat, today: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        return shape.fill(today ? Color.cyan : Color.cyan.opacity(0.45)).frame(height: max(3, height * CGFloat(seconds / most)))
    }
}

struct StrataPlaytimeView: View {
    let apps: [LCAppModel]
    @ObservedObject private var playtime = StrataPlaytime.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @AppStorage(StrataPlaytime.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @State private var confirming = false
    private struct Row: Identifiable { let app: LCAppModel; let id: String; let seconds: Double; let last: Double }
    private var rows: [Row] {
        let log = playtime.log
        let all: [Row] = apps.compactMap { app in
            let key = liveBoardAppKey(app)
            guard let seconds = log.totals[key], seconds > 0 else { return nil }
            return Row(app: app, id: key, seconds: seconds, last: log.last[key] ?? 0)
        }
        return all.sorted { $0.seconds > $1.seconds }
    }
    var body: some View {
        let rows = rows, week = playtime.log.week()
        List {
            Section { Toggle("Track playtime", isOn: $enabled) }
            Section {
                HStack {
                    value("This week", week.reduce(0) { $0 + $1.seconds })
                    Spacer()
                    value("In total", rows.reduce(0) { $0 + $1.seconds })
                }.padding(.vertical, 4)
                StrataWeekBars(week: week).frame(height: 120).padding(.vertical, 6)
            } footer: { Text("Battery counts only while not charging. iOS reports it in 5% steps, so it is a rough figure.") }
            Section("Games") {
                ForEach(rows) { row in line(row) }
                    .onDelete { offsets in offsets.map { rows[$0].id }.forEach { playtime.forget($0) } }
                if rows.isEmpty { Text("Play a game to see it here").foregroundStyle(.secondary) }
            }
            if !rows.isEmpty { Section { Button("Reset all playtime", role: .destructive) { confirming = true } } }
        }
        .navigationTitle("Playtime").navigationBarTitleDisplayMode(.inline)
        .onAppear { playtime.reload() }
        .alert("Reset all playtime?", isPresented: $confirming) {
            Button("Reset", role: .destructive) { playtime.forgetAll() }
            Button("Cancel", role: .cancel) {}
        }
    }
    private func value(_ title: String, _ seconds: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(StrataPlaytimeLog.text(seconds)).font(.title2.weight(.semibold))
        }
    }
    private func line(_ row: Row) -> some View {
        HStack(spacing: 12) {
            LiveBoardIconImage(app: row.app, dark: false).frame(width: 40, height: 40).strataIcon(radius: 9, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: names.name(row.app)).lineLimit(1)
                Text(Date(timeIntervalSince1970: row.last), style: .date).font(.caption).foregroundStyle(.secondary)
                if let used = playtime.log.battery?[row.id], used > 0 {
                    Label("\(Int(used.rounded()))% used" + (playtime.log.drain(row.id).map { " · \(Int($0.rounded()))% an hour" } ?? ""), systemImage: "battery.50")
                        .font(.caption).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 8)
            Text(StrataPlaytimeLog.text(row.seconds)).foregroundStyle(.secondary)
        }
    }
}

/// The most played games, or the last seven days.
struct StrataPlaytimeWidget: View {
    let week: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    let context: StrataWidgetContext
    @ObservedObject private var playtime = StrataPlaytime.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    private var small: Bool { size == .small }
    private var tall: Bool { size == .large || size == .extraLarge }
    private var top: [(app: LCAppModel, key: String, seconds: Double)] {
        let sorted = playtime.log.totals.sorted { $0.value > $1.value }
        let known = sorted.compactMap { item in context.apps[item.key].map { (app: $0, key: item.key, seconds: item.value) } }
        return Array(known.prefix(small ? 2 : tall ? 6 : 3))
    }
    var body: some View {
        let days = playtime.log.week()
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Playtime", systemImage: "clock.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                if !small { Spacer(); Text(StrataPlaytimeLog.text(days.reduce(0) { $0 + $1.seconds }) + " this week").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
            }
            if week { StrataWeekBars(week: days).frame(maxHeight: .infinity) } else { games }
        }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    @ViewBuilder private var games: some View {
        let top = top
        if top.isEmpty { Text("Play a game to see it here").font(.caption).frame(maxWidth: .infinity, maxHeight: .infinity) }
        ForEach(top, id: \.key) { item in
            HStack(spacing: 9) {
                LiveBoardIconImage(app: item.app, dark: context.dark).frame(width: 30, height: 30).strataIcon(radius: 7, size: 30)
                if !small { Text(verbatim: names.name(item.app)).font(.system(size: 14, weight: .medium)).lineLimit(1) }
                Spacer(minLength: 0)
                Text(StrataPlaytimeLog.text(item.seconds)).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }
}
