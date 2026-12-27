import SwiftUI
import UniformTypeIdentifiers

/// Something a Quick Settings tile can show: a page, a switch, a live reading or the interfaces.
struct StrataQuickItem: Identifiable {
    enum Kind { case page(() -> Void), toggle(Binding<Bool>), widget(LiveBoardHomeLayout.Widget.Kind, () -> Void) }
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    var detail = ""
    let kind: Kind
    var isWidget: Bool { if case .widget = kind { return true }; return false }
    var isOn: Bool? { if case .toggle(let value) = kind { return value.wrappedValue }; return nil }
    /// Live readings need room; everything else fits any size.
    var sizes: [StrataQuickTile.Size] { isWidget ? [.square, .large] : StrataQuickTile.Size.allCases }
    var group: String {
        switch kind { case .page: return "Open a page"; case .toggle: return "Switches"; case .widget: return "Live" }
    }
}

struct StrataQuickSettings: View {
    let pages: [StrataQuickItem]
    let openInterface: () -> Void
    /// Opens a settings page by its id, for the live tiles.
    let open: (String) -> Void
    var editing = false
    @AppStorage("StrataQuickSettings", store: LCUtils.appGroupUserDefault) private var saved = ""
    @AppStorage(StrataExternalDisplay.key, store: LCUtils.appGroupUserDefault) private var external = true
    @AppStorage("StrataSeamlessSwitching", store: LCUtils.appGroupUserDefault) private var keepsGames = true
    @AppStorage("StrataKeepGuestAlive", store: LCUtils.appGroupUserDefault) private var keepAlive = false
    @AppStorage("StrataResumeAfterSystemClose", store: LCUtils.appGroupUserDefault) private var reopen = false
    @AppStorage(StrataMemoryOverlay.key, store: LCUtils.appGroupUserDefault) private var overlay = false
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var previews = true
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var followsSilent = false
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkIcons = false
    @ObservedObject private var looks = StrataLooks.shared
    @State private var dragged: String?
    @State private var chosen: StrataQuickTile?
    @State private var adding = false
    private let unit: CGFloat = 76, gap: CGFloat = 10

    private var layout: StrataQuickLayout { StrataQuickLayout.decode(saved) }
    private func change(_ action: (inout StrataQuickLayout) -> Void) {
        var next = layout; action(&next)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { saved = next.encoded }
    }
    private func toggle(_ id: String, _ title: String, _ symbol: String, _ tint: Color, _ value: Binding<Bool>) -> StrataQuickItem {
        StrataQuickItem(id: "toggle." + id, title: title, symbol: symbol, tint: tint, detail: value.wrappedValue ? "On" : "Off", kind: .toggle(value))
    }
    private var switches: [StrataQuickItem] {
        let smart = Binding<Bool>(get: { looks.common.style == .smart }, set: { on in var next = looks.common; next.style = on ? .smart : .artwork; looks.set(next, for: nil) })
        let display = Binding<Bool>(get: { external }, set: { external = $0; StrataExternalDisplay.shared.settingChanged() })
        let memory = Binding<Bool>(get: { overlay }, set: { overlay = $0; StrataMemoryOverlay.shared.apply() })
        let always = Binding<Bool>(get: { !followsSilent }, set: { followsSilent = !$0 })
        return [toggle("external", "External display", "tv", .blue, display),
                toggle("smart", "Smart background", "sparkles", .purple, smart),
                toggle("sounds", "Navigation sounds", "speaker.wave.2.fill", .orange, $sounds),
                toggle("previews", "Game previews", "music.note", .pink, $previews),
                toggle("always", "Always play sound", "bell.fill", .red, always),
                toggle("dark", "Dark icons", "moon.fill", .indigo, $darkIcons),
                toggle("games", "Keep games open", "rectangle.stack.fill", .teal, $keepsGames),
                toggle("alive", "Keep app alive", "moon.zzz.fill", .mint, $keepAlive),
                toggle("reopen", "Reopen closed app", "arrow.uturn.backward", .green, $reopen),
                toggle("overlay", "Memory overlay", "gauge.with.needle", .green, memory)]
    }
    private var live: [StrataQuickItem] {
        func item(_ kind: LiveBoardHomeLayout.Widget.Kind, _ tint: Color, _ action: @escaping () -> Void) -> StrataQuickItem {
            StrataQuickItem(id: "gauge." + kind.rawValue, title: kind.title, symbol: kind.symbol, tint: tint, detail: kind.detail, kind: .widget(kind, action))
        }
        return [item(.memory, .green) { open("memory") }, item(.storage, .gray) { open("storage") }, item(.refresh, .cyan) { open("refresh") },
                item(.battery, .green) {}, item(.interface, .indigo, openInterface), item(.clock, .orange) {}, item(.calendar, .red) {}]
    }
    private var items: [StrataQuickItem] { pages + switches + live }

    var body: some View {
        let all = items
        let map = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tiles = layout.tiles.filter { map[$0.item] != nil }
        if editing {
            ScrollView {
                VStack(spacing: 18) {
                    grid(tiles, map)
                    Text("Tap a tile for its size, colour and style. Drag to move it.").font(.footnote).foregroundStyle(.secondary)
                    Button { adding = true } label: { Label("Add Tile", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 48).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                        .buttonStyle(.strataPlain).accessibilityIdentifier("quick.add")
                    Button("Reset to standard", role: .destructive) { change { $0 = .standard } }.buttonStyle(.strataDefault)
                }.padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Quick Settings").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $chosen) { tile in
                if let item = map[tile.item] {
                    StrataQuickTileEditor(tile: tile, item: item, preview: { AnyView(face($0, item)) }, save: { value in change { state in if let index = state.tiles.firstIndex(where: { $0.id == value.id }) { state.tiles[index] = value } } },
                                          shift: { offset in change { $0.shift(tile.id, by: offset) } }, remove: { change { $0.tiles.removeAll { $0.id == tile.id } } })
                }
            }
            .sheet(isPresented: $adding) {
                StrataQuickCatalogue(items: all, used: Set(tiles.map(\.item))) { item in
                    change { $0.tiles.append(StrataQuickTile(item: item.id, size: item.isWidget ? .square : .medium)) }
                }
            }
        } else { grid(tiles, map) }
    }
    private func grid(_ tiles: [StrataQuickTile], _ map: [String: StrataQuickItem]) -> some View {
        let plan = StrataQuickLayout.places(tiles.map(\.size))
        let height = CGFloat(max(1, plan.rows)) * (unit + gap) - gap
        return GeometryReader { geometry in
            let side = (geometry.size.width - gap * 3) / 4
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                    if let item = map[tile.item] {
                        let origin = plan.origins[index]
                        let width = side * CGFloat(tile.size.columns) + gap * CGFloat(tile.size.columns - 1)
                        let tall = unit * CGFloat(tile.size.rows) + gap * CGFloat(tile.size.rows - 1)
                        cell(tile, item).frame(width: width, height: tall)
                            .offset(x: CGFloat(origin.column) * (side + gap), y: CGFloat(origin.row) * (unit + gap))
                    }
                }
            }
        }.frame(height: height)
    }
    @ViewBuilder private func cell(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if editing {
            Button { chosen = tile } label: { face(tile, item).allowsHitTesting(false).contentShape(shape) }
                .buttonStyle(.strataPlain)
                .overlay(alignment: .topLeading) {
                    Button { change { $0.tiles.removeAll { $0.id == tile.id } } } label: {
                        Image(systemName: "minus.circle.fill").font(.system(size: 22)).symbolRenderingMode(.palette).foregroundStyle(.white, .red)
                    }.buttonStyle(.plain).offset(x: -7, y: -7).accessibilityLabel("Remove \(item.title)")
                }
                .contentShape(.dragPreview, shape)
                .onDrag { dragged = tile.id; return NSItemProvider(object: ("quick:" + tile.id) as NSString) }
                .onDrop(of: [UTType.text], delegate: StrataQuickDrop(target: tile.id, dragged: $dragged) { source, target in change { $0.move(source, to: target) } })
        } else {
            switch item.kind {
            case .page(let action): Button(action: action) { face(tile, item).contentShape(shape) }.buttonStyle(.strataPlain).accessibilityIdentifier("settings.tile." + item.id)
            case .toggle(let value):
                Button { value.wrappedValue.toggle() } label: { face(tile, item).contentShape(shape) }.buttonStyle(.strataPlain)
                    .accessibilityLabel(item.title).accessibilityValue(item.detail)
            case .widget(let kind, let action):
                // The interfaces are buttons themselves; the other live tiles open their page.
                if kind == .interface { face(tile, item) } else { Button(action: action) { face(tile, item).contentShape(shape) }.buttonStyle(.strataPlain).accessibilityLabel(item.title) }
            }
        }
    }
    @ViewBuilder private func face(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        if case .widget(let kind, let action) = item.kind {
            LiveBoardHomeWidgetCard(widget: .init(kind: kind, size: tile.size == .large ? .medium : .small, appearance: .clear, design: tile.design), context: StrataWidgetContext(active: false, openInterface: action))
                .background(StrataQuickSurface(tile: tile, tint: item.tint, active: true, dark: true)).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else { StrataQuickFace(tile: tile, item: item) }
    }
}

enum StrataQuickColor {
    static let all: [(id: String, color: Color)] = [("blue", .blue), ("indigo", .indigo), ("purple", .purple), ("pink", .pink), ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green), ("mint", .mint), ("teal", .teal), ("gray", .gray)]
    static func color(_ id: String?, or own: Color) -> Color { all.first { $0.id == id }?.color ?? own }
}

private struct StrataQuickSurface: View {
    let tile: StrataQuickTile
    let tint: Color
    let active: Bool
    /// Live tiles always have light text, so their card is dark too.
    var dark = false
    var body: some View {
        let color = StrataQuickColor.color(tile.color, or: tint)
        ZStack {
            dark ? Color(white: 0.13) : Color(.secondarySystemGroupedBackground)
            switch tile.style {
            case .card: EmptyView()
            case .tinted: color.opacity(active ? 0.28 : 0.1)
            case .gradient: LinearGradient(colors: [color.opacity(active ? 0.95 : 0.3), color.opacity(active ? 0.45 : 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .solid: color.opacity(active ? 0.9 : 0.25)
            }
        }
    }
}

private struct StrataQuickFace: View {
    let tile: StrataQuickTile
    let item: StrataQuickItem
    private var active: Bool { item.isOn ?? true }
    private var bright: Bool { active && (tile.style == .solid || tile.style == .gradient) }
    private var color: Color { StrataQuickColor.color(tile.color, or: item.tint) }
    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(bright ? Color.white : Color.primary)
            .background(StrataQuickSurface(tile: tile, tint: item.tint, active: active))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    private func icon(_ side: CGFloat) -> some View {
        Image(systemName: item.symbol).font(.system(size: side * 0.46, weight: .semibold)).foregroundStyle(active ? Color.white : Color.secondary)
            .frame(width: side, height: side)
            .background(bright ? Color.white.opacity(0.22) : active ? color : Color(.tertiarySystemFill), in: Circle())
    }
    @ViewBuilder private var content: some View {
        switch tile.size {
        case .small:
            VStack(spacing: 5) { icon(36); Text(item.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }.padding(4)
        case .medium, .wide:
            HStack(spacing: 10) {
                icon(40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.75)
                    if !item.detail.isEmpty && (tile.size == .wide || item.isOn != nil) { Text(item.detail).font(.caption).opacity(0.65).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12)
        case .square, .large:
            VStack(alignment: .leading, spacing: 3) {
                icon(46)
                Spacer(minLength: 0)
                Text(item.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if !item.detail.isEmpty { Text(item.detail).font(.caption).opacity(0.65).lineLimit(2) }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StrataQuickDrop: DropDelegate {
    let target: String
    @Binding var dragged: String?
    let move: (String, String) -> Void
    func validateDrop(info: DropInfo) -> Bool { dragged != nil }
    func dropEntered(info: DropInfo) { if let source = dragged, source != target { move(source, target) } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragged = nil; return true }
}

private struct StrataQuickTileEditor: View {
    @State var tile: StrataQuickTile
    let item: StrataQuickItem
    let preview: (StrataQuickTile) -> AnyView
    let save: (StrataQuickTile) -> Void
    let shift: (Int) -> Void
    let remove: () -> Void
    @Environment(\.dismiss) private var dismiss
    private var designs: [String] { if case .widget(let kind, _) = item.kind { return kind.designs }; return [] }
    var body: some View {
        NavigationView {
            Form {
                Section {
                    preview(tile).allowsHitTesting(false)
                        .frame(width: CGFloat(tile.size.columns) * 80 - 8, height: CGFloat(tile.size.rows) * 86 - 10)
                        .frame(maxWidth: .infinity).frame(height: 170).listRowBackground(Color.clear)
                }
                Section {
                    StrataPicker("Size", selection: $tile.size, options: item.sizes) { $0.title }
                    if designs.count > 1 {
                        StrataPicker("Layout", selection: Binding(get: { tile.design ?? designs[0] }, set: { tile.design = $0 }), options: designs) { $0 }
                    }
                    StrataPicker("Style", selection: $tile.style, options: StrataQuickTile.Style.allCases) { $0.title }
                    StrataPicker("Colour", selection: Binding(get: { tile.color ?? "auto" }, set: { tile.color = $0 == "auto" ? nil : $0 }), options: ["auto"] + StrataQuickColor.all.map(\.id)) { $0 == "auto" ? "Automatic" : $0.capitalized }
                }
                Section {
                    Button("Move earlier", systemImage: "arrow.up") { shift(-1) }
                    Button("Move later", systemImage: "arrow.down") { shift(1) }
                    Button("Remove", systemImage: "minus.circle", role: .destructive) { remove(); dismiss() }
                }
            }
            .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .onChange(of: tile) { save($0) }
        .strataControllerPanel()
    }
}

private struct StrataQuickCatalogue: View {
    let items: [StrataQuickItem]
    let used: Set<String>
    let add: (StrataQuickItem) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            List {
                ForEach(["Live", "Switches", "Open a page"], id: \.self) { group in
                    Section(group) { ForEach(items.filter { $0.group == group }) { item in row(item) } }
                }
            }
            .navigationTitle("Add Tile").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .strataControllerPanel()
    }
    private func row(_ item: StrataQuickItem) -> some View {
        let shown = used.contains(item.id)
        return Button { if !shown { add(item) } } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 32, height: 32).background(item.tint, in: Circle())
                Text(item.title)
                Spacer(minLength: 8)
                Image(systemName: shown ? "checkmark.circle.fill" : "plus.circle.fill").font(.title3).foregroundStyle(shown ? Color.secondary : Color.green)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityIdentifier("quick.catalogue." + item.id)
    }
}
