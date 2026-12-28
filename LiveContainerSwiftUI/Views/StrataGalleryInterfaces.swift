import SwiftUI

/// Additional controller-first launcher interfaces. They share one engine (selection, controller, sounds,
/// universal categories, shared order, launch options, artwork) and differ only in layout.
/// Artwork is reused from the existing interfaces: backgrounds from Cinematic/Big Picture, posters from
/// Big Picture, square covers from Switchboard.
enum StrataGalleryStyle: String, CaseIterable {
    case shelf, arcade
    var isGrid: Bool { true }
}

struct StrataGalleryScreen: View {
    let style: StrataGalleryStyle
    let apps: [LCAppModel]
    let launch: (LCAppModel) -> Void
    let manage: (LCAppModel) -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void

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
    @ObservedObject private var looks = StrataLooks.shared
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var savedHomeName = ""
    @State private var newCategory = ""
    @State private var visible = false
    @State private var busy = false
    @State private var details = false
    @State private var detailsIndex = 0
    @State private var lastGradient: [Color] = [Color(white: 0.16), Color(white: 0.06)]


    private var libraries: [String: LiveBoardModeLibrary] { LiveBoardLibraryCache.decode(savedLibrary) }
    private var library: LiveBoardModeLibrary { LiveBoardSharedCategories.library(libraries, mode: style.rawValue) }
    private func update(_ change: (inout LiveBoardModeLibrary) -> Void) {
        var all = libraries; var state = library; change(&state); LiveBoardSharedCategories.store(state, mode: style.rawValue, into: &all)
        if let data = try? JSONEncoder().encode(all), let value = String(data: data, encoding: .utf8) { savedLibrary = value }
    }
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
        .strataGamePreview(selectedKey.isEmpty ? nil : selectedKey, active: visible && !busy)
        .sheet(isPresented: $customizing, onDismiss: bind) { StrataCustomizeView(app: selected, artwork: artwork, advanced: { EmptyView() }) }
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
        .sheet(isPresented: $editingLibrary, onDismiss: bind) { librarySheet.strataControllerPanel() }
        .sheet(isPresented: $jitSetup, onDismiss: bind) { LiveBoardJITSetup().strataControllerPanel() }
        .sheet(isPresented: $addingGame, onDismiss: bind) { StrataAddGameView().strataControllerPanel() }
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
                ForEach(actions(app)) { item in Button(item.title, systemImage: item.symbol, action: item.action) }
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
            }.padding(.vertical, 4)
        }
    }
    private var toolbarButtons: some View {
        HStack(spacing: 16) {
            ForEach(StrataDockButton.shown(savedButtons, mode: style.rawValue)) { button in
                if button == .layout {
                    StrataLayoutMenu(chooseInterface: { controller.stop(); openInterface() }, addGame: { controller.stop(); addingGame = true }, jitSetup: { controller.stop(); jitSetup = true },
                                     categories: { controller.stop(); editingLibrary = true }, customize: { controller.stop(); customizing = true }) { Image(systemName: button.symbol) }
                } else {
                    Button { press(button) } label: { Image(systemName: button.symbol).frame(minWidth: 28, minHeight: 36).contentShape(Rectangle()) }.accessibilityLabel(button.title)
                }
            }
        }.buttonStyle(.plain).font(.headline)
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
        HStack(spacing: 10) {
            Button { activate(app) } label: {
                Label(categoryName(app) == "Games" || categoryName(app) == "Ports" ? "Play" : "Open", systemImage: "play.fill")
                    .font(.system(size: compact ? 15 : 17, weight: .semibold)).padding(.horizontal, compact ? 16 : 22).frame(height: compact ? 38 : 46)
                    .background(Capsule().fill(Color.white)).foregroundStyle(.black)
            }.disabled(busy).accessibilityIdentifier("gallery.play")
            Button { showDetails() } label: {
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(width: compact ? 38 : 46, height: compact ? 38 : 46)
                    .background(Circle().fill(Color.white.opacity(0.18)))
            }.accessibilityLabel("Options").accessibilityIdentifier("gallery.options")
        }.buttonStyle(.plain)
    }
    private func titleBlock(_ app: LCAppModel, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(categoryName(app).uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.5)
                    .padding(.horizontal, 8).padding(.vertical, 4).background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                if favoriteKeys.contains(liveBoardAppKey(app)) { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                StrataPlaytimeLabel(key: liveBoardAppKey(app))
            }
            Text(customization.name(app)).font(.system(size: size, weight: .bold)).lineLimit(2).minimumScaleFactor(0.5)
                .shadow(color: .black.opacity(0.5), radius: 10)
                .accessibilityIdentifier("gallery.selected.title")
        }
    }

    // MARK: Background that follows the selected game's colours
    private var gradientColors: [Color]? { selected.flatMap { StrataGameColors.gradient(artwork, app: $0) } }
    private func gameGradient() -> some View {
        let colors = gradientColors ?? lastGradient
        let look = looks.backdrop(selected, video: selected.map { artwork.backdropMotion(for: liveBoardAppKey($0)) != nil } ?? false, store: artwork)
        return ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            StrataGameBackdrop(app: selected, artwork: artwork, playing: phase == .active && visible && !busy)
            StrataAmbientName(name: StrataHomeName.decode(savedHomeName), tint: StrataLooks.nameTint(look, app: selected, store: artwork), playing: phase == .active && visible && !busy && !details)
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: colors.description)
        .onChange(of: gradientColors?.description) { _ in if let next = gradientColors { lastGradient = next } }
        .onAppear { if let next = gradientColors { lastGradient = next } }
    }
    @ViewBuilder private func header(_ geo: GeometryProxy, tabs: Bool) -> some View {
        if geo.size.height > geo.size.width { tallHeader(tabs: tabs).strataOccupied() } else { wideHeader(geo, tabs: tabs).strataOccupied() }
    }
    private func tallHeader(tabs: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { StrataStatusPill(); Spacer(minLength: 8); toolbarButtons }
            if let app = selected {
                HStack(spacing: 12) {
                    headerTitle(app)
                    Spacer(minLength: 8)
                    playButtons(app, compact: true)
                }
            }
            if tabs { categoryTabs(selectedStyle: true) }
        }.padding(.horizontal, 16)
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
        VStack(alignment: .leading, spacing: 2) {
            Text(customization.name(app)).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("gallery.selected.title")
            Text(categoryName(app) + " · \(selectedIndex + 1) of \(filtered.count)").font(.caption).foregroundStyle(.white.opacity(0.7))
        }
    }
    private func wideHeader(_ geo: GeometryProxy, tabs: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let app = selected { headerTitle(app) }
            if tabs { categoryTabs(selectedStyle: true).frame(maxWidth: geo.size.width * 0.4) }
            Spacer(minLength: 8)
            if let app = selected { playButtons(app, compact: true) }
            toolbarButtons.padding(.leading, 6)
            StrataStatusPill().padding(.leading, 6)
        }
    }
    /// Six or eight columns across the whole screen width, including the landscape safe-area margins; fewer in portrait.
    private func columnCount(_ geo: GeometryProxy) -> Int { geo.size.height > geo.size.width ? (style == .shelf ? 3 : 4) : (style == .shelf ? 6 : 8) }
    private func cellWidth(_ geo: GeometryProxy, spacing: CGFloat) -> CGFloat {
        let fullWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        return max(40, (fullWidth - 32 - spacing * CGFloat(columnCount(geo) - 1)) / CGFloat(columnCount(geo)))
    }
    private func fullGrid<Cell: View>(_ geo: GeometryProxy, spacing: CGFloat, @ViewBuilder cell: @escaping (LCAppModel, Bool) -> Cell) -> some View {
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
                .padding(.vertical, 16)
                .frame(width: fullWidth)
            }
            .frame(width: fullWidth)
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
            VStack(alignment: .leading, spacing: 6) {
                header(geo, tabs: false).padding(.top, 8)
                fullGrid(geo, spacing: 12) { app, isSelected in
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
            VStack(alignment: .leading, spacing: 6) {
                header(geo, tabs: true).padding(.top, 8)
                fullGrid(geo, spacing: 14) { app, isSelected in
                    tileImage(app, side: cell, radius: cell * 0.22)
                        .overlay(RoundedRectangle(cornerRadius: icons.style.radius(cell * 0.22, size: cell) + 4, style: .continuous).strokeBorder(.white, lineWidth: isSelected ? 3 : 0).padding(-5))
                        .scaleEffect(isSelected ? 1.08 : 1)
                        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
                }
                if controller.connected { hints.padding(.bottom, 4) }
            }
        }
    }

    // MARK: Options panel (shared)
    private func actions(_ app: LCAppModel) -> [StrataMenuPanel.Item] {
        let key = liveBoardAppKey(app)
        return StrataGameMenu.items(app, favorite: favoriteKeys.contains(key), launch: { details = false; activate(app) },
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
                        Text(customization.name(app)).font(.headline).lineLimit(1)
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
    private var librarySheet: some View {
        NavigationView {
            Form {
                Section("Categories") {
                    HStack { TextField("New category", text: $newCategory); Button("Add") { update { _ = $0.addCategory(newCategory) }; newCategory = "" }.disabled(newCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                    ForEach(library.categories, id: \.self) { value in HStack { Text(value); Spacer(); Button("Remove") { update { $0.removeCategory(value) }; if category == value { category = nil } } } }
                }
                Section("Shown games") {
                    ForEach(apps, id: \.self) { app in
                        let key = liveBoardAppKey(app)
                        Toggle(customization.name(app), isOn: Binding(get: { !library.hidden.contains(key) }, set: { show in update { if show { $0.hidden.remove(key) } else { $0.hidden.insert(key) } } }))
                    }
                }
            }.navigationTitle("Library")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { editingLibrary = false } } }
        }.navigationViewStyle(.stack)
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
            let step = style.isGrid ? max(1, gridColumns) : 1
            switch command {
            case .left: select(index - 1)
            case .right: select(index + 1)
            case .up: if style.isGrid { select(index - step) }
            case .down: if style.isGrid { select(min(filtered.count - 1, index + step)) }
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
