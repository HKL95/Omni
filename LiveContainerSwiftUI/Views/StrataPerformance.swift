import Combine
import SwiftUI

/// What is on for one game, in one place: the Performance page, the icons beside its facts and the launch read it here.
@MainActor enum StrataPerformance {
    enum Kind: String, CaseIterable, Identifiable {
        case gameMode, frames, jit, helpers, hud
        var id: String { rawValue }
        var title: String {
            switch self {
            case .gameMode: return "Game Mode"
            case .frames: return "Frame Generation"
            case .jit: return "JIT"
            case .helpers: return "Extra memory"
            case .hud: return "Metal HUD"
            }
        }
        var symbol: String {
            switch self {
            case .gameMode: return "flag.checkered"
            case .frames: return "square.3.layers.3d"
            case .jit: return "bolt.fill"
            case .helpers: return "memorychip"
            case .hud: return "chart.bar.fill"
            }
        }
        var tint: Color {
            switch self {
            case .gameMode: return .green
            case .frames: return .purple
            case .jit: return .yellow
            case .helpers: return .mint
            case .hud: return .orange
            }
        }
    }
    static let framesKey = "StrataFrameGenApps", modeKey = "StrataNoGameMode", hudKey = "StrataMetalHUDOn", toolsKey = "StrataToolsInCopy"
    private static var store: UserDefaults { LCUtils.appGroupUserDefault }

    /// Web and iPhone apps run outside Omni, and SideStore and Settings aren't games.
    static func supports(_ app: LCAppModel) -> Bool { StrataPads.supports(app) }
    static func isOn(_ kind: Kind, _ app: LCAppModel) -> Bool {
        switch kind {
        case .gameMode: return modeAvailable && !opensInCopy(app)
        case .frames: return !["off", "benchmark"].contains(frames(app)["mode"] ?? "off")
        case .jit: return app.uiIsJITNeeded || app.uiIs32bit
        case .helpers: return app.uiHelperProcessesSupport && !app.uiIs32bit
        case .hud: return flags(hudKey)[liveBoardAppKey(app)] == true
        }
    }
    static func set(_ kind: Kind, _ on: Bool, _ app: LCAppModel) {
        let key = liveBoardAppKey(app)
        switch kind {
        case .gameMode: var all = flags(modeKey); all[key] = !on; store.set(all, forKey: modeKey)
        case .frames:
            var all = allFrames, mine = all[key] ?? [:]
            if on { mine["mode"] = mine["last"] ?? "4x" } else { mine["last"] = mine["mode"].flatMap { ["2x", "3x", "4x"].contains($0) ? $0 : nil }; mine["mode"] = "off" }
            all[key] = mine; allFrames = all
        case .jit: app.uiIsJITNeeded = on
        case .helpers: app.uiHelperProcessesSupport = on
        case .hud: var all = flags(hudKey); all[key] = on ? true : nil; store.set(all, forKey: hudKey)
        }
    }
    private static func flags(_ key: String) -> [String: Bool] { store.dictionary(forKey: key) as? [String: Bool] ?? [:] }
    static var allFrames: [String: [String: String]] {
        get { (try? JSONDecoder().decode([String: [String: String]].self, from: Data((store.string(forKey: framesKey) ?? "{}").utf8))) ?? [:] }
        set { if let data = try? JSONEncoder().encode(newValue), let text = String(data: data, encoding: .utf8) { store.set(text, forKey: framesKey) } }
    }
    static func frames(_ app: LCAppModel) -> [String: String] { allFrames[liveBoardAppKey(app)] ?? [:] }

    // MARK: Game Mode
    // iOS gives Game Mode to an installed app, so inside Omni it is on for every game or for none. A game stays out of it
    // only in a second copy of Omni that was installed without Game Mode.

    static var modeAvailable: Bool { if #available(iOS 18.0, *) { return true } else { return false } }
    static var hasCopy: Bool {
        guard UserDefaults.lcAppUrlScheme().lowercased() == "livecontainer" else { return false }
        var found = false
        LCUtils.forEachInstalledLC(isFree: false) { _, stop in found = true; stop = true }
        return found
    }
    static func canLeaveMode(_ app: LCAppModel) -> Bool { app.uiIsShared && !app.uiIsJITNeeded && !app.uiIs32bit && hasCopy }
    /// Chosen for this game; before that, what "Open Tools in the copy" said.
    static func opensInCopy(_ app: LCAppModel) -> Bool {
        let key = liveBoardAppKey(app)
        let off = flags(modeKey)[key] ?? (store.bool(forKey: toolsKey) && LiveBoardSharedCategories.category(forKey: key) == "Tools")
        return off && canLeaveMode(app)
    }
}

/// Performance: one switch for each thing. Opened from a game's menu, above Game Config.
struct StrataPerformanceView: View {
    @ObservedObject var app: LCAppModel
    @State private var revision = 0
    var body: some View {
        Form {
            Section {
                if StrataPerformance.modeAvailable { row(.gameMode, modeNote).disabled(!StrataPerformance.canLeaveMode(app)) }
                row(.frames, "More frames in Metal games · beta")
                row(.jit, "For emulators and games that need it").disabled(app.uiIs32bit)
                row(.helpers, "For games that borrow memory. Runs inside Omni, full screen; returning closes the game").disabled(app.uiIs32bit)
                row(.hud, "Apple's own display of frame rate and memory")
            } footer: { Text("Changes count from the next time the game opens.") }
            if StrataNXLanding.find(app) != nil {
                Section {
                    NavigationLink { StrataNXGameSheetPage(app: app) } label: { Label("Environment Setup", systemImage: "slider.horizontal.3") }
                } footer: { Text("Cool, Balanced or Sharp, and the game’s own settings.") }
            }
            if StrataPerformance.isOn(.frames, app) {
                Section { NavigationLink { StrataFrameGenAppOptions(app: app) } label: { Text("Frame generation options") } }
            }
        }.navigationTitle("Performance").navigationBarTitleDisplayMode(.inline)
    }
    private var modeNote: String {
        if StrataPerformance.opensInCopy(app) { return "Off: opens in the second copy of Omni" }
        return StrataPerformance.canLeaveMode(app) ? "iOS starts it when the game is full screen" : "iOS gives it to all of Omni. To turn it off for one game, share the app and install a second copy of Omni"
    }
    private func row(_ kind: StrataPerformance.Kind, _ note: String) -> some View {
        _ = revision
        return Toggle(isOn: Binding(get: { StrataPerformance.isOn(kind, app) }, set: { StrataPerformance.set(kind, $0, app); revision += 1 })) {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(kind.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) { Text(kind.title); Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }.accessibilityIdentifier("performance." + kind.rawValue)
    }
}

/// What is on for the selected game, as one badge among its facts.
struct StrataPerformanceIcons: View {
    @ObservedObject var app: LCAppModel
    @AppStorage(StrataPerformance.framesKey, store: LCUtils.appGroupUserDefault) private var frames = "{}"
    @State private var changes = 0
    var body: some View {
        // Read for the game shown now, every time. A kept copy showed the badge of the game selected before.
        _ = (frames, changes)
        let count = StrataPerformance.supports(app) ? StrataPerformance.Kind.allCases.filter { StrataPerformance.isOn($0, app) }.count : 0
        return Group {
            if count > 0 { StrataPerformanceBadge(count: count) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: LCUtils.appGroupUserDefault).receive(on: DispatchQueue.main)) { _ in changes &+= 1 }
    }
}

/// One badge for all the performance settings that are on. The more are on, the faster the ring turns, the quicker it beats,
/// the more its colour moves from cyan towards red, and the more of the ring is lit.
struct StrataPerformanceBadge: View {
    let count: Int
    /// Nothing moves behind a game.
    @ObservedObject private var screen = StrataPlayScreen.shared
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: screen.busy || screen.full)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let level = Double(min(5, max(0, count))) / 5
            // One setting beats every 1.3 s, five every 0.44 s.
            let beat = 2.4 / (1 + 0.8 * Double(count))
            let pulse = 0.5 + 0.5 * sin(2 * Double.pi * time / beat)
            let spin = (time * (20 + 40 * level)).truncatingRemainder(dividingBy: 360)
            let hue = max(0, 0.5 - 0.12 * Double(max(0, count - 1)))
            let first = Color(hue: hue, saturation: 0.85, brightness: 1)
            let second = Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.85, brightness: 1)
            ZStack {
                Circle().fill(Color.black.opacity(0.4))
                Circle().trim(from: 0, to: max(0.2, level))
                    .stroke(AngularGradient(colors: [first, second, first], center: .center), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(spin))
                Image(systemName: "bolt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(first)
            }
            .frame(width: 24, height: 24)
            .scaleEffect(1 + 0.08 * pulse)
            .shadow(color: first.opacity(0.25 + 0.5 * level * pulse), radius: 2 + 5 * level * pulse)
        }
        .accessibilityLabel("\(count) performance setting\(count == 1 ? "" : "s") on")
    }
}
