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
    /// Read only for tiles that are on screen.
    var fact: (() -> StrataQuickFact)? = nil
    let kind: Kind
    var acts = false
    var isWidget: Bool { if case .widget = kind { return true }; return false }
    var isOn: Bool? { if case .toggle(let value) = kind { return value.wrappedValue }; return nil }
    /// Live readings come in the sizes their widget has; everything else fits any size.
    var sizes: [StrataQuickTile.Size] {
        guard case .widget(let kind, _) = self.kind else { return StrataQuickTile.Size.allCases }
        return StrataQuickTile.Size.allCases.filter { size in size.widget.map { kind.sizes.contains($0) } ?? false }
    }
    var group: String {
        switch kind { case .page: return acts ? "Actions" : "Open a page"; case .toggle: return "Switches"; case .widget: return "Live" }
    }
}

extension StrataQuickTile.Size {
    /// The Home widget that fills this tile.
    var widget: LiveBoardHomeLayout.Widget.Size? {
        switch self {
        case .small: return .mini
        case .medium: return .wide
        case .square: return .small
        case .large: return .medium
        case .wide: return nil
        }
    }
}

struct StrataQuickSettings: View {
    let pages: [StrataQuickItem]
    let openInterface: () -> Void
    /// Opens a settings page by its id, for the live tiles.
    let open: (String) -> Void
    var editing = false
    @AppStorage("StrataQuickSettings", store: LCUtils.appGroupUserDefault) private var saved = ""
    @ObservedObject private var switchboard = StrataSwitches.shared
    @ObservedObject private var refresh = StrataAutoRefresh.shared
    @ObservedObject private var vpn = StrataVPNStatus.shared
    @ObservedObject private var backup = StrataBackup.shared
    @ObservedObject private var saves = StrataSaves.shared
    @State private var dragged: String?
    @State private var chosen: StrataQuickTile?
    @State private var adding = false
    @State private var updating = false
    @ObservedObject private var update = StrataUpdate.shared
    private let unit: CGFloat = 76, gap: CGFloat = 10

    private var layout: StrataQuickLayout { StrataQuickLayout.decode(saved) }
    private func change(_ action: (inout StrataQuickLayout) -> Void) {
        var next = layout; action(&next)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { saved = next.encoded }
    }
    private var switches: [StrataQuickItem] {
        switchboard.all.map { item in
            let on = switchboard.on.contains(item.id)
            let value = Binding<Bool>(get: { on }, set: { switchboard.turn(item.id, $0) })
            return StrataQuickItem(id: "toggle." + item.id, title: item.title, symbol: item.symbol, tint: item.tint, detail: on ? "On" : "Off", kind: .toggle(value))
        }
    }
    private var actions: [StrataQuickItem] {
        func item(_ id: String, _ title: String, _ symbol: String, _ tint: Color, _ detail: String, _ action: @escaping () -> Void) -> StrataQuickItem {
            StrataQuickItem(id: "do." + id, title: title, symbol: symbol, tint: tint, detail: detail, kind: .page(action), acts: true)
        }
        return [item("refresh", "Refresh Now", "arrow.triangle.2.circlepath", .cyan, refresh.busy ? "Refreshing…" : refresh.status) { if refresh.busy { open("refresh") } else { refresh.refreshNow() } },
                item("update", "Update Omni", "square.and.arrow.down", .blue, update.busy ? "Checking…" : update.found?.title ?? "") {
                    Task { await update.check(); if update.found != nil { updating = true } else { open("about") } }
                },
                item("vpn", "Connect VPN", "shield.fill", .green, vpn.text) { if vpn.state == .off, StrataVPN.automatic || StrataVPN.app == .localDevVPN { vpn.connect() } else { open("refresh") } },
                item("editpad", "Edit floating controller", "slider.horizontal.3", .blue, "") { if #available(iOS 16.0, *) { StrataFloatingPad.shared.edit(StrataPads.floatingKey) } },
                item("keys", "Keyboard keys", "keyboard", .indigo, "") { open("keys") },
                item("community", "Community presets", "person.3.fill", .pink, "") { open("community") },
                item("interface", "Choose Interface", "square.grid.3x3.fill", .indigo, "", openInterface)]
    }
    private var live: [StrataQuickItem] {
        func item(_ kind: LiveBoardHomeLayout.Widget.Kind, _ tint: Color, _ action: @escaping () -> Void) -> StrataQuickItem {
            StrataQuickItem(id: "gauge." + kind.rawValue, title: kind.title, symbol: kind.symbol, tint: tint, detail: kind.detail, kind: .widget(kind, action))
        }
        return [item(.status, .indigo) { open("about") }, item(.memory, .green) { open("memory") }, item(.storage, .gray) { open("storage") }, item(.refresh, .cyan) { open("refresh") },
                item(.vpn, .green) { open("refresh") }, item(.playtime, .cyan) { open("playtime") }, item(.streak, .orange) { open("playtime") }, item(.saves, .blue) { open("saves") },
                item(.music, .pink) { open("sound") }, item(.battery, .green) {}, item(.pad, .indigo) { open("return") }, item(.interface, .indigo, openInterface), item(.clock, .orange) {}, item(.calendar, .red) {}]
    }
    private var items: [StrataQuickItem] { pages + actions + switches + live }

    private func remove(_ id: String) { change { state in state.tiles.removeAll { $0.id == id } } }
    private func replace(_ value: StrataQuickTile) {
        change { state in if let index = state.tiles.firstIndex(where: { $0.id == value.id }) { state.tiles[index] = value } }
    }
    private func append(_ item: StrataQuickItem) {
        let tile = StrataQuickTile(item: item.id, size: item.isWidget ? .square : item.isOn != nil ? .small : .medium)
        change { state in state.tiles.append(tile) }
    }
    var body: some View {
        let all: [StrataQuickItem] = items
        let map: [String: StrataQuickItem] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tiles: [StrataQuickTile] = layout.tiles.filter { map[$0.item] != nil }
        if editing { editor(all, map, tiles) } else {
            TimelineView(.everyMinute) { _ in grid(tiles, map) }
                .task { await vpn.look(); if saves.ready, saves.rows.isEmpty { saves.show() } }
                .sheet(isPresented: $updating) { StrataUpdateView(close: { updating = false }).strataControllerPanel(dismiss: { updating = false }) }
        }
    }
    private func editor(_ all: [StrataQuickItem], _ map: [String: StrataQuickItem], _ tiles: [StrataQuickTile]) -> some View {
        ScrollView { editorContent(tiles, map).padding(16) }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Quick Settings").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $chosen) { tile in options(tile, map) }
            .sheet(isPresented: $adding) { StrataQuickCatalogue(items: all, used: Set(tiles.map { $0.item }), add: { append($0) }) }
    }
    private func editorContent(_ tiles: [StrataQuickTile], _ map: [String: StrataQuickItem]) -> some View {
        VStack(spacing: 18) {
            grid(tiles, map)
            addButton
            Button("Reset to standard", role: .destructive) { change { state in state = .standard } }.buttonStyle(.strataDefault)
        }
    }
    private var addButton: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { adding = true } label: {
            Label("Add Tile", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                .background(Color(.secondarySystemGroupedBackground), in: shape)
        }.buttonStyle(.strataPlain).accessibilityIdentifier("quick.add")
    }
    @ViewBuilder private func options(_ tile: StrataQuickTile, _ map: [String: StrataQuickItem]) -> some View {
        if let item = map[tile.item] {
            StrataQuickTileEditor(tile: tile, item: item, preview: { value in AnyView(face(value, item)) }, save: { value in replace(value) },
                                  shift: { offset in change { state in state.shift(tile.id, by: offset) } }, remove: { remove(tile.id) })
        }
    }
    private func grid(_ tiles: [StrataQuickTile], _ map: [String: StrataQuickItem]) -> some View {
        let plan = StrataQuickLayout.places(tiles.map(\.size))
        let height = CGFloat(max(1, plan.rows)) * (unit + gap) - gap
        return GeometryReader { geometry in
            let side: CGFloat = (geometry.size.width - gap * 3) / 4
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                    if let item = map[tile.item] { placed(tile, item, column: plan.origins[index].column, row: plan.origins[index].row, side: side) }
                }
            }
        }.frame(height: height)
    }
    private func placed(_ tile: StrataQuickTile, _ item: StrataQuickItem, column: Int, row: Int, side: CGFloat) -> some View {
        let columns = CGFloat(tile.size.columns), rows = CGFloat(tile.size.rows)
        let width: CGFloat = side * columns + gap * (columns - 1)
        let height: CGFloat = unit * rows + gap * (rows - 1)
        let x: CGFloat = CGFloat(column) * (side + gap), y: CGFloat = CGFloat(row) * (unit + gap)
        return cell(tile, item).frame(width: width, height: height).offset(x: x, y: y)
    }
    @ViewBuilder private func cell(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        if editing { editingCell(tile, item) } else { liveCell(tile, item) }
    }
    private func editingCell(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let drop = StrataQuickDrop(target: tile.id, dragged: $dragged, move: { source, target in change { state in state.move(source, to: target) } })
        return Button { chosen = tile } label: { face(tile, item).allowsHitTesting(false).contentShape(shape) }
            .buttonStyle(.strataPlain)
            .overlay(alignment: .topLeading) { removeButton(tile, item) }
            .contentShape(.dragPreview, shape)
            .onDrag { dragged = tile.id; return NSItemProvider(object: ("quick:" + tile.id) as NSString) }
            .onDrop(of: [UTType.text], delegate: drop)
    }
    private func removeButton(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        Button { remove(tile.id) } label: {
            Image(systemName: "minus.circle.fill").font(.system(size: 22)).symbolRenderingMode(.palette).foregroundStyle(Color.white, Color.red)
        }.buttonStyle(.plain).offset(x: -7, y: -7).accessibilityLabel("Remove \(item.title)")
    }
    @ViewBuilder private func liveCell(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        switch item.kind {
        case .page(let action): tapTile(tile, item, action: action).accessibilityIdentifier("settings.tile." + item.id)
        case .toggle(let value): tapTile(tile, item) { value.wrappedValue.toggle() }.accessibilityLabel(item.title.ui).accessibilityValue(item.detail.ui)
        case .widget(let kind, let action):
            // The interfaces are buttons themselves; the other live tiles open their page.
            if kind == .interface { face(tile, item) } else { tapTile(tile, item, action: action).accessibilityLabel(item.title.ui) }
        }
    }
    private func tapTile(_ tile: StrataQuickTile, _ item: StrataQuickItem, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(tile, item).contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) }.buttonStyle(.strataPlain)
    }
    @ViewBuilder private func face(_ tile: StrataQuickTile, _ item: StrataQuickItem) -> some View {
        if case .widget(let kind, let action) = item.kind {
            let widget = LiveBoardHomeLayout.Widget(kind: kind, size: tile.size.widget.flatMap { kind.sizes.contains($0) ? $0 : nil } ?? .small, appearance: .clear, design: tile.design)
            VStack(spacing: 0) {
                LiveBoardHomeWidgetCard(widget: widget, context: StrataWidgetContext(active: false, openInterface: action))
                // One cell shows a sign and a number; the name says what they are.
                if tile.size == .small { Text(item.title).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 4).padding(.bottom, 7) }
            }
                .background { StrataQuickSurface(tile: tile, tint: item.tint, active: true, dark: true) }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
    private var fact: StrataQuickFact { item.fact?() ?? StrataQuickFact(line: item.detail) }
    private var active: Bool { item.isOn ?? true }
    /// A small switch lights up as a whole, so it reads at a glance.
    private var lit: Bool { tile.size == .small && item.isOn == true }
    private var bright: Bool { lit || active && (tile.style == .solid || tile.style == .gradient) }
    private var color: Color { StrataQuickColor.color(tile.color, or: item.tint) }
    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(bright ? Color.white : Color.primary)
            .background { if lit, tile.style == .card || tile.style == .tinted { color } else { StrataQuickSurface(tile: tile, tint: item.tint, active: active) } }
            .animation(.easeOut(duration: 0.18), value: active)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    private func icon(_ side: CGFloat) -> some View {
        let fill: Color = bright ? Color.white.opacity(0.22) : (active ? color : Color(.tertiarySystemFill))
        let ink: Color = active ? .white : .secondary
        return Image(systemName: item.symbol).font(.system(size: side * 0.46, weight: .semibold)).foregroundStyle(ink)
            .frame(width: side, height: side).background(fill, in: Circle())
    }
    @ViewBuilder private var content: some View {
        switch tile.size {
        case .small: smallFace
        case .medium, .wide: rowFace
        case .square, .large: tallFace
        }
    }
    /// Something to look at stands out, unless the tile is bright itself.
    private func note(_ fact: StrataQuickFact) -> Color { bright ? .white : fact.warns ? .orange : .primary }
    private var smallFace: some View {
        let fact = item.isOn == nil && !item.acts ? self.fact : StrataQuickFact(), told = !fact.value.isEmpty
        return VStack(spacing: told ? 2 : 5) {
            icon(told ? 28 : 36)
            if told { Text(fact.value).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(note(fact)).lineLimit(1).minimumScaleFactor(0.6) }
            Text(item.title).font(.system(size: told ? 9 : 10, weight: .medium)).opacity(told ? 0.7 : 1).lineLimit(1).minimumScaleFactor(0.7)
        }.padding(4)
    }
    private var rowFace: some View {
        let fact = self.fact, detailed = !fact.line.isEmpty
        let line = tile.size == .wide && !fact.more.isEmpty ? fact.line + " · " + fact.more : fact.line
        return HStack(spacing: 10) {
            icon(40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(detailed ? 1 : 2).minimumScaleFactor(0.75)
                if detailed { Text(line).font(.caption).foregroundStyle(note(fact)).opacity(fact.warns ? 1 : 0.65).lineLimit(1).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 12)
    }
    private var tallFace: some View {
        let fact = self.fact
        return VStack(alignment: .leading, spacing: 3) {
            icon(46)
            Spacer(minLength: 0)
            Text(item.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            if !fact.line.isEmpty { Text(fact.line).font(.caption).foregroundStyle(note(fact)).opacity(fact.warns ? 1 : 0.65).lineLimit(fact.more.isEmpty ? 2 : 1).minimumScaleFactor(0.8) }
            if !fact.more.isEmpty { Text(fact.more).font(.caption).opacity(0.5).lineLimit(1).minimumScaleFactor(0.8) }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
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
    private var design: Binding<String> {
        Binding<String>(get: { tile.design ?? designs.first ?? "" }, set: { (value: String) in tile.design = value })
    }
    private var color: Binding<String> {
        Binding<String>(get: { tile.color ?? "auto" }, set: { (value: String) in tile.color = value == "auto" ? nil : value })
    }
    private var colors: [String] { ["auto"] + StrataQuickColor.all.map { $0.id } }
    private func colorTitle(_ id: String) -> String { id == "auto" ? "Automatic" : id.capitalized }
    private func sizeTitle(_ size: StrataQuickTile.Size) -> String { size.title }
    private func styleTitle(_ style: StrataQuickTile.Style) -> String { style.title }
    private func designTitle(_ name: String) -> String { name }
    var body: some View {
        NavigationView {
            form
                .navigationTitle(item.title.ui).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .onChange(of: tile) { (value: StrataQuickTile) in save(value) }
        .strataControllerPanel()
    }
    private var form: some View {
        Form {
            Section { sample }
            Section { looks }
            Section { actions }
        }
    }
    private var sample: some View {
        let width: CGFloat = CGFloat(tile.size.columns) * 80 - 8
        let height: CGFloat = CGFloat(tile.size.rows) * 86 - 10
        return preview(tile).allowsHitTesting(false)
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity).frame(height: 170)
            .listRowBackground(Color.clear)
    }
    @ViewBuilder private var looks: some View {
        StrataPicker("Size", selection: $tile.size, options: item.sizes, name: sizeTitle)
        if designs.count > 1 { StrataPicker("Layout", selection: design, options: designs, name: designTitle) }
        StrataPicker("Style", selection: $tile.style, options: StrataQuickTile.Style.allCases, name: styleTitle)
        StrataPicker("Colour", selection: color, options: colors, name: colorTitle)
    }
    @ViewBuilder private var actions: some View {
        Button("Move earlier", systemImage: "arrow.up") { shift(-1) }
        Button("Move later", systemImage: "arrow.down") { shift(1) }
        Button("Remove", systemImage: "minus.circle", role: .destructive) { remove(); dismiss() }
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
                ForEach(["Switches", "Actions", "Live", "Open a page"], id: \.self) { group in
                    Section(group.ui) { ForEach(items.filter { $0.group == group }) { item in row(item) } }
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
