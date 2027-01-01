import SwiftUI

/// One of Omni's switches, for Quick Settings and the widgets of iOS Home. Each is the same setting as on its page.
struct StrataSwitch: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    let get: @MainActor () -> Bool
    let set: @MainActor (Bool) -> Void
}

@MainActor final class StrataSwitches: ObservableObject {
    static let shared = StrataSwitches()
    static let usual = ["previews", "sounds", "smart", "autorefresh"]
    let all: [StrataSwitch]
    /// Only what changed is drawn again.
    @Published private(set) var on: Set<String> = []
    private var waiting = false

    private init() {
        let shared = LCUtils.appGroupUserDefault, standard = UserDefaults.standard
        func plain(_ id: String, _ title: String, _ symbol: String, _ tint: Color, _ key: String, _ usual: Bool, _ store: UserDefaults = shared, then: @escaping @MainActor () -> Void = {}) -> StrataSwitch {
            StrataSwitch(id: id, title: title, symbol: symbol, tint: tint, get: { store.object(forKey: key) as? Bool ?? usual }, set: { store.set($0, forKey: key); then() })
        }
        let looks: [StrataSwitch] = [
            StrataSwitch(id: "smart", title: "Smart background", symbol: "sparkles", tint: .purple, get: { StrataLooks.shared.common.style == .smart }, set: { on in
                var next = StrataLooks.shared.common; next.style = on ? .smart : .artwork; StrataLooks.shared.set(next, for: nil)
            }),
            plain("dark", "Dark icons", "moon.fill", .indigo, "darkModeIcon", false),
            plain("large", "Large Home icons", "app.fill", .blue, "LiveBoardLargeIcons", false),
            plain("still", "Less motion", "figure.stand", .gray, "LiveBoardReduceMotion", false)
        ]
        let sounds: [StrataSwitch] = [
            plain("sounds", "Navigation sounds", "speaker.wave.2.fill", .orange, "LiveBoardConsoleSounds", true),
            plain("previews", "Game music", "music.note", .pink, StrataGameSounds.enabledKey, true) { if !(shared.object(forKey: StrataGameSounds.enabledKey) as? Bool ?? true) { StrataGameSounds.shared.stop() } },
            StrataSwitch(id: "always", title: "All sounds", symbol: "bell.fill", tint: .red, get: { !StrataAudio.muted }, set: { on in
                shared.set(!on, forKey: StrataAudio.silentKey); if !on { StrataGameSounds.shared.stop() }
            }),
            plain("musichome", "Music on Home", "music.note.house.fill", .pink, StrataMusic.homeKey, true),
            plain("musiconline", "Music online", "globe", .teal, StrataMusic.onlineKey, true),
            plain("shuffle", "Shuffle music", "shuffle", .purple, StrataMusic.shuffleKey, false)
        ]
        let playing: [StrataSwitch] = [
            plain("floating", "Floating controller", "drop.fill", .blue, "StrataSharedPad", false),
            plain("handle", "Game handle", "capsule.portrait.fill", .teal, "StrataPlayHandle", true),
            StrataSwitch(id: "coop", title: "Allow a friend’s phone", symbol: "person.2.fill", tint: .green, get: { shared.bool(forKey: StrataPadHost.onKey) }, set: { on in
                shared.set(on, forKey: StrataPadHost.onKey); if #available(iOS 16.0, *) { StrataPadHost.shared.apply() }
            }),
            StrataSwitch(id: "samepads", title: "Same controller layouts", symbol: "link", tint: .indigo, get: { StrataPads.same }, set: { StrataPads.same = $0 }),
            plain("windows", "Open in windows", "macwindow.on.rectangle", .teal, "LCLaunchInMultitaskMode", false, standard),
            plain("games", "Keep games open", "rectangle.stack.fill", .teal, "StrataSeamlessSwitching", true),
            plain("confirm", "Ask before closing", "questionmark.circle.fill", .orange, StrataReturn.confirmKey, true),
            plain("alive", "Keep app alive", "moon.zzz.fill", .mint, "StrataKeepGuestAlive", false),
            plain("reopen", "Reopen closed app", "arrow.uturn.backward", .green, "StrataResumeAfterSystemClose", false),
            plain("homebutton", "Home button returns", "house.fill", .indigo, StrataReturn.homeKey, true),
            plain("playtime", "Count playtime", "clock.fill", .cyan, StrataPlaytime.enabledKey, true),
            plain("overlay", "Memory overlay", "gauge.with.needle", .green, StrataMemoryOverlay.key, false) { StrataMemoryOverlay.shared.apply() }
        ]
        let system: [StrataSwitch] = [
            plain("autorefresh", "Auto Refresh", "arrow.triangle.2.circlepath", .cyan, StrataAutoRefresh.enabledKey, true) { StrataAutoRefresh.shared.settingsChanged() },
            plain("nightrefresh", "Background refresh", "moon.stars.fill", .indigo, StrataAutoRefresh.backgroundKey, true) { StrataAutoRefresh.shared.settingsChanged() },
            plain("cellular", "Refresh on mobile data", "antenna.radiowaves.left.and.right", .green, StrataAutoRefresh.cellularKey, false),
            StrataSwitch(id: "backup", title: "Back up settings", symbol: "externaldrive.fill", tint: .blue, get: { StrataBackup.shared.on }, set: { StrataBackup.shared.turn($0) }),
            plain("saves", "Sync game saves", "icloud.fill", .blue, StrataSaves.autoKey, true),
            plain("updates", "Look for updates", "square.and.arrow.down.fill", .gray, StrataUpdate.onKey, true)
        ]
        all = looks + sounds + playing + system
        read()
        // Any page may change a setting; several changes together are read once.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            Task { @MainActor in StrataSwitches.shared.later() }
        }
    }
    private func later() {
        guard !waiting else { return }
        waiting = true
        Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            waiting = false; read()
        }
    }
    private func read() {
        let now = Set(all.filter { $0.get() }.map(\.id))
        if now != on { on = now }
    }
    func find(_ id: String?) -> StrataSwitch? { id.flatMap { id in all.first { $0.id == id } } }
    func turn(_ id: String, _ value: Bool) {
        guard let item = find(id) else { return }
        item.set(value); read()
    }
    func flip(_ id: String) { turn(id, !on.contains(id)) }
}

/// A switch as a widget: the whole tile lights up while it is on.
struct StrataSwitchWidget: View {
    let id: String?
    let size: LiveBoardHomeLayout.Widget.Size
    @ObservedObject private var switches = StrataSwitches.shared
    var body: some View {
        let item = switches.find(id), on = item.map { switches.on.contains($0.id) } ?? false
        layout(item, on)
            .foregroundStyle(.white.opacity(on ? 1 : 0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if let item, on { LinearGradient(colors: [item.tint, item.tint.opacity(0.72)], startPoint: .top, endPoint: .bottom) } }
            .animation(.easeOut(duration: 0.18), value: on)
            .accessibilityElement(children: .ignore).accessibilityLabel(item?.title ?? "Switch").accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isButton)
    }
    private func sign(_ item: StrataSwitch?, _ side: CGFloat) -> some View {
        Image(systemName: item?.symbol ?? "switch.2").font(.system(size: side, weight: .semibold))
    }
    @ViewBuilder private func layout(_ item: StrataSwitch?, _ on: Bool) -> some View {
        switch size {
        case .mini: sign(item, 27)
        case .wide:
            HStack(spacing: 11) {
                sign(item, 23).frame(minWidth: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item?.title ?? "Choose a switch").font(.system(size: 14, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    if item != nil { Text(on ? "On" : "Off").font(.system(size: 11, weight: .medium)).opacity(0.75) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12)
        case .upright:
            VStack(spacing: 6) {
                sign(item, 25); Spacer(minLength: 0)
                Text(item?.title ?? "Switch").font(.system(size: 10, weight: .medium)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7)
                Text(on ? "On" : "Off").font(.system(size: 14, weight: .bold, design: .rounded))
            }.padding(.horizontal, 6).padding(.vertical, 13)
        default:
            VStack(alignment: .leading, spacing: 3) {
                sign(item, 34); Spacer(minLength: 0)
                Text(item?.title ?? "Choose a switch").font(.system(size: 17, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                if item != nil { Text(on ? "On" : "Off").font(.system(size: 13, weight: .medium)).opacity(0.75) }
            }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// Several switches together, chosen by the user.
struct StrataControlsWidget: View {
    let option: String?
    let names: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    @ObservedObject private var switches = StrataSwitches.shared
    static func room(_ size: LiveBoardHomeLayout.Widget.Size) -> Int { size == .small ? 4 : size == .medium ? 8 : size == .large ? 16 : 24 }
    static func ids(_ option: String?) -> [String] { option.map { $0.split(separator: ",").map(String.init) } ?? StrataSwitches.usual + ["dark", "games", "windows"] }
    var body: some View {
        let items = Self.ids(option).compactMap { switches.find($0) }.prefix(Self.room(size))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: size == .small ? 2 : 4)
        LazyVGrid(columns: columns, spacing: 8) { ForEach(Array(items)) { item in button(item) } }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if items.isEmpty { Text("Hold to choose switches").font(.caption) } }
    }
    private func button(_ item: StrataSwitch) -> some View {
        let on = switches.on.contains(item.id)
        return Button { switches.flip(item.id) } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol).font(.system(size: 17, weight: .semibold)).frame(width: 42, height: 42)
                    .background(on ? item.tint : .white.opacity(0.16), in: Circle())
                if names { Text(item.title).font(.system(size: 9.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65) }
            }.frame(maxWidth: .infinity).opacity(on ? 1 : 0.8).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(item.title.ui).accessibilityValue(on ? "On" : "Off")
    }
}
