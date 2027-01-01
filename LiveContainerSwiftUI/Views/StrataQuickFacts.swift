import GameController
import SwiftUI

/// What a Quick Settings tile says besides its name. A small tile has room for `value`, a medium one for `line`,
/// and a big one adds `more`. A page with nothing worth telling stays quiet.
struct StrataQuickFact {
    var value = "", line = "", more = ""
    var warns = false
}

@MainActor enum StrataQuickFacts {
    private static var store: UserDefaults { LCUtils.appGroupUserDefault }
    private static func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number) " + (number == 1 ? one : many) }

    static func fact(_ id: String, apps: [LCAppModel]) -> StrataQuickFact {
        switch id {
        case "saves": return saves
        case "refresh": return refresh
        case "playtime": return playtime
        case "controllers":
            let real = GCController.controllers().filter { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
            return real.isEmpty ? .init(line: "None connected") : .init(value: "\(real.count)", line: count(real.count, "controller", "controllers"), more: real.compactMap { $0.vendorName }.joined(separator: ", "))
        case "coop":
            if #available(iOS 16.0, *) {
                if StrataPadHost.shared.linked { return .init(value: "On", line: StrataPadHost.shared.linkedName + " is playing") }
                let paired = StrataPadStore.trusted().count
                return paired == 0 ? .init(line: "Not paired yet") : .init(value: "\(paired)", line: count(paired, "paired phone", "paired phones"))
            }
            return .init()
        case "storage":
            let reading = StrataReading.read(.storage)
            return reading.value == "—" ? .init() : .init(value: reading.value, line: reading.value + " free", more: "\(Int((reading.part * 100).rounded()))% used", warns: reading.part > 0.95)
        case "memory":
            let reading = StrataReading.read(.memory), allowed = StrataMemoryNotice.allowed
            return reading.value == "—" ? .init() : .init(value: reading.value, line: reading.value + " free now", more: allowed ? "Extra memory is on" : "Extra memory is off", warns: !allowed)
        case "jit":
            let name = JITEnablerType(rawValue: store.integer(forKey: "LCJITEnablerType"))?.displayName ?? ""
            let needs = apps.filter { $0.uiIsJITNeeded }.count
            return .init(line: name, more: needs == 0 ? "" : count(needs, "game uses it", "games use it"))
        case "language": return .init(line: StrataLanguageChoice.current.name)
        case "about":
            if let found = StrataUpdate.shared.found {
                let next = found.title.replacingOccurrences(of: "Omni ", with: "")
                return .init(value: next.split(separator: " ").first.map(String.init) ?? "New", line: "Update to " + next, more: "You have " + StrataVersion.display, warns: true)
            }
            return .init(value: StrataVersion.marketing, line: StrataVersion.display, more: StrataVersion.channel)
        case "manage":
            let shared = apps.filter { $0.uiIsShared }.count
            return .init(value: "\(apps.count)", line: count(apps.count, "game", "games"), more: shared == 0 ? "" : "\(shared) shared")
        case "iphone":
            let added = StrataPhoneApps.shared.models.count
            return added == 0 ? .init() : .init(value: "\(added)", line: count(added, "app added", "apps added"))
        case "categories":
            let hidden = apps.filter { $0.uiIsHidden }.count
            return hidden == 0 ? .init() : .init(value: "\(hidden)", line: count(hidden, "game hidden", "games hidden"))
        case "return":
            let touch = StrataReturn.touchTitle(store.string(forKey: StrataReturn.touchKey) ?? "")
            return .init(line: touch, more: "Controller: " + StrataReturn.comboTitle(store.string(forKey: StrataReturn.comboKey) ?? ""))
        case "windows":
            let window = UserDefaults.standard.bool(forKey: "LCLaunchInMultitaskMode")
            return .init(line: window ? "In a window" : "Full screen", more: LCUtils.appGroupUserDefault.object(forKey: "StrataPlayHandle") as? Bool ?? true ? "Guide handle is on" : "Guide handle is off")
        case StrataCustomizePage.interface.rawValue:
            func name(_ id: String?) -> String? { id.flatMap(LiveBoardMode.init(rawValue:))?.title }
            let upright = name(StrataInterfaceSplit.upright) ?? "", sideways = name(StrataInterfaceSplit.sideways) ?? upright
            return .init(line: upright, more: sideways == upright ? "" : "Landscape: " + sideways)
        case StrataCustomizePage.background.rawValue: return .init(line: StrataLooks.shared.common.style.title)
        case StrataCustomizePage.sound.rawValue:
            let on = store.object(forKey: StrataGameSounds.enabledKey) as? Bool ?? true
            return .init(line: on ? "Game music on" : "Game music off", more: StrataNowPlaying.shared.title ?? "")
        case StrataCustomizePage.name.rawValue:
            let name = StrataHomeName.decode(store.string(forKey: StrataHomeName.key) ?? "")
            return name.text.isEmpty ? .init(line: "Not set") : .init(line: name.text, more: name.on.count == 1 ? name.on[0].title + " style" : name.on.map(\.title).joined(separator: " + "))
        default: return .init()
        }
    }

    static var saves: StrataQuickFact {
        let saves = StrataSaves.shared, backup = StrataBackup.shared
        guard saves.ready else { return .init(value: "Set up", line: "Choose a folder", warns: true) }
        let open = saves.rows.filter { $0.state != .same && $0.state != .none }.count
        let last = backup.last
        let when = last.map { "Backed up " + StrataAgo.ago($0) } ?? (backup.on ? "Not backed up yet" : "Game saves only")
        if backup.busy != nil { return .init(value: "…", line: "Backing up…") }
        if backup.problem != nil { return .init(value: "Check", line: "Backup didn’t finish", more: when, warns: true) }
        if backup.other != nil { return .init(value: "Choose", line: "Another backup was found", warns: true) }
        if open > 0 { return .init(value: last.map { StrataAgo.short($0) } ?? "\(open) open", line: count(open, "save to sync", "saves to sync"), more: when, warns: true) }
        return .init(value: last.map { StrataAgo.short($0) } ?? "", line: when, more: saves.rows.isEmpty ? "" : "Game saves are in step")
    }
    private static var refresh: StrataQuickFact {
        let refresh = StrataAutoRefresh.shared
        if refresh.busy { return .init(value: "…", line: "Refreshing…") }
        guard let expiry = refresh.installedExpiry else { return .init() }
        let left = StrataAgo.left(expiry), soon = expiry.timeIntervalSinceNow < 2 * 86_400
        return .init(value: left, line: left == "Expired" ? left : left + " left", more: refresh.lastSuccess.map { "Refreshed " + StrataAgo.ago($0) } ?? "", warns: soon)
    }
    private static var playtime: StrataQuickFact {
        let log = StrataPlaytime.shared.log, week = log.week().reduce(0) { $0 + $1.seconds }, days = log.streak(today: Date())
        guard week >= 60 else { return .init(line: "Nothing this week") }
        return .init(value: StrataAgo.short(week), line: StrataAgo.short(week) + " this week", more: days > 1 ? "\(days) days in a row" : "")
    }
}
