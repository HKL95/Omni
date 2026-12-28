import SwiftUI
import GameController

/// What a tile says about its page right now. The smallest tile has room for one short value, the largest for two lines.
struct StrataQuickFact: Equatable {
    /// One value for a tile as big as an icon: "5m", "6 d".
    var brief = ""
    var detail = ""
    /// Only on the big tiles.
    var more = ""
}

/// Everything is read together while Quick Settings is on screen, never in the background.
@MainActor final class StrataQuickFacts: ObservableObject {
    @Published private(set) var all: [String: StrataQuickFact] = [:]

    func follow(apps: Int) async {
        let saves = StrataSaves.shared
        if saves.ready, saves.rows.isEmpty, saves.busy == nil { saves.show() }
        while !Task.isCancelled {
            read(apps: apps)
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
    }
    func read(apps: Int) {
        var next = system().merging(playing()) { $1 }
        next.merge(looks()) { $1 }
        next["manage"] = count(apps, "app")
        if next != all { all = next }
    }
    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    private func count(_ number: Int, _ one: String, none: String = "None yet") -> StrataQuickFact {
        StrataQuickFact(brief: "\(number)", detail: number == 0 ? none : number == 1 ? "1 " + one : "\(number) \(one)s")
    }

    /// The last time saves or Omni itself went to the backup folder.
    static var lastBackup: Date? {
        let games = StrataSaves.shared.rows.compactMap { $0.report?.latest?.manifest.created }.max()
        return [games, StrataBackup.shared.on ? StrataBackup.shared.last : nil].compactMap { $0 }.max()
    }
    private func backup() -> StrataQuickFact {
        let saves = StrataSaves.shared, backup = StrataBackup.shared
        guard saves.ready else { return StrataQuickFact(brief: "Set up", detail: "Choose a folder") }
        if saves.busy != nil || backup.busy != nil { return StrataQuickFact(brief: "…", detail: "Backing up…") }
        if backup.on, backup.problem != nil { return StrataQuickFact(brief: "!", detail: "Backup needs a look") }
        let open = saves.rows.filter { ![.same, .none].contains($0.state) }.count, games = saves.rows.filter { $0.state != .none }.count
        let more = open > 0 ? "\(open) of \(games) saves not synced" : games > 0 ? (games == 1 ? "1 save synced" : "\(games) saves synced") : ""
        guard let last = Self.lastBackup else { return StrataQuickFact(brief: "Never", detail: "No backup yet", more: more) }
        return StrataQuickFact(brief: StrataAgo.short(last), detail: "Backed up " + StrataAgo.text(last), more: more)
    }
    private func system() -> [String: StrataQuickFact] {
        var next: [String: StrataQuickFact] = [:]
        let memory = StrataReading.read(.memory), storage = StrataReading.read(.storage)
        next["memory"] = StrataQuickFact(brief: memory.value, detail: memory.value + " free", more: StrataMemoryNotice.allowed ? "Extra memory is on" : "Extra memory is off")
        next["storage"] = StrataQuickFact(brief: storage.value, detail: storage.value + " free", more: storage.detail.replacingOccurrences(of: "free of", with: "of"))
        let refresh = StrataAutoRefresh.shared
        if let expiry = refresh.installedExpiry {
            let left = StrataAgo.left(expiry)
            next["refresh"] = StrataQuickFact(brief: left, detail: left == "Expired" ? left : left + " left", more: refresh.lastSuccess.map { "Refreshed " + StrataAgo.text($0) } ?? "")
        }
        let enabler = JITEnablerType(rawValue: defaults.integer(forKey: "LCJITEnablerType"))?.displayName.components(separatedBy: " (").first ?? ""
        next["jit"] = StrataQuickFact(brief: enabler.replacingOccurrences(of: " JIT", with: ""), detail: enabler)
        let frames = (try? JSONDecoder().decode([String: [String: String]].self, from: Data((defaults.string(forKey: "StrataFrameGenApps") ?? "{}").utf8))) ?? [:]
        let boosted = frames.values.filter { ($0["mode"] ?? "off") != "off" }.count
        next["framegen"] = boosted == 0 ? StrataQuickFact(brief: "Off", detail: "Off") : count(boosted, "game")
        let update = StrataUpdate.shared.found
        next["about"] = StrataQuickFact(brief: update == nil ? StrataVersion.marketing : "New", detail: update.map { $0.title + " is ready" } ?? StrataVersion.display, more: StrataVersion.channel)
        let tweaks = (try? FileManager.default.contentsOfDirectory(atPath: LCPath.tweakPath.path))?.filter { !$0.hasPrefix(".") && !$0.hasSuffix(".plist") }.count ?? 0
        next["tweaks"] = count(tweaks, "tweak", none: "None added")
        return next
    }
    private func playing() -> [String: StrataQuickFact] {
        var next: [String: StrataQuickFact] = ["saves": backup()]
        let log = StrataPlaytime.shared.log, week = log.week().reduce(0) { $0 + $1.seconds }
        let hours = Int(week / 3600), last = log.last.values.max().map { Date(timeIntervalSince1970: $0) }
        next["playtime"] = StrataQuickFact(brief: hours > 0 ? "\(hours) h" : "\(Int(week / 60)) min", detail: StrataPlaytimeLog.text(week) + " this week", more: last.map { "Last played " + StrataAgo.text($0) } ?? "")
        let windowed = UserDefaults.standard.bool(forKey: "LCLaunchInMultitaskMode")
        var running = 0
        if #available(iOS 16.0, *), MultitaskManager.isMultitasking() { running = MultitaskDockManager.shared.apps.count }
        let size = UserDefaults.standard.object(forKey: StrataWindowPlace.fullKey) as? Bool ?? true ? "Full screen" : "Smaller window"
        next["windows"] = StrataQuickFact(brief: windowed ? "On" : "Off", detail: windowed ? "On · " + size : "Off", more: running == 0 ? "" : running == 1 ? "1 game open" : "\(running) games open")
        let touch = defaults.string(forKey: StrataReturn.touchKey) ?? "three", combo = defaults.string(forKey: StrataReturn.comboKey) ?? "menuOptions"
        next["return"] = StrataQuickFact(detail: touch == "off" ? "" : StrataReturn.touchTitle(touch), more: combo == "off" ? "" : StrataReturn.comboTitle(combo))
        let pads = GCController.controllers().count
        next["together"] = pads == 0 ? StrataQuickFact(detail: "No controller") : count(pads, "controller")
        next["iphone"] = count(StrataPhoneApps.shared.models.count, "app", none: "None added")
        return next
    }
    private func looks() -> [String: StrataQuickFact] {
        var next: [String: StrataQuickFact] = [:]
        let mode = LiveBoardMode(rawValue: StrataInterfaceSplit.upright)?.title ?? ""
        next["interface"] = StrataQuickFact(detail: mode)
        next["customize"] = StrataQuickFact(detail: mode)
        next["background"] = StrataQuickFact(detail: StrataLooks.shared.common.style.title)
        next["icons"] = StrataQuickFact(detail: StrataIcons.shared.style.preset.title)
        let music = defaults.object(forKey: StrataGameSounds.enabledKey) as? Bool ?? true
        next["sound"] = StrataQuickFact(brief: music ? "On" : "Off", detail: music ? "Game music on" : "Game music off", more: music ? StrataNowPlaying.shared.title ?? "" : "")
        next["name"] = StrataQuickFact(detail: StrataName.shown(defaults.string(forKey: StrataHomeName.key) ?? ""))
        let library = LiveBoardSharedCategories.library(LiveBoardLibraryCache.decode(defaults.string(forKey: "LiveBoardModeLibraries") ?? "{}"), mode: "cinematic")
        next["categories"] = StrataQuickFact(brief: "\(library.categories.count)", detail: library.categories.count == 1 ? "1 category" : "\(library.categories.count) categories", more: library.hidden.isEmpty ? "" : "\(library.hidden.count) hidden")
        return next
    }

    /// What a switch adds to "On" where there is room.
    func note(_ id: String) -> String {
        switch id {
        case "autorefresh", "nightrefresh": return all["refresh"]?.detail ?? ""
        case "backup": return StrataBackup.shared.last.map { StrataAgo.text($0) } ?? ""
        case "saves": return StrataSaves.shared.rows.compactMap { $0.report?.latest?.manifest.created }.max().map { StrataAgo.text($0) } ?? ""
        case "windows": return UserDefaults.standard.object(forKey: StrataWindowPlace.fullKey) as? Bool ?? true ? "Full screen" : "Smaller"
        case "previews": return StrataNowPlaying.shared.title ?? ""
        case "overlay": return all["memory"]?.detail ?? ""
        case "playtime":
            let today = StrataPlaytime.shared.log.week().last?.seconds ?? 0
            return today >= 60 ? StrataPlaytimeLog.text(today) + " today" : ""
        default: return ""
        }
    }
}
