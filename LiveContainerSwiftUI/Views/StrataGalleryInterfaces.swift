import SwiftUI

/// Shelf, Arcade and the one the user puts together. They share one engine (selection, controller, sounds,
/// universal categories, shared order, launch options, artwork) and differ only in layout.
/// Artwork is reused from the existing interfaces: backgrounds from Cinematic/Big Picture, posters from
/// Big Picture, square covers from Switchboard.
enum StrataGalleryStyle: String, CaseIterable {
    case shelf, arcade, mine
}

struct StrataGalleryScreen: View {
    let style: StrataGalleryStyle
    let apps: [LCAppModel]
    let launch: (LCAppModel) -> Void
    let manage: (LCAppModel) -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    /// Set when it only shows the editor for one of the user's designs, over another window.
    var editing: StrataOwnDesign?
    var ended: ((Bool) -> Void)?

    @StateObject private var controller = LiveBoardControllerInput()
    @StateObject private var artwork = LiveBoardArtworkStore()
    @ObservedObject private var icons = StrataIcons.shared
    @StateObject private var audio = LiveBoardNavigationAudio()
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @AppStorage("LiveBoardModeLibraries", store: LCUtils.appGroupUserDefault) private var savedLibrary = "{}"
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage("LiveBoardFavorites", store: LCUtils.appGroupUserDefault) private var favorites = "[]"
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(StrataDockButton.key, store: LCUtils.appGroupUserDefault) private var savedButtons = ""
    @State private var selectedKey = ""
    @State private var category: String?
    @State private var gridColumns = 1
    @State private var editingLibrary = false
    @State private var jitSetup = false
    @State private var addingGame = false
    @State private var customizing = false
    @State private var menuPanel = false
    @State private var gameSheet: StrataGameSheet?
    @ObservedObject private var display = StrataExternalDisplay.shared
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var savedHomeName = ""
    @StateObject private var editor = StrataOwnEditor()
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var savedOwn = ""
    @State private var ownWide = false
    @State private var visible = false
    @State private var busy = false
    @State private var details = false
    @State private var detailsIndex = 0
    @State private var lastGradient: [Color] = [Color(white: 0.16), Color(white: 0.06)]


    private var libraries: [String: LiveBoardModeLibrary] { LiveBoardLibraryCache.decode(savedLibrary) }
    private var library: LiveBoardModeLibrary { LiveBoardSharedCategories.library(libraries, mode: style.rawValue) }
    private var filtered: [LCAppModel] {
        let state = library
        return apps.filter { !state.hidden.contains(liveBoardAppKey($0)) && (category == nil || state.assignments[liveBoardAppKey($0)] == category) }
    }
    private var selected: LCAppModel? { filtered.first { liveBoardAppKey($0) == selectedKey } ?? filtered.first }
    private var selectedIndex: Int { filtered.firstIndex { liveBoardAppKey($0) == selectedKey } ?? 0 }
    private func categoryName(_ app: LCAppModel) -> String { library.assignments[liveBoardAppKey(app)] ?? "App" }
    private var favoriteKeys: [String] { (try? JSONDecoder().decode([String].self, from: Data(favorites.utf8))) ?? [] }

    // MARK: Artwork reuse
    private func prefetch() {
        let items = filtered; guard !items.isEmpty else { return }
        let index = selectedIndex
        let near = (max(0, index - 1)...min(items.count - 1, index + 1)).map { liveBoardAppKey(items[$0]) }
        for key in near { _ = artwork.backdrop(for: key) }
    }

    // MARK: Body
    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch style {
                case .shelf: shelf(geo)
                case .arcade: arcade(geo)
                case .mine: own(geo)
                }
                if details, let app = selected { detailsPanel(app, height: geo.size.height).transition(.opacity) }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .background(StrataRotationLock())
        .strataArtworkOrientation(artwork)
        .onReceive(NotificationCenter.default.publisher(for: .strataOpenCustomize)) { _ in if visible { controller.stop(); customizing = true } }
        .onAppear { visible = true; if !filtered.contains(where: { liveBoardAppKey($0) == selectedKey }) { selectedKey = StrataLastSelection.key.flatMap { key in filtered.contains { liveBoardAppKey($0) == key } ? key : nil } ?? filtered.first.map(liveBoardAppKey) ?? "" }; prefetch(); bind() }
        .onDisappear { visible = false; controller.stop(); audio.stop() }
        .strataGamePreview(selectedKey.isEmpty ? nil : selectedKey, active: visible && !busy && editing == nil)
        .sheet(isPresented: $customizing, onDismiss: bind) { StrataCustomizeView(app: selected, artwork: artwork, arrange: style == .mine ? { startEditing() } : nil, arrangeTitle: style == .mine ? "Edit this interface" : "Arrange on screen", advanced: { EmptyView() }) }
        .sheet(isPresented: $menuPanel, onDismiss: bind) { StrataMenuPanel(items: menuItems) }
        .sheet(item: $gameSheet, onDismiss: bind) { StrataGameSheetView(sheet: $0, artwork: artwork) }
        .onChange(of: selectedKey) { StrataLastSelection.key = $0; if sounds && audible { audio.play() }; prefetch() }
        .onChange(of: category) { _ in if sounds && audible { audio.play() } }
        .onChange(of: detailsIndex) { _ in if sounds && details { audio.play() } }
        .onChange(of: details) { open in if sounds { audio.play(open ? .select : .back) } }
        .onChange(of: filtered.map(liveBoardAppKey)) { keys in if !keys.contains(selectedKey) { selectedKey = keys.first ?? "" } }
        .onChange(of: phase) { value in if value == .active { busy = false; bind() } else { controller.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.pauseNotification)) { _ in controller.stop() }
        .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.resumeNotification)) { _ in busy = false; bind() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in artwork.reloadFromDisk() }
        .sheet(isPresented: $editingLibrary, onDismiss: bind) { StrataCategoriesSheet(apps: apps) }
        .sheet(isPresented: $jitSetup, onDismiss: bind) { LiveBoardJITSetup().strataControllerPanel() }
        .sheet(isPresented: $addingGame, onDismiss: bind) { StrataAddGameView().strataControllerPanel() }
        .onDisappear { if editing == nil, editor.active { editor.save() } }
        .onChange(of: library.categories) { names in if let category, !names.contains(category) { self.category = nil } }
    }

    // MARK: Shared pieces
    private func tileImage(_ app: LCAppModel, side: CGFloat, radius: CGFloat) -> some View {
        ZStack { Color(white: 0.16); LiveBoardIconImage(app: app, dark: false) }
            .frame(width: side, height: side)
            .strataIcon(radius: radius, size: side)
            .contentShape(.interaction, Rectangle())
    }
    private func tileButton<Label: View>(_ app: LCAppModel, side: CGFloat, radius: CGFloat, visible items: [LCAppModel], state: LiveBoardModeLibrary, @ViewBuilder label: () -> Label) -> some View {
        let key = liveBoardAppKey(app)
        return Button { if selectedKey == key { activate(app) } else { selectedKey = key } } label: { label() }
            .buttonStyle(.plain).id(key).strataOccupied()
            .accessibilityLabel(customization.name(app))
            .accessibilityIdentifier("gallery.tile." + key)
            .accessibilityAddTraits(key == selectedKey ? .isSelected : [])
            .strataReorderable(key, all: apps, lift: StrataLiftShape(size: side, radius: icons.style.radius(radius, size: side)))
            .contextMenu {
                ForEach(actions(app)) { item in Button(item.title.ui, systemImage: item.symbol, action: item.action) }
            }
    }
    private func categoryTabs(selectedStyle: Bool = false) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: selectedStyle ? 8 : 20) {
                ForEach([nil] + library.visibleCategories(apps).map { Optional($0) }, id: \.self) { value in
                    let active = category == value
                    Button { category = value } label: {
                        Text(value ?? "All").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, selectedStyle ? 14 : 0).padding(.vertical, selectedStyle ? 6 : 4)
                            .background { if selectedStyle && active { Capsule().fill(.white) } }
                            .foregroundStyle(selectedStyle && active ? Color.black : .white.opacity(active ? 1 : 0.6))
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) { if !selectedStyle && active { Capsule().fill(.white).frame(height: 2).offset(y: 4) } }
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 4).padding(.trailing, 20)
        }.strataFade(trailing: 20)
    }
    private var toolbarButtons: some View {
        HStack(spacing: 14) { StrataOpenGames(side: 28); dockButtons { Image(systemName: $0.symbol).frame(minWidth: 28, minHeight: 36).contentShape(Rectangle()) } }.buttonStyle(.plain).font(.headline)
    }
    private func dockButtons<Icon: View>(@ViewBuilder icon: @escaping (StrataDockButton) -> Icon) -> some View {
            ForEach(StrataDockButton.shown(savedButtons, mode: style.rawValue)) { button in
                if button == .layout {
                    StrataLayoutMenu(chooseInterface: { controller.stop(); openInterface() }, addGame: { controller.stop(); addingGame = true }, jitSetup: { controller.stop(); jitSetup = true },
                                     categories: { controller.stop(); editingLibrary = true }, customize: { controller.stop(); customizing = true }) { icon(button) }
                } else {
                    Button { press(button) } label: { icon(button) }.accessibilityLabel(button.title.ui)
                }
            }
    }
    private func press(_ button: StrataDockButton) {
        controller.stop()
        switch button {
        case .liveboard: openManagement()
        case .layout: menuPanel = true
        case .settings: NotificationCenter.default.post(name: .strataOpenSettings, object: nil)
        case .interface: openInterface()
        case .add: addingGame = true
        case .design: if let app = selected { gameSheet = StrataGameSheet(app: app) } else { bind() }
        case .app: if let app = selected { manage(app) } else { bind() }
        case .together, .saves, .playtime: NotificationCenter.default.post(name: .strataOpenSettings, object: button.page)
        }
    }
    private var hints: some View {
        HStack(spacing: 18) {
            if controller.connected {
                Label("Play", systemImage: controller.confirmSymbol)
                Label("Options", systemImage: controller.detailsSymbol)
                Label("Interface", systemImage: "b.circle")
            } else { Text("Tap to select · tap again to play") }
        }.font(.footnote).foregroundStyle(.white.opacity(0.75))
    }
    private func playButtons(_ app: LCAppModel, compact: Bool = false) -> some View {
        let name = categoryName(app)
        return StrataPlayPair(title: name == "Games" || name == "Ports" ? "Play" : "Open", compact: compact, busy: busy, play: { activate(app) }, more: showDetails)
    }
    private func gameLine(_ app: LCAppModel, align: Alignment = .leading, width: CGFloat? = nil) -> some View {
        StrataGameLine(app: app, category: categoryName(app), favorite: favoriteKeys.contains(liveBoardAppKey(app)), align: align, width: width)
    }

    // MARK: Background that follows the selected game's colours
    private var gradientColors: [Color]? { selected.flatMap { StrataGameColors.gradient(artwork, app: $0) } }
    private func gameGradient() -> some View {
        let colors = gradientColors ?? lastGradient
        return ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            StrataGameBackdrop(app: selected, artwork: artwork, playing: phase == .active && visible && !busy, name: StrataConsoleCache.homeName(savedHomeName), showsName: !details)
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: colors.description)
        .onChange(of: gradientColors?.description) { _ in if let next = gradientColors { lastGradient = next } }
        .onAppear { if let next = gradientColors { lastGradient = next } }
    }
    @ViewBuilder private func header(_ geo: GeometryProxy) -> some View {
        if geo.size.height > geo.size.width { tallHeader.strataOccupied() } else { wideHeader.strataOccupied() }
    }
    private var tallHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { StrataStatusPill(); Spacer(minLength: 8); toolbarButtons }
            if let app = selected {
                HStack(spacing: 12) {
                    headerTitle(app)
                    Spacer(minLength: 8)
                    playButtons(app, compact: true)
                }
                gameLine(app)
            }
        }.padding(.horizontal, 16)
    }
    /// Arcade: Omni's own things on top, the selected game in a bar at the bottom.
    @ViewBuilder private func arcadeHeader(_ geo: GeometryProxy) -> some View {
        if geo.size.height > geo.size.width {
            VStack(alignment: .leading, spacing: 8) {
                HStack { StrataStatusPill(); Spacer(minLength: 8); toolbarButtons }
                categoryTabs(selectedStyle: true)
            }.padding(.horizontal, 16).strataOccupied()
        } else {
            HStack(spacing: 14) { categoryTabs(selectedStyle: true); toolbarButtons; StrataStatusPill() }.strataOccupied()
        }
    }
    private func arcadeBar(_ app: LCAppModel) -> some View {
        StrataGameBar(app: app, name: customization.name(app), category: categoryName(app), favorite: favoriteKeys.contains(liveBoardAppKey(app)), place: "\(selectedIndex + 1) of \(filtered.count)", size: 19) { playButtons(app, compact: true) }
            .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 8)
            .liveBoardGlass(radius: 24, interactive: false)
    }
    private var audible: Bool { phase == .active || UIApplication.shared.applicationState == .active }
    private var menuItems: [StrataMenuPanel.Item] {
        var items: [StrataMenuPanel.Item] = []
        if display.canSend { items.append(.init(title: "Show on external display", symbol: "tv") { display.showOnExternal() }) }
        items.append(.init(title: "Add game", symbol: "plus.circle") { controller.stop(); addingGame = true })
        items.append(.init(title: "Customize", symbol: "paintbrush") { controller.stop(); customizing = true })
        items.append(.init(title: "Categories & visibility", symbol: "tag") { controller.stop(); editingLibrary = true })
        items.append(.init(title: "Manage apps", symbol: "square.grid.2x2") { controller.stop(); openManagement() })
        items.append(.init(title: "Choose Interface", symbol: "square.grid.3x3.fill") { controller.stop(); openInterface() })
        items.append(.init(title: "Settings", symbol: "gearshape") { controller.stop(); NotificationCenter.default.post(name: .strataOpenSettings, object: nil) })
        items.append(.init(title: "JIT setup", symbol: "bolt.fill") { controller.stop(); jitSetup = true })
        return items
    }
    private func headerTitle(_ app: LCAppModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: customization.name(app)).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("gallery.selected.title")
            Text("\(selectedIndex + 1) of \(filtered.count)").font(.caption).foregroundStyle(.white.opacity(0.6)).fixedSize()
        }
    }
    private var wideHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 12) {
                if let app = selected { headerTitle(app) }
                Spacer(minLength: 8)
                if let app = selected { playButtons(app, compact: true) }
                toolbarButtons.padding(.leading, 6)
                StrataStatusPill().padding(.leading, 6)
            }
            if let app = selected { gameLine(app) }
        }
    }
    /// Six or eight columns across the whole screen width, including the landscape safe-area margins; fewer in portrait.
    private func columnCount(_ geo: GeometryProxy) -> Int { geo.size.height > geo.size.width ? (style == .shelf ? 3 : 4) : (style == .shelf ? 6 : 8) }
    private func cellWidth(_ geo: GeometryProxy, spacing: CGFloat) -> CGFloat {
        let fullWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        return max(40, (fullWidth - 32 - spacing * CGFloat(columnCount(geo) - 1)) / CGFloat(columnCount(geo)))
    }
    private func fullGrid<Cell: View>(_ geo: GeometryProxy, spacing: CGFloat, fade: CGFloat, @ViewBuilder cell: @escaping (LCAppModel, Bool) -> Cell) -> some View {
        let fullWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let width = cellWidth(geo, spacing: spacing)
        let items = filtered, state = library, columns = columnCount(geo)
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: spacing), count: columns), alignment: .center, spacing: spacing + 4) {
                    ForEach(items, id: \.self) { app in
                        tileButton(app, side: width, radius: style == .shelf ? 8 : width * 0.22, visible: items, state: state) { cell(app, liveBoardAppKey(app) == selectedKey) }
                    }
                }
                .padding(.top, 24).padding(.bottom, max(16, fade))
                .frame(width: fullWidth)
            }
            .frame(width: fullWidth)
            .strataFade(top: 24, bottom: fade)
            .ignoresSafeArea(.container, edges: .horizontal)
            .onChange(of: selectedKey) { key in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo(key, anchor: .center) } }
            .onAppear { gridColumns = columns }
            .onChange(of: columns) { gridColumns = $0 }
        }
    }

    // MARK: Shelf — full-screen grid of large tiles, no categories
    private func shelf(_ geo: GeometryProxy) -> some View {
        let side = cellWidth(geo, spacing: 12)
        return ZStack(alignment: .topLeading) {
            gameGradient()
            VStack(alignment: .leading, spacing: 0) {
                header(geo).padding(.top, 8)
                fullGrid(geo, spacing: 12, fade: controller.connected ? 24 : 0) { app, isSelected in
                    // The selected tile is marked by its frame and scale only.
                    tileImage(app, side: side, radius: 8)
                        .overlay(RoundedRectangle(cornerRadius: icons.style.radius(8, size: side) + 2, style: .continuous).strokeBorder(.white, lineWidth: isSelected ? 3 : 0).padding(-3))
                        .scaleEffect(isSelected ? 1.05 : 1)
                        .zIndex(isSelected ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: isSelected)
                }
                if controller.connected { hints.padding(.bottom, 4) }
            }
        }
    }

    // MARK: Arcade — full-screen grid of rounded square tiles
    private func arcade(_ geo: GeometryProxy) -> some View {
        let cell = cellWidth(geo, spacing: 14)
        return ZStack(alignment: .topLeading) {
            gameGradient()
            VStack(alignment: .leading, spacing: 0) {
                arcadeHeader(geo).padding(.top, 8)
                fullGrid(geo, spacing: 14, fade: 28) { app, isSelected in
                    tileImage(app, side: cell, radius: cell * 0.22)
                        .overlay(RoundedRectangle(cornerRadius: icons.style.radius(cell * 0.22, size: cell) + 4, style: .continuous).strokeBorder(.white, lineWidth: isSelected ? 3 : 0).padding(-5))
                        .scaleEffect(isSelected ? 1.08 : 1)
                        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
                }
                if let app = selected { arcadeBar(app).padding(.horizontal, 12).padding(.bottom, 6).strataOccupied() }
            }
        }
    }

    // MARK: My Interface — the parts the user placed
    private var ownDesign: StrataOwnDesign { editor.draft ?? StrataOwnEditor.saved(savedOwn).current(ownWide) }
    /// How far up and down go: a row of the first grid, or nowhere in a design with only rows.
    private var ownStep: Int { ownDesign.blocks(ownWide).first { $0.kind == .grid }?.columns ?? 1 }
    private func startEditing() { editor.start(StrataOwnEditor.saved(savedOwn).current(ownWide), wide: ownWide); bind() }
    private func own(_ geo: GeometryProxy) -> some View {
        let turned = geo.size.width > geo.size.height, active = editor.active
        let wide = active ? editor.wide : turned
        let fit = StrataOwnFit(geo, editing: active, wide: wide)
        return ZStack {
            gameGradient()
            if active { Color.black.opacity(0.65).ignoresSafeArea() }
            else { Color.clear.contentShape(Rectangle()).onLongPressGesture(minimumDuration: 0.5) { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); startEditing() } }
            ownCanvas(fit, wide: wide, edges: active ? EdgeInsets() : geo.safeAreaInsets)
                .scaleEffect(fit.scale).position(fit.center)
            if active { StrataOwnTools(editor: editor, size: geo.size) }
            else if filtered.isEmpty { Text("No games here. Add one, or change the category.").foregroundStyle(.white.opacity(0.7)).allowsHitTesting(false) }
            if !active { StrataOpenGames(side: 38).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .onAppear {
            ownWide = turned
            guard let editing, !editor.active else { return }
            editor.ended = ended; editor.start(editing, wide: turned)
        }
        .onChange(of: turned) { ownWide = $0 }
    }
    private func ownCanvas(_ fit: StrataOwnFit, wide: Bool, edges: EdgeInsets) -> some View {
        ZStack {
            if editor.active {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: gradientColors ?? lastGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1 / fit.scale))
                    .contentShape(Rectangle()).onTapGesture { editor.selected = nil }
            }
            ForEach(ownDesign.blocks(wide)) { block in ownBlock(block, fit, edges) }
            if editor.active { StrataOwnLines(editor: editor, size: fit.canvas, scale: fit.scale) }
        }
        .frame(width: fit.canvas.width, height: fit.canvas.height)
        .coordinateSpace(name: StrataOwnHandle.space)
    }
    private func ownBlock(_ block: StrataOwnDesign.Block, _ fit: StrataOwnFit, _ edges: EdgeInsets) -> some View {
        // Rows, grids and panels that reach the edge of the safe area go on to the edge of the screen.
        let bleeds = block.kind.games || block.kind == .panel, room = fit.canvas
        var edge = EdgeInsets()
        if bleeds {
            if block.x < 0.005 { edge.leading = edges.leading }
            if block.x + block.width > 0.995 { edge.trailing = edges.trailing }
            if block.kind != .row, block.y + block.height > 0.995 { edge.bottom = edges.bottom }
            if block.kind == .panel, block.y < 0.005 { edge.top = edges.top }
        }
        let inner = CGSize(width: room.width * block.width, height: room.height * block.height)
        let size = CGSize(width: inner.width + edge.leading + edge.trailing, height: inner.height + edge.top + edge.bottom)
        let x = room.width * block.x - edge.leading + size.width / 2, y = room.height * block.y - edge.top + size.height / 2
        let side: Alignment = !block.kind.aligns || block.align == .left ? .leading : block.align == .right ? .trailing : .center
        return ownContent(block, size, edge, side)
            .frame(width: size.width, height: size.height, alignment: side)
            .opacity(block.strength)
            .allowsHitTesting(!editor.active && block.kind != .panel)
            .background { if block.kind != .panel { Color.clear.strataOccupied() } }
            .overlay { if editor.active { StrataOwnHandle(block: block, canvas: room, scale: fit.scale, editor: editor) } }
            .position(x: x, y: y)
    }
    @ViewBuilder private func ownContent(_ block: StrataOwnDesign.Block, _ size: CGSize, _ edge: EdgeInsets, _ side: Alignment) -> some View {
        switch block.kind {
        case .row: ownRow(size, edge)
        case .grid: ownGrid(block, size, edge)
        case .picture: if let app = selected { let width = max(24, min(size.width, size.height)); tileImage(app, side: width, radius: width * 0.18).shadow(color: .black.opacity(0.4), radius: 16, y: 6) }
        case .title:
            if let app = selected {
                Text(verbatim: customization.name(app)).font(.system(size: min(64, max(14, size.height * (size.height > 90 ? 0.42 : 0.72))), weight: .bold)).lineLimit(size.height > 90 ? 2 : 1).minimumScaleFactor(0.4)
                    .multilineTextAlignment(block.align == .center ? .center : block.align == .right ? .trailing : .leading)
                    .shadow(color: .black.opacity(0.5), radius: 10).accessibilityIdentifier("gallery.selected.title")
            }
        case .facts: if let app = selected { gameLine(app, align: side, width: size.width) }
        case .play: if let app = selected { playButtons(app, compact: size.height < 46 || size.width < 180) }
        case .categories: categoryTabs(selectedStyle: true)
        case .buttons:
            let count = CGFloat(StrataDockButton.shown(savedButtons, mode: style.rawValue).count)
            let width = min(56, max(22, min(size.width / max(1, count), size.height * 1.15)))
            HStack(spacing: 0) {
                dockButtons { button in Image(systemName: button.symbol).font(.system(size: min(24, width * 0.46), weight: .semibold)).frame(width: width, height: max(30, min(size.height, 60))).contentShape(Rectangle()) }
            }.buttonStyle(.plain)
        case .status: StrataStatusPill()
        case .clock: ownClock(block, size)
        case .text:
            Text(block.text).font(.system(size: min(60, max(11, size.height * 0.62)), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.4).shadow(color: .black.opacity(0.4), radius: 6)
        case .panel: ownPanel(block, edge)
        }
    }
    private func ownClock(_ block: StrataOwnDesign.Block, _ size: CGSize) -> some View {
        TimelineView(.periodic(from: Date(), by: 10)) { context in
            VStack(alignment: block.align == .left ? .leading : block.align == .right ? .trailing : .center, spacing: 0) {
                Text(context.date, style: .time).font(.system(size: max(14, min(size.height * 0.62, size.width * 0.3)), weight: .light)).monospacedDigit()
                if size.height > 54 { Text(context.date, format: .dateTime.weekday(.wide).day().month()).font(.system(size: max(11, min(18, size.height * 0.17)), weight: .medium)).opacity(0.75) }
            }.lineLimit(1).minimumScaleFactor(0.4).shadow(color: .black.opacity(0.4), radius: 8)
        }
    }
    private func ownPanel(_ block: StrataOwnDesign.Block, _ edge: EdgeInsets) -> some View {
        let round: CGFloat = edge.leading + edge.trailing + edge.top + edge.bottom > 0 ? 0 : 22
        let shape = RoundedRectangle(cornerRadius: round, style: .continuous)
        return ZStack {
            switch block.tone {
            case .glass: shape.fill(.ultraThinMaterial)
            case .dark: shape.fill(Color.black.opacity(0.5))
            case .light: shape.fill(Color.white.opacity(0.2))
            case .game: shape.fill(LinearGradient(colors: gradientColors ?? lastGradient, startPoint: .top, endPoint: .bottom))
            }
            shape.strokeBorder(Color.white.opacity(round > 0 ? 0.12 : 0), lineWidth: 1)
        }
    }
    private func ownTile(_ app: LCAppModel, side: CGFloat, items: [LCAppModel], state: LiveBoardModeLibrary) -> some View {
        let isSelected = liveBoardAppKey(app) == selectedKey, radius = side * 0.16
        return tileButton(app, side: side, radius: radius, visible: items, state: state) {
            tileImage(app, side: side, radius: radius)
                .overlay(RoundedRectangle(cornerRadius: icons.style.radius(radius, size: side) + 3, style: .continuous).strokeBorder(.white, lineWidth: isSelected ? 3 : 0).padding(-4))
                .scaleEffect(isSelected ? 1.05 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: isSelected)
        }.zIndex(isSelected ? 1 : 0)
    }
    private func ownRow(_ size: CGSize, _ edge: EdgeInsets) -> some View {
        let side = max(32, size.height - 18), items = filtered, state = library
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: max(10, side * 0.1)) { ForEach(items, id: \.self) { app in ownTile(app, side: side, items: items, state: state) } }
                    .padding(.leading, 14 + edge.leading).padding(.trailing, 14 + edge.trailing)
            }
            .frame(width: size.width, height: size.height)
            .onAppear { proxy.scrollTo(selectedKey, anchor: .center) }
            .onChange(of: selectedKey) { key in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo(key, anchor: .center) } }
        }
    }
    private func ownGrid(_ block: StrataOwnDesign.Block, _ size: CGSize, _ edge: EdgeInsets) -> some View {
        let columns = max(1, block.columns), gap: CGFloat = 12, items = filtered, state = library
        let room = size.width - edge.leading - edge.trailing - 20 - gap * CGFloat(columns - 1)
        let side = max(26, room / CGFloat(columns))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: gap), count: columns), spacing: gap + 2) {
                    ForEach(items, id: \.self) { app in ownTile(app, side: side, items: items, state: state) }
                }
                .padding(.vertical, 18).padding(.bottom, edge.bottom)
                .padding(.leading, 10 + edge.leading).padding(.trailing, 10 + edge.trailing)
            }
            .frame(width: size.width, height: size.height)
            // At the edge of the screen it simply runs off.
            .strataFade(top: block.y > 0.005 ? 18 : 0, bottom: edge.bottom > 0 || block.y + block.height > 0.995 ? 0 : 18)
            .onAppear { proxy.scrollTo(selectedKey, anchor: .center) }
            .onChange(of: selectedKey) { key in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo(key, anchor: .center) } }
        }
    }

    // MARK: Options panel (shared)
    private func actions(_ app: LCAppModel) -> [StrataMenuPanel.Item] {
        let key = liveBoardAppKey(app)
        return StrataGameMenu.items(app, favorite: favoriteKeys.contains(key), launch: { details = false; activate(app) },
                                    performance: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app, page: .performance) },
                                    design: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app) },
                                    toggleFavorite: { details = false; toggleFavorite(key) },
                                    category: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app, page: .category) },
                                    settings: { details = false; controller.stop(); manage(app) })
    }
    private func detailsPanel(_ app: LCAppModel, height: CGFloat) -> some View {
        let list = actions(app)
        return ZStack(alignment: .trailing) {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { details = false }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    LiveBoardIconImage(app: app, dark: false).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading) {
                        Text(verbatim: customization.name(app)).font(.headline).lineLimit(1)
                        Text(categoryName(app) + (app.appInfo.version().map { " · " + $0 } ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.offset) { index, action in
                                Button(action: action.action) {
                                    HStack(spacing: 10) { Image(systemName: action.symbol).frame(width: 24); Text(action.title); Spacer(minLength: 0) }
                                        .padding(10).frame(minHeight: 46)
                                        .background(detailsIndex == index ? .white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                                }.buttonStyle(.plain).id(index)
                            }
                        }
                    }.onChange(of: detailsIndex) { proxy.scrollTo($0) }
                }
                Button { details = false } label: { Text("Close").frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle()) }
            }
            .padding(16).frame(width: 330).frame(maxHeight: min(380, max(160, height - 24)))
            .liveBoardGlass(radius: 24, interactive: false).contentShape(Rectangle()).onTapGesture {}.padding(.trailing, 16)
        }.accessibilityAddTraits(.isModal)
    }
    // MARK: Behaviour
    private func toggleFavorite(_ key: String) {
        var keys = favoriteKeys
        if keys.contains(key) { keys.removeAll { $0 == key } } else { keys.append(key) }
        if let data = try? JSONEncoder().encode(keys), let text = String(data: data, encoding: .utf8) { favorites = text }
    }
    private func showDetails() { guard selected != nil else { return }; detailsIndex = 0; details = true }
    private func activate(_ app: LCAppModel) {
        guard !busy else { return }; busy = true; controller.stop(); if sounds { audio.play(.select) }; launch(app)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { busy = false }
    }
    private func select(_ index: Int) {
        let items = filtered
        guard items.indices.contains(index) else { return }
        selectedKey = liveBoardAppKey(items[index])
    }
    private func changeCategory(_ delta: Int) {
        guard style != .shelf else { return }
        let all: [String?] = [nil] + library.visibleCategories(apps).map { Optional($0) }
        let current = all.firstIndex(of: category) ?? 0
        category = all[(current + delta + all.count) % all.count]
    }
    private func bind() {
        guard visible, !editingLibrary, !jitSetup, !addingGame, !customizing, !menuPanel, gameSheet == nil, !busy else { return }
        controller.onCommand = { command in
            if style == .mine, editor.active { editor.handle(command); return }
            if details {
                let count = selected.map { actions($0).count } ?? 0
                switch command {
                case .up: detailsIndex = max(0, detailsIndex - 1)
                case .down: detailsIndex = min(max(0, count - 1), detailsIndex + 1)
                case .confirm: if let app = selected { let list = actions(app); if list.indices.contains(detailsIndex) { list[detailsIndex].action() } }
                case .back, .details, .menu: details = false
                default: break
                }
                return
            }
            let index = selectedIndex
            let step = style == .mine ? ownStep : max(1, gridColumns)
            switch command {
            case .left: select(index - 1)
            case .right: select(index + 1)
            case .up: if step > 1 { select(index - step) }
            case .down: if step > 1 { select(min(filtered.count - 1, index + step)) }
            case .confirm: if let app = selected { activate(app) }
            case .details: showDetails()
            case .favorite: if let app = selected { toggleFavorite(liveBoardAppKey(app)) }
            case .previousSection: changeCategory(-1)
            case .nextSection: changeCategory(1)
            case .back: controller.stop(); openInterface()
            case .menu: controller.stop(); menuPanel = true
            }
        }
        controller.start()
    }
}
