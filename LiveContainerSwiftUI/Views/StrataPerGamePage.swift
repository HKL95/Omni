import SwiftUI

/// Every game's settings side by side. Tap a cell to open the page that changes it.
struct StrataPerGamePage: View {
    let apps: [LCAppModel]
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var sounds = StrataGameSounds.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @AppStorage("LiveBoardModeLibraries", store: LCUtils.appGroupUserDefault) private var libraries = "{}"
    @State private var open: Opened?
    @State private var targets: [StrataModTarget] = []
    @State private var search = ""
    /// Bumped when a page closes, so the table reads everything again.
    @State private var revision = 0

    private struct Opened: Identifiable {
        enum What { case performance, controller, design, category, keys, mods }
        let app: LCAppModel
        let what: What
        var id: String { liveBoardAppKey(app) + String(describing: what) }
    }
    private struct Cell { var text: String; var on = false; var open: Opened.What }
    private struct Row: Identifiable { let id: String; let app: LCAppModel; let cells: [Cell] }
    /// The columns, and how wide each is.
    private static let columns: [(title: String, width: CGFloat)] = [
        ("Game Mode", 64), ("Frames", 60), ("JIT", 48), ("Memory", 64), ("HUD", 48),
        ("Controller", 72), ("Keys & mouse", 92), ("Macros", 60),
        ("Wallpaper", 78), ("Effect", 78), ("Music", 88), ("Icon", 62), ("Mods", 56), ("NX setup", 66), ("Category", 84), ("Status", 84), ("Rating", 62)]
    private static let line: CGFloat = 46, head: CGFloat = 34, nameWidth: CGFloat = 132

    private var games: [LCAppModel] {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return apps.filter(StrataPerformance.supports)
            .filter { wanted.isEmpty || names.name($0).localizedCaseInsensitiveContains(wanted) }
            .sorted { names.name($0).localizedStandardCompare(names.name($1)) == .orderedAscending }
    }

    private func row(_ app: LCAppModel, library: LiveBoardModeLibrary, macros: [String: Any], presets: Set<String>) -> Row {
        let key = liveBoardAppKey(app)
        func flag(_ kind: StrataPerformance.Kind) -> Cell {
            let on = StrataPerformance.isOn(kind, app)
            return Cell(text: on ? "On" : "–", on: on, open: .performance)
        }
        var keys = Cell(text: "–", open: .keys)
        if #available(iOS 16.0, *) {
            if StrataKeyboardInput.gameKeys[key] != nil { keys = Cell(text: "Yours", on: true, open: .keys) }
            else if let profile = StrataKeyboardInput.resolve(key).profile { keys = Cell(text: profile.title, on: true, open: .keys) }
            else { keys = Cell(text: "Common", open: .keys) }
        }
        let pad = StrataPads.load(key)
        let recorded = ((macros[key] as? [String: [String: Any]]) ?? [:]).values.filter { !(($0["frames"] as? [Any]) ?? []).isEmpty }.count
        let own = StrataArtSlot.background.isSet(app, artwork) || StrataArtSlot.tall.isSet(app, artwork)
        let effect = looks.own(key)?.style.title
        let music = sounds.detail(key)
        let mods = targets.filter { $0.bundleID == app.bundleIdentifier }.flatMap { StrataMods.list($0) }
        let nx: StrataNXLanding.Found? = StrataNXLanding.find(app)
        let set = nx.map { presets.contains($0.id) } ?? false
        let category: String = library.hidden.contains(key) ? "Hidden" : library.assignments[key] ?? "–"
        let icon = StrataArtSlot.icon.isSet(app, artwork)
        let on = mods.filter(\.on).count
        // Added one by one: a single long list is more than the compiler will work out.
        var cells: [Cell] = [flag(.gameMode), flag(.frames), flag(.jit), flag(.helpers), flag(.hud)]
        cells.append(Cell(text: pad?.on == true ? "On" : "–", on: pad?.on == true, open: .controller))
        cells.append(keys)
        cells.append(Cell(text: recorded == 0 ? "–" : String(recorded), on: recorded > 0, open: .controller))
        cells.append(Cell(text: own ? "Yours" : "Auto", on: own, open: .design))
        cells.append(Cell(text: effect ?? "Common", on: effect != nil, open: .design))
        cells.append(Cell(text: music, on: music != "Automatic", open: .design))
        cells.append(Cell(text: icon ? "Yours" : "Original", on: icon, open: .design))
        cells.append(Cell(text: mods.isEmpty ? "–" : "\(on)/\(mods.count)", on: on > 0, open: .mods))
        cells.append(Cell(text: nx == nil ? "" : set ? "Set" : "Open", on: set, open: .performance))
        cells.append(Cell(text: category, on: category != "–", open: .category))
        let journal = StrataJournal.entry(key)
        cells.append(Cell(text: journal.status == .none ? "–" : journal.status.title, on: journal.status != .none, open: .design))
        cells.append(Cell(text: journal.stars == 0 ? "–" : String(journal.stars) + " ★", on: journal.stars > 0, open: .design))
        return Row(id: key, app: app, cells: cells)
    }
    private var rows: [Row] {
        _ = revision
        let library = LiveBoardSharedCategories.library(LiveBoardLibraryCache.decode(libraries), mode: "cinematic")
        let macros = LCUtils.appGroupUserDefault.dictionary(forKey: StrataMacroPage.slotsKey) ?? [:]
        let presets = Set(StrataNXLanding.presets().keys)
        return games.map { row($0, library: library, macros: macros, presets: presets) }
    }

    var body: some View {
        let rows = self.rows
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search games", text: $search).autocorrectionDisabled()
                }
                .padding(10).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                table(rows)
                if rows.isEmpty { Text("No games.").foregroundStyle(.secondary) }
                Text("Tap a cell to change it. Swipe sideways for more. “–” is off or none.").font(.footnote).foregroundStyle(.secondary)
                NavigationLink { StrataCategoriesView(apps: apps) } label: { Label("Categories & visibility", systemImage: "tag.fill") }
            }.padding(12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Per Game Settings").navigationBarTitleDisplayMode(.inline)
        .onAppear { targets = StrataMods.targets(apps); revision += 1 }
        .sheet(item: $open, onDismiss: { revision += 1 }) { sheet($0) }
    }
    /// The names stay put; the settings scroll sideways beside them.
    private func table(_ rows: [Row]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Game").font(.caption2.weight(.bold)).frame(height: Self.head)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: 6) {
                        LiveBoardIconImage(app: row.app, dark: false).frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(verbatim: names.name(row.app)).font(.caption).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .frame(width: Self.nameWidth, height: Self.line, alignment: .leading)
                    .background(Color.primary.opacity(index % 2 == 0 ? 0.05 : 0))
                }
            }
            .padding(.leading, 8)
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Self.columns, id: \.title) { column in
                            Text(column.title).font(.caption2.weight(.bold)).lineLimit(2).multilineTextAlignment(.center).frame(width: column.width, height: Self.head)
                        }
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 0) {
                            ForEach(Array(row.cells.enumerated()), id: \.offset) { column, cell in
                                Button { open = Opened(app: row.app, what: cell.open) } label: {
                                    Text(cell.text).font(.caption.weight(cell.on ? .semibold : .regular)).foregroundStyle(cell.on ? Color.green : Color.secondary)
                                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                                        .frame(width: Self.columns[column].width, height: Self.line).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).disabled(cell.text.isEmpty)
                                .accessibilityLabel(names.name(row.app) + ", " + Self.columns[column].title + ": " + cell.text)
                            }
                        }
                        .background(Color.primary.opacity(index % 2 == 0 ? 0.05 : 0))
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    @ViewBuilder private func sheet(_ opened: Opened) -> some View {
        switch opened.what {
        case .performance: StrataGameSheetView(sheet: StrataGameSheet(app: opened.app, page: .performance), artwork: artwork)
        case .controller: StrataGameSheetView(sheet: StrataGameSheet(app: opened.app, page: .controller), artwork: artwork)
        case .design: StrataGameSheetView(sheet: StrataGameSheet(app: opened.app, page: .design), artwork: artwork)
        case .category: StrataGameSheetView(sheet: StrataGameSheet(app: opened.app, page: .category), artwork: artwork)
        case .keys:
            if #available(iOS 16.0, *) { closable { StrataKeyMapView(game: liveBoardAppKey(opened.app)) } }
        case .mods:
            closable {
                if let target = targets.first(where: { $0.bundleID == opened.app.bundleIdentifier }) { StrataModsPage(target: target) }
                else { Text("This app can’t take mods.").foregroundStyle(.secondary) }
            }
        }
    }
    private func closable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationView {
            content().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { open = nil } } }
        }.navigationViewStyle(.stack)
    }
}
