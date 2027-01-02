import SwiftUI

/// The round buttons of an interface: which show, and in what order.
enum StrataDockButton: String, CaseIterable, Identifiable {
    case liveboard, layout, settings, interface, add, design, app, together, saves, playtime
    var id: String { rawValue }
    var title: String {
        switch self {
        case .liveboard: return "LiveBoard"
        case .layout: return "Layout"
        case .settings: return "Settings"
        case .interface: return "Choose Interface"
        case .add: return "Add Game"
        case .design: return "Game Config"
        case .app: return "App Settings"
        case .together: return "Play Together"
        case .saves: return "Backup & Saves"
        case .playtime: return "Playtime"
        }
    }
    /// The Settings page it opens, if it is one.
    var page: String? {
        switch self {
        case .together, .saves, .playtime: return rawValue
        default: return nil
        }
    }
    var symbol: String {
        switch self {
        case .liveboard: return "square.grid.2x2"
        case .layout: return "rectangle.3.group"
        case .settings: return "gearshape"
        case .interface: return "square.grid.3x3"
        case .add: return "plus.circle"
        case .design: return "paintpalette"
        case .app: return "slider.horizontal.3"
        case .together: return "person.2"
        case .saves: return "externaldrive"
        case .playtime: return "clock"
        }
    }
    var filled: String { self == .app || self == .layout ? symbol : symbol + ".fill" }
    var tint: Color {
        switch self {
        case .liveboard: return .red
        case .layout: return .purple
        case .settings: return Color(white: 0.8)
        case .interface: return .teal
        case .add: return .green
        case .design: return .blue
        case .app: return .orange
        case .together: return .yellow
        case .saves: return .mint
        case .playtime: return .cyan
        }
    }

    // MARK: Saved choices
    static let key = "StrataButtons"
    static let everywhere = "all"
    static let usual: [StrataDockButton] = [.liveboard, .layout, .settings]
    static func decode(_ text: String) -> [String: [String]] { (try? JSONDecoder().decode([String: [String]].self, from: Data(text.utf8))) ?? [:] }
    static func encode(_ all: [String: [String]]) -> String { (try? JSONEncoder().encode(all)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    /// More than this crowds the interface; Cinematic and Big Picture share the line with Library, Favorites and search.
    static let most = 5
    static func most(_ mode: String) -> Int { mode == "cinematic" || mode == "bigPicture" ? 4 : most }
    /// An interface's own buttons, or the shared ones. Layout always stays: it leads back here.
    static func shown(_ text: String, mode: String) -> [StrataDockButton] {
        let all = decode(text)
        guard let names = all[mode] ?? all[everywhere] else { return usual }
        var seen: Set<StrataDockButton> = []
        var list = names.compactMap { StrataDockButton(rawValue: $0) }.filter { seen.insert($0).inserted }
        let most = most(mode)
        if list.count > most { list = Array(list.prefix(most)) }
        if !list.contains(.layout) { list = Array(list.prefix(most - 1)) + [.layout] }
        return list
    }
}

struct StrataDockEditor: View {
    @AppStorage(StrataDockButton.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    @State private var place = StrataDockButton.everywhere
    private var own: Bool { StrataDockButton.decode(saved)[place] != nil }
    private var shown: [StrataDockButton] { StrataDockButton.shown(saved, mode: place) }
    private var places: [String] { [StrataDockButton.everywhere] + LiveBoardMode.allCases.filter { $0 != .ios }.map(\.rawValue) }
    var body: some View {
        List {
            Section { preview.listRowInsets(EdgeInsets()) }
            Section {
                StrataPicker("For", selection: $place, options: places) { LiveBoardMode(rawValue: $0)?.title ?? "All interfaces" }
                if place != StrataDockButton.everywhere {
                    Toggle("Its own buttons", isOn: Binding(get: { own }, set: { on in
                        var all = StrataDockButton.decode(saved)
                        all[place] = on ? shown.map(\.rawValue) : nil
                        saved = StrataDockButton.encode(all)
                    }))
                }
            }
            if place == StrataDockButton.everywhere || own {
                Section {
                    ForEach(Array(shown.enumerated()), id: \.element) { index, button in row(button, index: index) }
                } header: { Text("Shown · \(shown.count) of \(StrataDockButton.most(place))") } footer: {
                    if place == StrataDockButton.everywhere, shown.count > StrataDockButton.most("cinematic") { Text("Cinematic and Big Picture have room for 4.") }
                }
                let rest = StrataDockButton.allCases.filter { !shown.contains($0) }
                if !rest.isEmpty {
                    let full = shown.count >= StrataDockButton.most(place)
                    Section(full ? "Remove one to add another" : "More") {
                        ForEach(rest) { button in
                            Button { store(shown + [button]) } label: {
                                HStack { Label(button.title, systemImage: button.symbol); Spacer(); Image(systemName: "plus.circle.fill").foregroundStyle(full ? Color.gray.opacity(0.4) : .green) }.contentShape(Rectangle())
                            }.buttonStyle(.strataPlain).disabled(full).accessibilityLabel(("Add " + button.title).ui)
                        }
                    }
                }
                if place == StrataDockButton.everywhere, shown != StrataDockButton.usual { Section { Button("Reset") { store(StrataDockButton.usual) } } }
            }
        }.navigationTitle("Buttons").navigationBarTitleDisplayMode(.inline)
    }
    /// The buttons as they stand in a corner of the chosen interface.
    private var preview: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(colors: [Color(red: 0.14, green: 0.2, blue: 0.42), Color(red: 0.04, green: 0.04, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<4, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(index == 0 ? 0.3 : 0.12)).frame(width: index == 0 ? 58 : 46, height: index == 0 ? 58 : 46)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(16)
            HStack(spacing: 10) {
                ForEach(shown) { button in
                    Image(systemName: button.filled).font(.system(size: 16, weight: .semibold)).foregroundStyle(button.tint)
                        .frame(width: 40, height: 40).background(.black.opacity(0.4), in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                }
            }.padding(14)
        }
        .frame(height: 150)
        .animation(.easeInOut(duration: 0.25), value: shown.map(\.rawValue))
        .accessibilityElement(children: .ignore).accessibilityLabel("Preview: " + shown.map(\.title).joined(separator: ", "))
    }
    private func row(_ button: StrataDockButton, index: Int) -> some View {
        HStack(spacing: 14) {
            Label(button.title, systemImage: button.symbol)
            Spacer(minLength: 0)
            Button { move(index, -1) } label: { Image(systemName: "chevron.up").frame(width: 30, height: 30).contentShape(Rectangle()) }.disabled(index == 0).accessibilityLabel("Move \(button.title) up")
            Button { move(index, 1) } label: { Image(systemName: "chevron.down").frame(width: 30, height: 30).contentShape(Rectangle()) }.disabled(index == shown.count - 1).accessibilityLabel("Move \(button.title) down")
            Button { store(shown.filter { $0 != button }) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(button == .layout ? Color.gray.opacity(0.4) : .red).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .disabled(button == .layout).accessibilityLabel(("Remove " + button.title).ui)
        }.buttonStyle(.strataPlain)
    }
    private func move(_ index: Int, _ step: Int) {
        var list = shown
        guard list.indices.contains(index), list.indices.contains(index + step) else { return }
        list.swapAt(index, index + step); store(list)
    }
    private func store(_ list: [StrataDockButton]) {
        var all = StrataDockButton.decode(saved)
        all[place] = list.map(\.rawValue)
        withAnimation { saved = StrataDockButton.encode(all) }
    }
}

// MARK: About the selected game

/// Small signs about a game: size, saves, controller, JIT and what plays.
struct StrataGameTags: View {
    let app: LCAppModel
    @ObservedObject private var sizes = StrataGameSizes.shared
    @ObservedObject private var saves = StrataSaves.shared
    @ObservedObject private var music = StrataNowPlaying.shared
    /// The game found to have an on-screen controller. Its key, so another game never shows its sign.
    @State private var padKey: String?
    private var key: String { liveBoardAppKey(app) }
    private var backup: Date? { saves.rows.filter { liveBoardAppKey($0.app) == key }.compactMap { $0.report?.backups.map(\.manifest.created).max() }.max() }
    var body: some View {
        HStack(spacing: 6) {
            if let size = sizes.sizes[key], size > 0 {
                tag("internaldrive.fill", ByteCountFormatter.string(fromByteCount: size, countStyle: .file), tint: .cyan, spoken: "Size")
            }
            if let backup { tag("arrow.up.doc.fill", Self.ago(backup), tint: .green, spoken: "Saves backed up") }
            if padKey == key { tag("gamecontroller.fill", nil, tint: .purple, spoken: "In-game controller") }
            StrataPerformanceIcons(app: app)
            if let title = music.title { tag("music.note", title, tint: .pink, spoken: "Playing").layoutPriority(-1) }
        }
        .animation(.easeOut(duration: 0.2), value: music.title)
        .task(id: key) {
            padKey = StrataPads.load(key)?.on == true ? key : nil
            // Only once the selection rests.
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { sizes.measure([app]) }
        }
    }
    private func tag(_ symbol: String, _ text: String?, tint: Color, spoken: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
            if let text { Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1) }
        }
        .padding(.horizontal, 8).frame(height: 22)
        .background(Color.black.opacity(0.3), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .accessibilityElement(children: .ignore).accessibilityLabel(text.map { spoken + " " + $0 } ?? spoken)
    }
    private static func ago(_ date: Date) -> String {
        let minutes = Int(max(0, Date().timeIntervalSince(date)) / 60)
        return minutes < 60 ? "\(max(1, minutes))m" : minutes < 1440 ? "\(minutes / 60)h" : "\(minutes / 1440)d"
    }
}
