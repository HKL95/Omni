import SwiftUI

/// Shelf, Arcade, Cover Flow, Wheel, Theater and the one the user puts together. They share one engine (selection, controller, sounds,
/// universal categories, shared order, launch options, artwork) and differ only in layout.
/// Artwork is reused from the existing interfaces: backgrounds from Cinematic/Big Picture, posters from
/// Big Picture, square covers from Switchboard.
enum StrataGalleryStyle: String, CaseIterable {
    case shelf, arcade, coverFlow, wheel, theater, orbit, deck, bookshelf, cartridge, journey, mine
    /// Shows posters, not icons.
    var posters: Bool { self == .coverFlow || self == .theater }
    /// One game after another: left and up go back, right and down go on.
    var inLine: Bool { self == .orbit || self == .deck || self == .cartridge || self == .journey }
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
    /// How far the finger has moved Cover Flow or the Wheel, in games.
    @State private var dragged: CGFloat = 0
    /// Letting go after a flick must not also count as a tap on the game under the finger.
    @State private var flicking = false
    @GestureState private var fingerDown = false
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
                case .coverFlow: coverFlow(geo)
                case .wheel: wheel(geo)
                case .theater: theater(geo)
                case .orbit: orbit(geo)
                case .deck: deck(geo)
                case .bookshelf: bookshelf(geo)
                case .cartridge: cartridge(geo)
                case .journey: journey(geo)
                case .mine: own(geo)
                }
                if details, let app = selected { detailsPanel(app, height: geo.size.height).transition(.opacity) }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .background(StrataRotationLock())
        .onChange(of: fingerDown) { down in
            guard !down else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                guard !fingerDown else { return }
                flicking = false
                // The system took the touch away, so the flick never ended.
                if dragged != 0 { withAnimation(turning) { dragged = 0 } }
            }
        }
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
            .buttonStyle(.plain).id(key)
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
        if geo.size.height > geo.size.width { tallHeader } else { wideHeader }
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
            }.padding(.horizontal, 16)
        } else {
            HStack(spacing: 14) { categoryTabs(selectedStyle: true); toolbarButtons; StrataStatusPill() }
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
        items.append(.init(title: "Add & delete apps", symbol: "square.grid.2x2") { controller.stop(); NotificationCenter.default.post(name: .strataOpenSettings, object: "manage") })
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
                if let app = selected { arcadeBar(app).padding(.horizontal, 12).padding(.bottom, 6) }
            }
        }
    }

    // MARK: Cover Flow, Wheel and Theater — adapted from Strata 5.0 by huzaifahshahid71-ops (AGPL-3.0)
    private var turning: Animation? { reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86) }
    private var nothingHere: some View {
        Text("No games here. Add one, or change the category.").foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(24)
    }
    /// A poster, or the game's icon when it has none.
    private func poster(_ app: LCAppModel, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color(white: 0.16)
            // The game's portrait background is its poster.
            if let image = artwork.image(for: liveBoardAppKey(app), kind: .tall) ?? artwork.image(for: liveBoardAppKey(app), kind: .portrait) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                let side = min(width, height) * 0.62
                if let colors = StrataGameColors.gradient(artwork, app: app) { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing) }
                LiveBoardIconImage(app: app, dark: false).frame(width: side, height: side).strataIcon(radius: side * 0.22, size: side)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    private func turnedButton<Label: View>(_ app: LCAppModel, @ViewBuilder label: () -> Label) -> some View {
        let key = liveBoardAppKey(app)
        return Button { guard !flicking else { return }; if selectedKey == key { activate(app) } else { selectedKey = key } } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel(customization.name(app))
            .accessibilityIdentifier("gallery.tile." + key)
            .accessibilityAddTraits(key == selectedKey ? .isSelected : [])
            .contextMenu {
                ForEach(actions(app)) { item in Button(item.title.ui, systemImage: item.symbol, action: item.action) }
            }
    }
    /// Games near the selected one with their distance from the middle, which includes the finger's movement.
    private func nearby(_ reach: Int) -> [(app: LCAppModel, distance: CGFloat)] {
        let items = filtered, middle = CGFloat(selectedIndex) - dragged
        return items.indices.filter { abs(CGFloat($0) - middle) <= CGFloat(reach) }.map { (items[$0], CGFloat($0) - middle) }
    }
    private func flick(_ step: CGFloat, vertical: Bool) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($fingerDown) { _, down, _ in down = true }
            .onChanged { value in
                flicking = true
                let moved = (vertical ? value.translation.height : value.translation.width) / step
                // Past the first and last game it only gives a little.
                let low = CGFloat(selectedIndex - filtered.count + 1), high = CGFloat(selectedIndex)
                dragged = moved > high ? high + (moved - high) * 0.25 : moved < low ? low + (moved - low) * 0.25 : moved
            }
            .onEnded { value in
                let thrown = (vertical ? value.predictedEndTranslation.height : value.predictedEndTranslation.width) / step
                let target = min(max(0, filtered.count - 1), max(0, selectedIndex - Int(thrown.rounded())))
                withAnimation(turning) { dragged = 0; select(target) }
            }
    }
    private func showcase<Content: View>(_ geo: GeometryProxy, tabs: Bool, @ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) {
            gameGradient()
            VStack(alignment: .leading, spacing: 6) {
                header(geo).padding(.top, 8)
                if tabs { categoryTabs(selectedStyle: true).padding(.horizontal, 16) }
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
                if controller.connected { hints.padding(.bottom, 4) }
            }
        }
    }
    /// Posters turning in 3D over their reflections.
    private func coverFlow(_ geo: GeometryProxy) -> some View {
        let tall = geo.size.height > geo.size.width
        let height = max(90, tall ? min(geo.size.height * 0.36, geo.size.width * 0.75) : geo.size.height * 0.45), width = height * 0.68
        return showcase(geo, tabs: true) {
            ZStack {
                if filtered.isEmpty { nothingHere }
                ForEach(nearby(6), id: \.app) { item in coverCard(item.app, distance: item.distance, width: width, height: height) }
            }
            .animation(turning, value: selectedKey)
            .contentShape(Rectangle())
            .simultaneousGesture(flick(width * 0.6, vertical: false))
        }
    }
    private func coverCard(_ app: LCAppModel, distance: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let near = max(-1, min(1, distance))
        let shift: CGFloat = near * width * 0.86 + (distance - near) * width * 0.46
        return turnedButton(app) {
            VStack(spacing: 3) {
                poster(app, width: width, height: height)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                poster(app, width: width, height: height)
                    .scaleEffect(x: 1, y: -1).frame(height: height * 0.22, alignment: .top).clipped()
                    .mask(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
        }
        .brightness(Double(-0.3 * abs(near)))
        .rotation3DEffect(.degrees(Double(-near) * 58), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        .scaleEffect(1.08 - 0.2 * abs(near))
        .offset(x: shift)
        .zIndex(Double(10 - abs(distance)))
    }
    /// Icons on a turning wheel at the left edge.
    private func wheel(_ geo: GeometryProxy) -> some View {
        showcase(geo, tabs: true) {
            GeometryReader { room in
                let tall = room.size.height > room.size.width
                let side = max(44, min(tall ? room.size.width * 0.24 : room.size.height * 0.34, 130))
                let radius = max(side * 3, room.size.height * 0.75), step = Double(side * 1.15 / radius)
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1.5).frame(width: radius * 2, height: radius * 2)
                        .position(x: side - radius, y: room.size.height / 2).allowsHitTesting(false)
                    ForEach(nearby(4), id: \.app) { item in
                        let angle = Double(item.distance) * step
                        let x: CGFloat = side - radius + radius * CGFloat(cos(angle))
                        let y: CGFloat = room.size.height / 2 + radius * CGFloat(sin(angle))
                        wheelTile(item.app, distance: item.distance, side: side).position(x: x, y: y)
                            .zIndex(Double(10 - abs(item.distance)))
                    }
                    if filtered.isEmpty { nothingHere }
                }
                .animation(turning, value: selectedKey)
                .frame(width: room.size.width, height: room.size.height)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(flick(side * 1.15, vertical: true))
            }
        }
    }
    private func wheelTile(_ app: LCAppModel, distance: CGFloat, side: CGFloat) -> some View {
        let near = min(1, abs(distance)), radius = side * 0.22
        return turnedButton(app) {
            tileImage(app, side: side, radius: radius)
                .overlay(RoundedRectangle(cornerRadius: icons.style.radius(radius, size: side) + 4, style: .continuous).strokeBorder(.white, lineWidth: 3).padding(-5).opacity(Double(1 - near)))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
        .scaleEffect(1.2 - 0.4 * near)
        .opacity(Double(max(0, 1.05 - 0.2 * abs(distance))))
    }
    /// One row of posters for each category.
    private var theaterRows: [(name: String, apps: [LCAppModel])] {
        let state = library, items = filtered
        var result = state.visibleCategories(apps).map { name in (name: name, apps: items.filter { state.assignments[liveBoardAppKey($0)] == name }) }
        let placed = Set(result.flatMap { $0.apps }.map(liveBoardAppKey))
        result.append((name: result.contains { !$0.apps.isEmpty } ? "More" : "All", apps: items.filter { !placed.contains(liveBoardAppKey($0)) }))
        return result.filter { !$0.apps.isEmpty }
    }
    private func theaterPlace(_ rows: [(name: String, apps: [LCAppModel])]) -> (row: Int, column: Int)? {
        guard let key = selected.map(liveBoardAppKey) else { return nil }
        for (row, value) in rows.enumerated() {
            if let column = value.apps.firstIndex(where: { liveBoardAppKey($0) == key }) { return (row, column) }
        }
        return nil
    }
    private func moveInTheater(rows deltaRow: Int, columns deltaColumn: Int) {
        let rows = theaterRows
        guard let place = theaterPlace(rows), rows.indices.contains(place.row + deltaRow) else { return }
        let row = rows[place.row + deltaRow].apps
        let column = deltaRow == 0 ? place.column + deltaColumn : min(place.column, row.count - 1)
        if row.indices.contains(column) { selectedKey = liveBoardAppKey(row[column]) }
    }
    private func theater(_ geo: GeometryProxy) -> some View {
        let tall = geo.size.height > geo.size.width
        let height = max(84, tall ? geo.size.width * 0.4 : geo.size.height * 0.34), width = height * 0.68
        let rows = theaterRows
        return showcase(geo, tabs: false) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        if rows.isEmpty { nothingHere }
                        ForEach(rows, id: \.name) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.name).font(.headline).padding(.horizontal, 16)
                                theaterRow(row.apps, width: width, height: height)
                            }.id("row:" + row.name)
                        }
                    }.padding(.bottom, 16)
                }
                .onChange(of: selectedKey) { _ in
                    guard let place = theaterPlace(rows) else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { proxy.scrollTo("row:" + rows[place.row].name, anchor: .center) }
                }
            }
        }
    }
    private func theaterRow(_ items: [LCAppModel], width: CGFloat, height: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items, id: \.self) { app in
                        let isSelected = liveBoardAppKey(app) == selected.map(liveBoardAppKey)
                        turnedButton(app) {
                            poster(app, width: width, height: height)
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: isSelected ? 3 : 0).padding(-3))
                                .scaleEffect(isSelected ? 1.04 : 1)
                                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: isSelected)
                        }.id(liveBoardAppKey(app))
                    }
                }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            .frame(height: height + 16)
            .onChange(of: selectedKey) { key in
                guard items.contains(where: { liveBoardAppKey($0) == key }) else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(key, anchor: .center) }
            }
        }
    }

    // MARK: Orbit — the chosen game in the middle, the others circling it
    private func orbit(_ geo: GeometryProxy) -> some View {
        showcase(geo, tabs: true) {
            GeometryReader { room in
                let big = min(room.size.width * 0.42, room.size.height * 0.46, 220), small = big * 0.38
                let centre = CGPoint(x: room.size.width / 2, y: room.size.height / 2)
                let across = max(big * 0.8, room.size.width / 2 - small * 0.8), down = max(big * 0.75, room.size.height / 2 - small * 0.8)
                ZStack {
                    Ellipse().strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [3, 7])).frame(width: across * 2, height: down * 2).position(centre).allowsHitTesting(false)
                    ForEach(nearby(5), id: \.app) { item in
                        let distance = item.distance, away = min(1, abs(distance))
                        // The chosen one sits in the middle; the next ones start at the bottom and go round.
                        let angle = Double.pi / 2 - Double(distance) * 0.55
                        let x = centre.x + across * CGFloat(cos(angle)) * away, y = centre.y + down * CGFloat(sin(angle)) * away
                        let side = big - (big - small) * away
                        turnedButton(item.app) {
                            tileImage(item.app, side: side, radius: side * 0.5)
                                .overlay(Circle().strokeBorder(.white.opacity(Double(1 - away)), lineWidth: 3).padding(-6))
                                .shadow(color: .black.opacity(0.55), radius: 10, y: 5)
                        }
                        .opacity(Double(max(0.25, 1 - 0.13 * abs(distance))))
                        .position(x: x, y: y).zIndex(Double(10 - abs(distance)))
                    }
                    if filtered.isEmpty { nothingHere }
                }
                .animation(turning, value: selectedKey)
                .contentShape(Rectangle())
                .simultaneousGesture(flick(big * 0.5, vertical: false))
            }
        }
    }
    // MARK: Card deck — a hand of cards, flicked through one by one
    private func deck(_ geo: GeometryProxy) -> some View {
        showcase(geo, tabs: true) {
            GeometryReader { room in
                let height = min(room.size.height * 0.86, room.size.width * 0.9), width = height * 0.68
                ZStack {
                    ForEach(nearby(4).filter { $0.distance > -1.5 }, id: \.app) { item in
                        let distance = item.distance, behind = max(0, distance), gone = max(0, -distance)
                        turnedButton(item.app) {
                            poster(item.app, width: width, height: height)
                                .overlay(alignment: .bottom) {
                                    Text(verbatim: customization.name(item.app)).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                                        .padding(10).frame(maxWidth: .infinity).background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.75), lineWidth: 3))
                                .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                        }
                        .scaleEffect(1 - 0.07 * behind)
                        .rotationEffect(.degrees(Double(behind * 5 - gone * 22)), anchor: .bottom)
                        .offset(x: behind * width * 0.16 - gone * width * 1.25, y: -behind * 10)
                        .brightness(Double(-0.12 * behind))
                        .opacity(Double(1 - max(0, gone - 0.6) * 2))
                        .zIndex(Double(20 - distance))
                    }
                    if filtered.isEmpty { nothingHere }
                }
                .frame(width: room.size.width, height: room.size.height)
                .animation(turning, value: selectedKey)
                .contentShape(Rectangle())
                .simultaneousGesture(flick(width * 0.5, vertical: false))
            }
        }
    }
    // MARK: Bookshelf — spines on wooden shelves; the chosen one shows its cover
    private func bookshelf(_ geo: GeometryProxy) -> some View {
        showcase(geo, tabs: true) {
            GeometryReader { room in
                let height = min(150, max(92, room.size.height * 0.34)), spine = height * 0.3, cover = height * 0.68
                let perShelf = max(3, Int((room.size.width - 32 - cover) / (spine + 3)))
                let items = filtered
                let shelves = stride(from: 0, to: items.count, by: perShelf).map { Array(items[$0..<min(items.count, $0 + perShelf)]) }
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 22) {
                            if items.isEmpty { nothingHere }
                            ForEach(shelves.indices, id: \.self) { number in
                                VStack(spacing: 0) {
                                    HStack(alignment: .bottom, spacing: 3) {
                                        ForEach(shelves[number], id: \.self) { app in book(app, height: height, spine: spine, cover: cover) }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 16)
                                    // The board they stand on.
                                    LinearGradient(colors: [Color(red: 0.62, green: 0.42, blue: 0.24), Color(red: 0.33, green: 0.2, blue: 0.1)], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 13).shadow(color: .black.opacity(0.6), radius: 6, y: 6).padding(.horizontal, 6)
                                }.id(number)
                            }
                        }.padding(.vertical, 14)
                    }
                    .onChange(of: selectedKey) { _ in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(selectedIndex / perShelf, anchor: .center) } }
                }
                .onAppear { gridColumns = perShelf }
                .onChange(of: perShelf) { gridColumns = $0 }
            }
        }
    }
    private func book(_ app: LCAppModel, height: CGFloat, spine: CGFloat, cover: CGFloat) -> some View {
        let chosen = liveBoardAppKey(app) == selected.map(liveBoardAppKey)
        let colors = StrataGameColors.gradient(artwork, app: app) ?? [Color(white: 0.4), Color(white: 0.2)]
        return turnedButton(app) {
            if chosen {
                poster(app, width: cover, height: height).shadow(color: .black.opacity(0.6), radius: 8, y: 4)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white, lineWidth: 2.5))
                    .offset(y: -8)
            } else {
                ZStack {
                    LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [.white.opacity(0.28), .clear, .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
                    Text(verbatim: customization.name(app)).font(.system(size: spine * 0.34, weight: .bold)).lineLimit(1)
                        .frame(width: height - spine - 14).rotationEffect(.degrees(-90)).fixedSize().frame(width: spine, height: height - spine - 14)
                        .offset(y: -spine * 0.5).shadow(color: .black.opacity(0.7), radius: 1)
                    LiveBoardIconImage(app: app, dark: false).frame(width: spine - 8, height: spine - 8).clipShape(RoundedRectangle(cornerRadius: 4))
                        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 5)
                }
                .frame(width: spine, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: chosen)
    }
    // MARK: Cartridge — pick a cartridge, and it sits in the console
    private func cartridge(_ geo: GeometryProxy) -> some View {
        showcase(geo, tabs: true) {
            GeometryReader { room in
                let small = max(58, min(room.size.height * 0.2, 96)), large = max(90, min(room.size.height * 0.4, room.size.width * 0.4, 180))
                VStack(spacing: 10) {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(filtered, id: \.self) { app in
                                    let chosen = liveBoardAppKey(app) == selected.map(liveBoardAppKey)
                                    turnedButton(app) { cart(app, side: small).opacity(chosen ? 0.3 : 1) }.id(liveBoardAppKey(app))
                                }
                            }.padding(.horizontal, 16)
                        }
                        .frame(height: small * 1.35)
                        .onChange(of: selectedKey) { key in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(key, anchor: .center) } }
                    }
                    Spacer(minLength: 0)
                    if let app = selected {
                        VStack(spacing: -large * 0.16) {
                            cart(app, side: large).id(liveBoardAppKey(app))
                                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                                Capsule().fill(Color.black.opacity(0.8)).frame(width: large * 1.25, height: 9).offset(y: -large * 0.13)
                                HStack {
                                    Circle().fill(busy ? Color.orange : .green).frame(width: 9, height: 9).shadow(color: busy ? .orange : .green, radius: 6)
                                    Text(verbatim: customization.name(app)).font(.subheadline.weight(.bold)).lineLimit(1)
                                    Spacer()
                                    Button { activate(app) } label: { Image(systemName: "power").font(.title3.weight(.bold)).frame(width: 44, height: 36).contentShape(Rectangle()) }
                                        .buttonStyle(.plain).accessibilityLabel("Play " + customization.name(app))
                                }.padding(.horizontal, 18).offset(y: large * 0.08)
                            }
                            .frame(width: min(room.size.width - 24, large * 2.1), height: large * 0.55).zIndex(1)
                        }
                        .animation(turning, value: selectedKey)
                    } else { nothingHere }
                }.frame(width: room.size.width, height: room.size.height).padding(.bottom, 4)
            }
        }
    }
    private func cart(_ app: LCAppModel, side: CGFloat) -> some View {
        VStack(spacing: side * 0.06) {
            HStack(spacing: side * 0.05) { ForEach(0..<5, id: \.self) { _ in Capsule().fill(.black.opacity(0.28)).frame(width: side * 0.07, height: side * 0.1) } }
            tileImage(app, side: side * 0.78, radius: side * 0.06)
        }
        .padding(side * 0.11)
        .background(LinearGradient(colors: StrataGameColors.gradient(artwork, app: app) ?? [Color(white: 0.55), Color(white: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: side * 0.13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: side * 0.13, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
    }
    // MARK: Journey — your games along the time you last played them
    private var journeyStages: [(name: String, apps: [LCAppModel])] {
        let now = Date(), calendar = Calendar.current
        let items = filtered.sorted { ($0.appInfo.lastLaunched as Date? ?? .distantPast) > ($1.appInfo.lastLaunched as Date? ?? .distantPast) }
        func stage(_ app: LCAppModel) -> String {
            guard let date = app.appInfo.lastLaunched as Date? else { return "Not played yet" }
            if calendar.isDateInToday(date) { return "Today" }
            if now.timeIntervalSince(date) < 7 * 86_400 { return "This week" }
            return now.timeIntervalSince(date) < 31 * 86_400 ? "This month" : "Earlier"
        }
        return ["Today", "This week", "This month", "Earlier", "Not played yet"].compactMap { name in
            let inside = items.filter { stage($0) == name }
            return inside.isEmpty ? nil : (name: name, apps: inside)
        }
    }
    private func moveInJourney(_ step: Int) {
        let line = journeyStages.flatMap { $0.apps }.map(liveBoardAppKey)
        guard let at = line.firstIndex(of: selected.map(liveBoardAppKey) ?? "") else { if let first = line.first { selectedKey = first }; return }
        if line.indices.contains(at + step) { selectedKey = line[at + step] }
    }
    private func journey(_ geo: GeometryProxy) -> some View {
        let hours = StrataPlaytime.shared.log.totals
        let stages = journeyStages
        return showcase(geo, tabs: true) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if stages.isEmpty { nothingHere }
                        ForEach(stages, id: \.name) { stage in
                            Text(stage.name).font(.headline).padding(.leading, 52).padding(.vertical, 8)
                            ForEach(stage.apps, id: \.self) { app in
                                let key = liveBoardAppKey(app), chosen = key == selected.map(liveBoardAppKey)
                                turnedButton(app) {
                                    HStack(spacing: 14) {
                                        ZStack {
                                            Rectangle().fill(.white.opacity(0.25)).frame(width: 2)
                                            Circle().fill(chosen ? Color.yellow : .white.opacity(0.75)).frame(width: chosen ? 14 : 9, height: chosen ? 14 : 9)
                                        }.frame(width: 20)
                                        tileImage(app, side: chosen ? 58 : 44, radius: 11)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: customization.name(app)).font(chosen ? .headline : .subheadline).lineLimit(1)
                                            let time = hours[key] ?? 0
                                            Text([time >= 60 ? StrataPlaytimeLog.text(time) + " played" : "", StrataJournal.entry(key).summary].filter { !$0.isEmpty }.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 16).frame(height: chosen ? 70 : 54)
                                    .background(.white.opacity(chosen ? 0.14 : 0)).contentShape(Rectangle())
                                }.id(key)
                            }
                        }
                    }.padding(.bottom, 16)
                }
                .onChange(of: selectedKey) { key in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(key, anchor: .center) } }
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
            .foregroundStyle(block.color == .usual || block.kind == .shape ? Color.white : block.color.paint)
            .frame(width: size.width, height: size.height, alignment: side)
            .opacity(block.strength)
            .allowsHitTesting(!editor.active && block.kind != .panel)
            .background { if block.kind != .panel { Color.clear } }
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
                Text(verbatim: customization.name(app)).font(.system(size: min(64, max(14, size.height * (size.height > 90 ? 0.42 : 0.72))), weight: .bold, design: block.face.design)).lineLimit(size.height > 90 ? 2 : 1).minimumScaleFactor(0.4)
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
            Text(block.text).font(.system(size: min(60, max(11, size.height * 0.62)), weight: .semibold, design: block.face.design)).lineLimit(1).minimumScaleFactor(0.4).shadow(color: .black.opacity(0.4), radius: 6)
        case .panel: ownPanel(block, edge)
        case .favorites: ownStrip(size, filtered.filter { favoriteKeys.contains(liveBoardAppKey($0)) }, empty: "Mark a game as favorite")
        case .recent:
            let last = StrataPlaytime.shared.log.last
            ownStrip(size, Array(filtered.filter { last[liveBoardAppKey($0)] != nil }.sorted { (last[liveBoardAppKey($0)] ?? 0) > (last[liveBoardAppKey($1)] ?? 0) }.prefix(12)), empty: "Play a game first")
        case .week: ownWeek(size)
        case .date:
            TimelineView(.periodic(from: Date(), by: 60)) { context in
                VStack(spacing: 0) {
                    Text(context.date, format: .dateTime.weekday(.abbreviated)).font(.system(size: max(9, size.height * 0.2), weight: .bold, design: block.face.design)).opacity(0.75)
                    Text(context.date, format: .dateTime.day()).font(.system(size: max(14, size.height * 0.52), weight: .bold, design: block.face.design))
                }.lineLimit(1).minimumScaleFactor(0.4).shadow(color: .black.opacity(0.4), radius: 6)
            }
        case .battery:
            TimelineView(.periodic(from: Date(), by: 60)) { _ in
                let level = ownBattery
                ownRing(size, level, symbol: "battery.100", label: "Battery")
            }
        case .storage: ownRing(size, ownStorage, symbol: "internaldrive.fill", label: "Storage used")
        case .shape: StrataOwnShape(block: block)
        case .sticker: Text(verbatim: block.text).font(.system(size: max(12, min(size.width, size.height) * 0.78))).lineLimit(1).minimumScaleFactor(0.3)
        }
    }
    private var ownBattery: Double {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return Double(max(0, UIDevice.current.batteryLevel))
    }
    private var ownStorage: Double {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        guard let total = values?.volumeTotalCapacity, total > 0, let free = values?.volumeAvailableCapacityForImportantUsage else { return 0 }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }
    private func ownRing(_ size: CGSize, _ part: Double, symbol: String, label: String) -> some View {
        let side = max(20, min(size.width, size.height) - 6), line = max(3, side * 0.09)
        return ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(part)).stroke(style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Image(systemName: symbol).font(.system(size: side * 0.2))
                Text("\(Int((part * 100).rounded()))%").font(.system(size: side * 0.2, weight: .bold, design: .rounded))
            }
        }
        .frame(width: side, height: side).accessibilityElement(children: .ignore).accessibilityLabel(label + " \(Int((part * 100).rounded())) percent")
    }
    private func ownWeek(_ size: CGSize) -> some View {
        let days = StrataPlaytime.shared.log.week(), most = max(1, days.map(\.seconds).max() ?? 1)
        return HStack(alignment: .bottom, spacing: max(2, size.width * 0.025)) {
            ForEach(days, id: \.date) { day in
                VStack(spacing: 3) {
                    Capsule().frame(height: max(3, (size.height - 18) * CGFloat(day.seconds / most))).opacity(day.seconds > 0 ? 1 : 0.3)
                    Text(day.date, format: .dateTime.weekday(.narrow)).font(.system(size: 10, weight: .semibold)).opacity(0.75)
                }.frame(maxWidth: .infinity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .accessibilityElement(children: .ignore).accessibilityLabel("Playtime this week")
    }
    /// A strip of a few games.
    @ViewBuilder private func ownStrip(_ size: CGSize, _ items: [LCAppModel], empty: String) -> some View {
        if items.isEmpty { Text(empty).font(.caption).opacity(0.6).frame(width: size.width, height: size.height) }
        else {
            let side = max(28, size.height - 12), state = library
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: max(8, side * 0.12)) { ForEach(items, id: \.self) { app in ownTile(app, side: side, items: items, state: state) } }.padding(.horizontal, 10)
            }.frame(width: size.width, height: size.height)
        }
    }
    private func ownClock(_ block: StrataOwnDesign.Block, _ size: CGSize) -> some View {
        TimelineView(.periodic(from: Date(), by: 10)) { context in
            VStack(alignment: block.align == .left ? .leading : block.align == .right ? .trailing : .center, spacing: 0) {
                Text(context.date, style: .time).font(.system(size: max(14, min(size.height * 0.62, size.width * 0.3)), weight: .light, design: block.face.design)).monospacedDigit()
                if size.height > 54 { Text(context.date, format: .dateTime.weekday(.wide).day().month()).font(.system(size: max(11, min(18, size.height * 0.17)), weight: .medium)).opacity(0.75) }
            }.lineLimit(1).minimumScaleFactor(0.4).shadow(color: .black.opacity(0.4), radius: 8)
        }
    }
    private func ownPanel(_ block: StrataOwnDesign.Block, _ edge: EdgeInsets) -> some View {
        let round: CGFloat = edge.leading + edge.trailing + edge.top + edge.bottom > 0 ? 0 : CGFloat(44 * block.round)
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
        return StrataGameMenu.items(app, launch: { details = false; activate(app) },
                                    performance: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app, page: .performance) }, controller: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app, page: .controller) },
                                    design: { details = false; controller.stop(); gameSheet = StrataGameSheet(app: app) })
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
        if style == .theater { moveInTheater(rows: delta, columns: 0); return }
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
            if style.inLine, command == .left || command == .up || command == .right || command == .down {
                let back = command == .left || command == .up
                if style == .journey { moveInJourney(back ? -1 : 1) } else { select(index + (back ? -1 : 1)) }
                return
            }
            switch command {
            case .left: if style == .theater { moveInTheater(rows: 0, columns: -1) } else { select(index - 1) }
            case .right: if style == .theater { moveInTheater(rows: 0, columns: 1) } else { select(index + 1) }
            case .up:
                if style == .theater { moveInTheater(rows: -1, columns: 0) }
                else if style == .wheel { select(index - 1) }
                else if style != .coverFlow, step > 1 { select(index - step) }
            case .down:
                if style == .theater { moveInTheater(rows: 1, columns: 0) }
                else if style == .wheel { select(index + 1) }
                else if style != .coverFlow, step > 1 { select(min(filtered.count - 1, index + step)) }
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
