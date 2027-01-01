import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

func liveBoardAppKey(_ app: LCAppModel) -> String {
    if let shortcut = app.appInfo as? StrataPhoneAppInfo { return "phone:" + shortcut.entryID.uuidString }
    if app.appInfo is BuiltInSideStoreAppInfo { return "builtin:sidestore" }
    return "\(app.uiIsShared ? "shared" : "local"):\(app.appInfo.relativeBundlePath ?? app.bundleIdentifier)"
}

struct LiveBoardHomeScreen: View {
    let apps: [LCAppModel]
    let launch: (LCAppModel) -> Void
    let manage: (LCAppModel) -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    let openTab: (LCTabIdentifier) -> Void
    let secondaryInstance: Bool
    @ObservedObject private var appCustomization = LiveBoardAppCustomization.shared
    @State private var jitSetup = false
    @State private var addingGame = false
    @ObservedObject private var display = StrataExternalDisplay.shared
    @State private var storageSetup = false
    @State private var memorySetup = false
    @State private var refreshSetup = false
    @State private var runtimeSetup = false
    @State private var frameGenSetup = false
    @ObservedObject private var toolsRefresh = StrataAutoRefresh.shared
    @StateObject private var toolsStorage = LCStorageManagementModel()
    @EnvironmentObject private var toolsSharedModel: SharedModel
    @State private var toolsMemory: [String: Any] = [:]
    @AppStorage("LiveBoardHomeCategories", store: LCUtils.appGroupUserDefault) private var homeCategories = "[\"Games\",\"Ports\",\"Tools\"]"

    @AppStorage(LiveBoardHomeLayout.storageKey(scheme: LCUtils.appUrlScheme()), store: LCUtils.appGroupUserDefault) private var savedLayout = ""
    @AppStorage("LiveBoardFavorites", store: LCUtils.appGroupUserDefault) private var favorites = "[]"
    @AppStorage("LiveBoardCategories", store: LCUtils.appGroupUserDefault) private var categories = "{}"
    @AppStorage("LiveBoardLargeIcons", store: LCUtils.appGroupUserDefault) private var largeIcons = false
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkIcons = false
    @AppStorage("LiveBoardWallpaperStyle", store: LCUtils.appGroupUserDefault) private var wallpaperStyle = "red"
    @AppStorage(StrataTheme.key, store: LCUtils.appGroupUserDefault) private var themeName = StrataTheme.none.rawValue
    @AppStorage("LiveBoardWallpaperFit", store: LCUtils.appGroupUserDefault) private var wallpaperFit = false
    @AppStorage("LiveBoardWallpaperDim", store: LCUtils.appGroupUserDefault) private var wallpaperDim = 0.1
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @AppStorage("LiveBoardReduceMotion", store: LCUtils.appGroupUserDefault) private var customReduceMotion = false
    private var reduceMotion: Bool { systemReduceMotion || customReduceMotion }
    @State private var layout = LiveBoardHomeLayout()
    @State private var page = 1
    @State private var pagerMotion = StrataHomePagerMotion()
    @ObservedObject private var widgetPhotos = LiveBoardWidgetPhotos.shared
    @State private var managingPages = false
    @State private var removingPage: Int?
    @State private var showingRemovePage = false
    @State private var addingWidget = false
    @State private var configuringWidget: LiveBoardHomeLayout.Widget?
    /// The widget being added, while its photo or video is chosen.
    @State private var newWidget: LiveBoardHomeLayout.Widget?
    @State private var addingApps = false
    @State private var dragged: String?
    @State private var hover: Hover?
    /// True from the first move of a drag, not from a long press that only opens a menu.
    @State private var moving = false
    @State private var turning: Task<Void, Never>?
    @State private var past: [LiveBoardHomeLayout] = []
    @State private var future: [LiveBoardHomeLayout] = []
    @State private var travelling = false
    @AppStorage("StrataWallpaperMovement", store: LCUtils.appGroupUserDefault) private var wallpaperMovement = "none"
    /// Where a dragged item would go: into an app as a folder, or beside it.
    private struct Hover: Equatable { enum Way { case folder, before, after, here }; let page: Int; let slot: Int; let way: Way }
    @State private var choosingWidgetPhoto = false
    @State private var widgetPhotoID: String?
    @State private var pendingWidgetPhoto = false
    @State private var editing = false
    /// Apps ticked while editing; they move, go into a folder or leave together.
    @State private var selected: Set<String> = []
    @State private var savesPage = false
    @State private var playtimePage = false
    @State private var holding = false
    @State private var dockTargeted = false
    /// Where the left page's widgets are now, to tell a press beside them from one on them.
    @State private var sideFrames = StrataFrameStore()
    @AppStorage(StrataAppleMusic.homeKey, store: LCUtils.appGroupUserDefault) private var homeSource = StrataAppleMusic.quiet
    @ObservedObject private var appleMusic = StrataAppleMusic.shared
    @AppStorage(StrataMusic.homeKey, store: LCUtils.appGroupUserDefault) private var homeMusic = true
    @State private var searching = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var customizing = false
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var splitInterfaces = false
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    @ObservedObject private var looks = StrataLooks.shared
    @StateObject private var artwork = LiveBoardArtworkStore()
    @State private var gameSheet: StrataGameSheet?
    @State private var editingLook = false
    @ObservedObject private var wallpapers = StrataWallpapers.shared
    @AppStorage("StrataSelectedWallpaper", store: LCUtils.appGroupUserDefault) private var selectedWallpaper = ""
    @AppStorage(StrataWallpapers.shuffleKey, store: LCUtils.appGroupUserDefault) private var wallpaperShuffle = StrataWallpapers.Shuffle.off
    @State private var wasAway = false
    /// The wallpaper that was held, to remove it.
    @State private var heldWallpaper: StrataWallpaper?
    @Environment(\.scenePhase) private var scenePhase
    @State private var importingWallpaper = false
    @State private var wallpaperImportBusy = false
    @State private var expandedCategory: String?
    @State private var choosingWallpaper = false
    @State private var wallpaper: UIImage?
    @State private var openFolder: String?
    @State private var folderPage = 0
    @State private var renameKey: String?
    @State private var renameValue = ""
    @State private var wallpaperError: String?

    private var appKeys: [String] { apps.map(liveBoardAppKey) }
    @State private var appMap: [String: LCAppModel] = [:]
    private var favoriteKeys: [String] { (try? JSONDecoder().decode([String].self, from: Data(favorites.utf8))) ?? [] }
    private var wallpaperURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LiveBoard", isDirectory: true).appendingPathComponent("wallpaper.jpg")
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                StrataPagingBackdrop(motion: pagerMotion, count: layout.pages.count,
                    sharp: AnyView(background), blurred: AnyView(wallpaperSurface(animate: false)))
                ZStack(alignment: .bottom) {
                    StrataHomePager(pages: pagerPages(width: geometry.size.width, height: geometry.size.height), selection: $page, motion: pagerMotion, scrollingEnabled: openFolder == nil && expandedCategory == nil && !searching, reduceMotion: reduceMotion, held: { index, place, down in held(index, place, down: down, width: geometry.size.width, height: geometry.size.height) })
                        .blur(radius: openFolder == nil ? 0 : 18)
                    StrataPagingDock(motion: pagerMotion, count: layout.pages.count, width: geometry.size.width,
                        content: AnyView(VStack(spacing: 0) {
                            HStack(spacing: 10) { pageControl; StrataOpenGames(side: 32) }.padding(.bottom, 18)
                            dock(width: geometry.size.width).padding(.horizontal, 12).padding(.bottom, -22)
                        }.blur(radius: openFolder == nil ? 0 : 18)))
                }
                .blur(radius: searching ? 14 : 0)
                .allowsHitTesting(!searching && expandedCategory == nil && openFolder == nil)
                .accessibilityHidden(searching || expandedCategory != nil || openFolder != nil)
                if editing && !searching {
                    VStack {
                        HStack {
                            if selected.isEmpty { editBar } else { selectionBar }
                        }.padding(.horizontal, 22)
                        Spacer()
                    }.padding(.top, 0)
                }
                if moving && openFolder == nil && expandedCategory == nil {
                    HStack { pageEdge(-1); Spacer(minLength: 0); pageEdge(1) }
                }
                if let name = expandedCategory { expandedCategoryView(name).zIndex(5) }
                if searching { searchOverlay(height: geometry.size.height) }
                if let id = openFolder, let folder = layout.folders.first(where: { $0.id == id }) {
                    folderOverlay(folder, width: geometry.size.width)
                }
            }
            .foregroundColor(.white)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                if !searching && !editing && openFolder == nil && expandedCategory == nil && page > 0 &&
                    value.translation.height > 65 && abs(value.translation.height) > abs(value.translation.width) * 1.4 {
                    beginSearch()
                }
            })
            .onChange(of: appKeys) { _ in reconcile() }
            .onChange(of: layout) { [layout] next in
                savedLayout = next.encoded; page = min(page, next.pages.count + 1)
                if travelling { travelling = false }
                else if editing && layout.initialized { past = Array((past + [layout]).suffix(30)); future = [] }
            }
            .onChange(of: editing) { on in if !on { past = []; future = []; selected = []; endDrag() } }
            .onAppear {
                // A second copy of Omni starts from the arrangement they used to share.
                layout = LiveBoardHomeLayout.decode(savedLayout.isEmpty ? LCUtils.appGroupUserDefault.string(forKey: "LiveBoardHomeLayout") ?? "" : savedLayout)
                if layout.initialized { widgetPhotos.purge(keeping: Set(layout.widgets.compactMap(\.photo))) }
                reconcile()
                fillSide()
                wallpaper = UIImage(contentsOfFile: wallpaperURL.path)
                wallpapers.reload()
                shuffleWallpaper()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { wasAway = true }
            guard phase == .active else { return }
            wallpapers.reload()
            if wasAway { wasAway = false; shuffleWallpaper() }
        }
        .strataGamePreview(musicKey, active: musicActive)
        .background(LiveBoardOrientationLock(mask: splitInterfaces ? rotation.mask : .portrait))
        .onChange(of: categories) { _ in LiveBoardSharedCategories.importFromHome() }
        .onChange(of: homeCategories) { _ in LiveBoardSharedCategories.importFromHome() }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(isPresented: $storageSetup) {
            NavigationView { LCStorageManagementView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { storageSetup = false } } } }
        }
        .sheet(isPresented: $memorySetup) { NavigationView { StrataMemorySettings().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { memorySetup = false } } } } }
        .sheet(isPresented: $runtimeSetup) { if #available(iOS 16.0, *) { NavigationView { StrataRuntimeCenter(apps: toolsSharedModel.apps + toolsSharedModel.hiddenApps, launch: { app in runtimeSetup = false; launch(app) }, manage: { app in runtimeSetup = false; manage(app) }).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { runtimeSetup = false } } } } } }
        .sheet(isPresented: $frameGenSetup) { NavigationView { StrataPerformanceList(apps: apps).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { frameGenSetup = false } } } } }
        .sheet(isPresented: $refreshSetup) { NavigationView { StrataAutoRefreshSettings().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { refreshSetup = false } } } } }
        .sheet(item: $gameSheet) { StrataGameSheetView(sheet: $0, artwork: artwork) }
        .sheet(isPresented: $savesPage) { NavigationView { StrataSavesView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { savesPage = false } } } }.navigationViewStyle(.stack) }
        .sheet(isPresented: $playtimePage) { NavigationView { StrataPlaytimeView(apps: apps).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { playtimePage = false } } } }.navigationViewStyle(.stack) }
        .sheet(isPresented: $jitSetup) { LiveBoardJITSetup() }
        .onReceive(NotificationCenter.default.publisher(for: .strataOpenCustomize)) { _ in customizing = true }
        .sheet(isPresented: $addingGame) { StrataAddGameView() }
        .sheet(isPresented: $customizing) { customizeSheet }
        .sheet(isPresented: $managingPages) { pagesSheet }
        .sheet(isPresented: $addingWidget, onDismiss: {
            if pendingWidgetPhoto { pendingWidgetPhoto = false; choosingWidgetPhoto = true }
        }) { widgetGallery }
        .sheet(item: $configuringWidget, onDismiss: {
            if pendingWidgetPhoto { pendingWidgetPhoto = false; choosingWidgetPhoto = true }
        }) { widget in widgetConfiguration(widget.id) }
        .sheet(isPresented: $addingApps) {
            StrataHomeAppsSheet(apps: apps, dark: darkIcons, shown: { layout.shows(liveBoardAppKey($0)) }, set: { app, on in
                if on { addToHome(liveBoardAppKey(app)) } else { layout.hide(liveBoardAppKey(app)); reconcile() }
            }, addAll: { for key in layout.hidden { layout.place(key, on: max(0, min(page, layout.pages.count) - 1)) }; reconcile() }, close: { addingApps = false })
        }
        .sheet(isPresented: $choosingWidgetPhoto) {
            StrataArtworkPicker { image, file, error in
                choosingWidgetPhoto = false
                if let error { wallpaperError = error }
                do {
                    var name: String?
                    if let file {
                        defer { try? FileManager.default.removeItem(at: file) }
                        name = try widgetPhotos.save(motion: file)
                    } else if let image { name = try widgetPhotos.save(image) }
                    if let name {
                        if let id = widgetPhotoID, let index = layout.widgets.firstIndex(where: { $0.id == id }) { layout.widgets[index].photo = name }
                        else if var widget = newWidget { widget.photo = name; addHomeWidget(widget) }
                    }
                } catch { wallpaperError = error.localizedDescription }
                widgetPhotoID = nil; newWidget = nil
            }
        }
        .alert("Rename", isPresented: Binding(get: { renameKey != nil }, set: { if !$0 { renameKey = nil } })) {
            TextField("Name", text: $renameValue)
            Button("Cancel", role: .cancel) { renameKey = nil }
            Button("Save") {
                if let key = renameKey {
                    let name = renameValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let index = layout.folders.firstIndex(where: { $0.id == key }) {
                        if !name.isEmpty { layout.folders[index].name = name }
                    } else if let app = appMap[key] { appCustomization.rename(app, to: name); layout.aliases[key] = nil }
                }
                renameKey = nil
            }
        }
        .alert("Picture", isPresented: Binding(get: { wallpaperError != nil }, set: { if !$0 { wallpaperError = nil } })) {
            Button("OK") { wallpaperError = nil }
        } message: { Text(wallpaperError ?? "") }
    }

    private var background: some View { wallpaperSurface(animate: true) }
    /// Another of the user's wallpapers each time Omni opens.
    private func shuffleWallpaper() {
        guard let next = wallpapers.pool(wallpaperShuffle).filter({ $0.id != selectedWallpaper }).randomElement() else { return }
        selectedWallpaper = next.id; wallpaperStyle = "catalogue"
    }
    /// The common background effect; Home has no single game to take a picture from.
    private var homeLook: StrataLook {
        var look = looks.common
        if look.style == .artwork || look.style == .smart { look.style = .flow }
        if look.palette == .game { look.palette = .midnight }
        return look
    }
    private func movingLook(_ style: StrataLook.Style) -> StrataLook {
        var look = looks.common
        look.style = style
        if look.palette == .game { look.palette = .midnight }
        return look
    }
    /// The preview plays while Customize is open.
    private func wallpaperSurface(animate: Bool, preview: Bool = false) -> some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let theme = StrataTheme(rawValue: themeName), theme != .none {
                    StrataThemeScene(theme: theme, playing: animate && scenePhase == .active && (preview || !customizing) && !searching && expandedCategory == nil)
                } else if let item = wallpapers.items.first(where: { $0.id == selectedWallpaper }), wallpaperStyle == "catalogue" || wallpaperStyle == "photo" {
                    if item.live && animate { StrataLiveWallpaper(url: wallpapers.url(item), playing: scenePhase == .active && !reduceMotion && (preview || !customizing) && !searching && expandedCategory == nil, fit: wallpaperFit).allowsHitTesting(false) }
                    else if let image = wallpapers.image(item), !item.live, let movement = StrataLook.Style(rawValue: wallpaperMovement), movement != .artwork, movement != .smart {
                        StrataBackdropView(look: movingLook(movement), colors: movingLook(movement).palette.colors, playing: animate && scenePhase == .active && (preview || !customizing) && !searching,
                                           picture: StrataBackdropPicture(id: "wallpaper:" + item.id, image: image, strength: 0.9))
                    }
                    else if let image = wallpapers.image(item) { Image(uiImage: image).resizable().aspectRatio(contentMode: wallpaperFit ? .fit : .fill).frame(width: geometry.size.width, height: geometry.size.height).clipped() }
                } else if wallpaperStyle == "photo", let wallpaper {
                    Image(uiImage: wallpaper).resizable().aspectRatio(contentMode: wallpaperFit ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                } else if wallpaperStyle == "effect" {
                    StrataBackdropView(look: homeLook, colors: homeLook.palette.colors, playing: animate && scenePhase == .active && (preview || !customizing) && !searching)
                } else if wallpaperStyle != "black" {
                    LiveBoardRibbonWallpaper(blue: wallpaperStyle == "blue").drawingGroup(opaque: true)
                }
                Color.black.opacity(wallpaperDim)
            }
        }.ignoresSafeArea()
    }

    private func homePage(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        let cellWidth = (width - 28) / 4
        let slots = layout.pages.indices.contains(index) ? layout.pages[index] : Array<String?>(repeating: nil, count: LiveBoardHomeLayout.capacity)
        let pitch = pagePitch(height)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<LiveBoardHomeLayout.capacity, id: \.self) { slot in
                let key = slots[slot]
                let widget = layout.widgets.first { $0.id == key }
                ZStack(alignment: .top) {
                    if let widget {
                        homeWidget(widget, cellWidth: cellWidth, pitch: pitch)
                    } else if let key {
                        homeItem(key, showLabel: !largeIcons).overlay(alignment: .top) { marker(page: index, slot: slot, size: iconSize) }
                    } else {
                        Color.clear.overlay(alignment: .top) { marker(page: index, slot: slot, size: iconSize) }
                    }
                }
                .frame(width: widget == nil ? cellWidth : cellWidth * CGFloat(widget!.size.columns),
                       height: widget == nil ? pitch : pitch * CGFloat(widget!.size.rows), alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { if key == nil { emptyTapped() } }
                // Before the offset, so the finger's place is measured inside this cell.
                .onDrop(of: [UTType.text], delegate: cellDrop(page: index, slot: slot, key: key, width: cellWidth))
                .offset(x: CGFloat(slot % 4) * cellWidth * (layoutDirection == .rightToLeft ? -1 : 1), y: CGFloat(slot / 4) * pitch)
                .zIndex(widget == nil ? 0 : 1)
            }
        }
        .frame(width: width - 28, height: pitch * 6, alignment: .topLeading)
        .padding(.horizontal, 14)
        .padding(.top, pageTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { emptyTapped() })
    }
    @ViewBuilder private var editBar: some View {
        Menu {
            Button("Add Widget", systemImage: "plus.square") { addingWidget = true }
            Button("Add Apps", systemImage: "plus.app") { addingApps = true }
            Button("Edit Pages", systemImage: "square.on.square") { managingPages = true }
            Button("Customize", systemImage: "paintbrush") { customizing = true }
        } label: { Text("Edit").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 18).padding(.vertical, 8) }
        .strataFixedMenuOrder().liveBoardGlass(radius: 18)
        Spacer()
        HStack(spacing: 0) {
            Button { travel(back: true) } label: { Image(systemName: "arrow.uturn.backward").frame(width: 42, height: 36).opacity(past.isEmpty ? 0.35 : 1) }.disabled(past.isEmpty).accessibilityLabel("Undo")
            Button { travel(back: false) } label: { Image(systemName: "arrow.uturn.forward").frame(width: 42, height: 36).opacity(future.isEmpty ? 0.35 : 1) }.disabled(future.isEmpty).accessibilityLabel("Redo")
        }.font(.system(size: 15, weight: .semibold)).buttonStyle(.plain).liveBoardGlass(radius: 18)
        Spacer()
        Button("Done") { stopEditing() }.font(.system(size: 16, weight: .semibold))
            .padding(.horizontal, 18).padding(.vertical, 8).liveBoardGlass(radius: 18)
    }
    /// Takes the place of the edit bar while apps are ticked.
    @ViewBuilder private var selectionBar: some View {
        Button { selected = [] } label: {
            HStack(spacing: 6) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)); Text("\(selected.count)").monospacedDigit() }.frame(height: 20).padding(.horizontal, 14).padding(.vertical, 8)
        }.liveBoardGlass(radius: 18).accessibilityLabel("Clear selection, \(selected.count) selected")
        Spacer(minLength: 6)
        HStack(spacing: 0) {
            Button("Move here") { moveSelected() }.padding(.leading, 16).padding(.trailing, 8).frame(height: 36).disabled(!onHomePage).opacity(onHomePage ? 1 : 0.35)
            Menu {
                Button("New Folder", systemImage: "folder.badge.plus") { folderSelected(nil) }
                ForEach(layout.folders) { folder in Button(folder.name, systemImage: "folder") { folderSelected(folder.id) } }
            } label: { Image(systemName: "folder").frame(width: 42, height: 36) }.accessibilityLabel("Put in a folder")
            Button { removeSelected() } label: { Image(systemName: "minus.circle").frame(width: 42, height: 36) }.accessibilityLabel("Remove from Home Screen")
        }.buttonStyle(.plain).liveBoardGlass(radius: 18)
        Spacer(minLength: 6)
        Button("Done") { stopEditing() }.padding(.horizontal, 18).padding(.vertical, 8).liveBoardGlass(radius: 18)
    }
    // MARK: Several at once
    private var onHomePage: Bool { page > 0 && page <= layout.pages.count }
    /// Everything that travels with a dragged item: itself first, then the other ticked apps.
    private func group(_ key: String) -> [String] { selected.contains(key) ? [key] + layout.ordered(selected.subtracting([key])) : [key] }
    private func changeSelected(_ change: (inout LiveBoardHomeLayout, [String]) -> Void) {
        var next = layout
        change(&next, layout.ordered(selected))
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { layout = next; selected = []; reconcile() }
    }
    private func moveSelected() {
        guard onHomePage else { return }
        changeSelected { next, keys in next.gather(keys, on: page - 1) }
    }
    private func folderSelected(_ id: String?) {
        let target = max(0, min(page, layout.pages.count) - 1)
        changeSelected { next, keys in
            if let id { for key in keys { next.put(key, in: id) } } else { next.createFolder(of: keys, on: target) }
        }
    }
    private func placeGroup(_ key: String, on page: Int) {
        let keys = group(key)
        if keys.count > 1 { layout.gather(keys, on: page); selected = [] } else { layout.place(key, on: page) }
    }
    private func removeSelected() { changeSelected { next, keys in for key in keys { next.hide(key) } } }
    // One size in and out of edit mode, so nothing changes shape when it starts.
    private func pagePitch(_ height: CGFloat) -> CGFloat { min(90, max(72, (height - 62) / 6)) }
    private var pageTop: CGFloat { 44 }

    private var iconSize: CGFloat { largeIcons ? 76 : 64 }
    private func startEditing() {
        guard !editing else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { editing = true }
    }
    private func stopEditing() { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { editing = false } }
    /// The finger that started editing also ends as a tap; that one must not stop it again.
    private func emptyTapped() { if !holding { stopEditing() } }
    /// A long press anywhere free of icons and widgets starts editing.
    private func held(_ index: Int, _ place: CGPoint, down: Bool, width: CGFloat, height: CGFloat) {
        guard down else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { holding = false }; return }
        guard !editing, !moving, openFolder == nil, expandedCategory == nil, !searching, index <= layout.pages.count else { return }
        if index == 0 {
            // The left page scrolls, so its widgets report themselves; they have their own menu.
            guard !sideFrames.all.contains(where: { $0.value.contains(place) }) else { return }
        } else {
            let pitch = pagePitch(max(400, height - 126)), cell = (width - 28) / 4
            let x = place.x - 14, y = place.y - pageTop
            if x >= 0, y >= 0, x < cell * 4, y < pitch * 6 {
                let column = Int(x / cell), slot = Int(y / pitch) * 4 + (layoutDirection == .rightToLeft ? 3 - column : column)
                guard layout.occupyingKey(page: index - 1, slot: slot) == nil else { return }
            }
        }
        holding = true
        startEditing()
    }
    // MARK: Music
    /// No game is selected here, so Home is quiet unless the user chose something for it.
    private var musicKey: String? {
        guard homeMusic else { return nil }
        if homeSource == StrataAppleMusic.lastGame { return widgetContext.recent.first.map(liveBoardAppKey) }
        return homeSource != StrataAppleMusic.quiet && appleMusic.status == .on ? StrataGameSounds.home : nil
    }
    private var musicActive: Bool { scenePhase == .active && !editing && !customizing }
    private func cellDrop(page index: Int, slot: Int, key: String?, width: CGFloat) -> StrataHomeDrop {
        StrataHomeDrop(update: { location in
            if !moving { moving = true }
            let next = Hover(page: index, slot: slot, way: self.way(location, over: key, width: width))
            if hover != next { withAnimation(.easeOut(duration: 0.12)) { hover = next } }
        }, exit: {
            if let hover, hover.page == index, hover.slot == slot { self.hover = nil }
            // A drag let go over nothing reports no end; without this the page edges would stay in the way.
            endDragLater()
        }, drop: { location, providers in
            let choice = self.way(location, over: key, width: width)
            return acceptDrop(providers) { source in drop(source, on: index, slot: slot, over: key, way: choice) }
        })
    }
    private func endDragLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if hover == nil && turning == nil && !dockTargeted && page > 0 { endDrag() } }
    }
    private func endDrag() { dragged = nil; hover = nil; moving = false; turning?.cancel(); turning = nil }
    /// The middle of an app makes a folder; its sides, and everything else, make room.
    private func way(_ location: CGPoint, over key: String?, width: CGFloat) -> Hover.Way {
        guard let key else { return .here }
        guard !layout.widgets.contains(where: { $0.id == key }) else { return .here }
        guard key != dragged else { return .here }
        let x = location.x - width / 2
        let joins = !(dragged ?? "").hasPrefix("folder:") && !(dragged ?? "").hasPrefix("widget:")
        if joins && abs(x) < iconSize * 0.3 && location.y < iconSize { return .folder }
        return (x > 0) == (layoutDirection != .rightToLeft) ? .after : .before
    }
    @ViewBuilder private func marker(page index: Int, slot: Int, size: CGFloat) -> some View {
        if let hover, dragged != nil, hover.page == index, hover.slot == slot {
            let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            switch hover.way {
            case .folder: shape.fill(.white.opacity(0.28)).frame(width: size + 14, height: size + 14).offset(y: -7).allowsHitTesting(false)
            case .here: shape.strokeBorder(.white.opacity(0.6), lineWidth: 2).frame(width: size, height: size).allowsHitTesting(false)
            case .before, .after:
                let leads = (hover.way == .before) == (layoutDirection != .rightToLeft)
                Capsule().fill(.white).frame(width: 4, height: size).offset(x: (leads ? -1 : 1) * (size / 2 + 9)).allowsHitTesting(false)
            }
        }
    }
    private func drop(_ source: String, on index: Int, slot: Int, over key: String?, way: Hover.Way) {
        endDrag()
        if !editing { startEditing() }
        let others = Array(group(source).dropFirst())
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) {
            if source == key {
                if source.hasPrefix("widget:") { layout.place(source, on: index, slot: slot) }
            } else if source.hasPrefix("widget:") || key == nil || way == .here { layout.place(source, on: index, slot: slot) }
            else if way == .folder, let key {
                if layout.folders.contains(where: { $0.id == key }) { layout.put(source, in: key) }
                else if let id = layout.merge(source, onto: key) { showHomeFolder(id) }
            } else { layout.insert(source, on: index, beside: slot, after: way == .after) }
            if !others.isEmpty {
                // The rest follow the one that was dragged: into its folder, or into the free places after it.
                if let folder = layout.folders.first(where: { $0.apps.contains(source) }) { for other in others where !folder.apps.contains(other) { layout.put(other, in: folder.id) } }
                else if let at = layout.pages.firstIndex(where: { $0.contains(source) }), let place = layout.pages[at].firstIndex(of: source) { layout.gather(others, on: at, from: place + 1) }
                selected = []
            }
            reconcile()
        }
    }
    /// Holding a dragged item at the side of the screen turns the page, as on the iPhone.
    private func pageEdge(_ direction: Int) -> some View {
        Color.white.opacity(0.001).frame(width: 26).frame(maxHeight: .infinity)
            .onTapGesture { endDrag() }
            .onDrop(of: [UTType.text], isTargeted: Binding(get: { false }, set: { inside in
                turning?.cancel(); turning = nil
                guard inside else { return }
                turning = Task { @MainActor in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 550_000_000)
                        guard !Task.isCancelled else { return }
                        turn(direction)
                    }
                }
            })) { _ in endDrag(); return false }
    }
    private func turn(_ direction: Int) {
        let next = page + direction
        if direction > 0 && next > layout.pages.count {
            // One new page at the end, never several empty ones.
            guard layout.pages.last?.contains(where: { $0 != nil }) == true else { return }
            layout.pages.append(Array(repeating: nil, count: LiveBoardHomeLayout.capacity))
        }
        // Only widgets can go to the left page.
        page = min(max((dragged ?? "").hasPrefix("widget:") ? 0 : 1, next), layout.pages.count)
    }
    private func travel(back: Bool) {
        guard let target = back ? past.last : future.last else { return }
        travelling = target != layout
        if back { past.removeLast(); future.append(layout) } else { future.removeLast(); past.append(layout) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { layout = target }
    }
    private func addToHome(_ key: String) {
        layout.place(key, on: max(0, min(page, layout.pages.count) - 1)); reconcile()
    }
    private var widgetContext: StrataWidgetContext {
        func date(_ app: LCAppModel) -> Date { (app.appInfo.lastLaunched as Date?) ?? .distantPast }
        let played = apps.filter { date($0) > .distantPast }.sorted { date($0) > date($1) }
        return StrataWidgetContext(apps: appMap, recent: played, favorites: favoriteKeys.compactMap { appMap[$0] }, tools: homeTools, artwork: artwork, dark: darkIcons,
                                   active: scenePhase == .active && !searching && !customizing && !addingWidget, categories: { libraryGroups }, launch: { app in launch(app) }, openInterface: openInterface, search: { beginSearch() })
    }
    private func useWidget(_ widget: LiveBoardHomeLayout.Widget) {
        if editing { configuringWidget = widget; return }
        switch widget.kind {
        case .search: beginSearch()
        case .interface: openInterface()
        case .tool:
            if let tool = homeTools.first(where: { $0.id == widget.option }) { if !tool.disabled { tool.action() } } else { configuringWidget = widget }
        case .game:
            if let app = widget.option.flatMap({ appMap[$0] }) ?? widgetContext.recent.first { launch(app) } else { configuringWidget = widget }
        case .refresh: refreshSetup = true
        case .storage: storageSetup = true
        case .memory: memorySetup = true
        case .name: customizing = true
        case .photo, .motion: if widget.photo == nil { widgetPhotoID = widget.id; choosingWidgetPhoto = true }
        case .note: if widget.option == nil { configuringWidget = widget }
        case .status: refreshSetup = true
        case .saves: savesPage = true
        case .playtime: playtimePage = true
        case .surprise:
            let games = apps.filter { !($0.appInfo is StrataSettingsAppInfo) && !($0.appInfo is BuiltInSideStoreAppInfo) && !$0.isAppRunning && !$0.isSigningInProgress }
            if let app = games.randomElement() { launch(app) }
        case .toggle: if let id = widget.option { StrataSwitches.shared.flip(id) } else { configuringWidget = widget }
        case .vpn: if StrataVPNStatus.shared.state == .off, StrataVPN.automatic || StrataVPN.app == .localDevVPN { StrataVPNStatus.shared.connect() } else { refreshSetup = true }
        case .renew: if !StrataAutoRefresh.shared.busy { StrataAutoRefresh.shared.refreshNow() } else { refreshSetup = true }
        case .music: StrataSwitches.shared.flip("previews")
        case .countdown, .world: configuringWidget = widget
        case .streak: playtimePage = true
        case .clock, .calendar, .battery, .recent, .favorites, .today, .hub, .controls, .pad, .fresh, .forgotten, .shelf: break
        }
    }
    /// Little widgets are as wide and high as icons, so they line up with them.
    private func widgetSize(_ size: LiveBoardHomeLayout.Widget.Size, cell: CGFloat, pitch: CGFloat) -> CGSize {
        let columns = CGFloat(size.columns), rows = CGFloat(size.rows)
        guard size.little else { return CGSize(width: cell * columns - 14, height: min(pitch * rows - 16, cell * rows - 14)) }
        return CGSize(width: iconSize + cell * (columns - 1), height: iconSize + pitch * (rows - 1))
    }
    @ViewBuilder private func homeWidget(_ widget: LiveBoardHomeLayout.Widget, cellWidth: CGFloat, pitch: CGFloat) -> some View {
        let size = widgetSize(widget.size, cell: cellWidth, pitch: pitch)
        if widget.size == .mini {
            VStack(spacing: 5) {
                homeWidgetCard(widget, size)
                if !largeIcons { Text(StrataLittleWidget.label(widget, context: widgetContext)).font(.system(size: 12)).lineLimit(1).shadow(color: .black.opacity(0.85), radius: 2, y: 1).frame(width: 82) }
            }
        } else { homeWidgetCard(widget, size) }
    }
    private func homeWidgetCard(_ widget: LiveBoardHomeLayout.Widget, _ size: CGSize) -> some View {
        let lift = RoundedRectangle(cornerRadius: widget.size.radius, style: .continuous)
        return LiveBoardHomeWidgetCard(widget: widget, context: widgetContext)
            // While arranging, a tap opens the widget's settings instead of what is inside it.
            .allowsHitTesting(!editing)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { useWidget(widget) }
            .contentShape([.dragPreview, .contextMenuPreview], lift)
            .contextMenu { widgetMenu(widget) }
            .accessibilityIdentifier("home.widget.\(widget.kind.rawValue)")
            .overlay(alignment: .topLeading) {
                if editing {
                    Button { removeHomeWidget(widget.id) } label: {
                        Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26).liveBoardGlass(radius: 13)
                    }.offset(x: -7, y: -7).accessibilityLabel("Remove \(widget.kind.title) widget").accessibilityIdentifier("home.widget.remove.\(widget.id)")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if editing {
                    Button { resize(widget) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .rotationEffect(.degrees(90)).frame(width: 28, height: 28).liveBoardGlass(radius: 14)
                    }.offset(x: 7, y: 7).accessibilityLabel("Change size, now \(widget.size.title)")
                }
            }
            .contentShape([.dragPreview, .contextMenuPreview], lift)
            .onDrag { lifted(widget.id) }
    }
    private func lifted(_ key: String) -> NSItemProvider {
        DispatchQueue.main.async { dragged = key; hover = nil }
        return NSItemProvider(object: key as NSString)
    }
    private func resize(_ widget: LiveBoardHomeLayout.Widget) {
        let sizes = widget.kind.sizes
        let next = sizes[((sizes.firstIndex(of: widget.size) ?? 0) + 1) % sizes.count]
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { layout.resizeWidget(widget.id, to: next); reconcile() }
    }
    @ViewBuilder private func widgetMenu(_ widget: LiveBoardHomeLayout.Widget) -> some View {
        Button("Edit Widget", systemImage: "slider.horizontal.3") { configuringWidget = widget }
        if LiveBoardHomeLayout.Widget.Kind.picks.contains(widget.kind) {
            Button("Change Picture", systemImage: "photo") { widgetPhotoID = widget.id; choosingWidgetPhoto = true }
        }
        Menu("Size", systemImage: "arrow.up.left.and.arrow.down.right") {
            ForEach(widget.kind.sizes, id: \.self) { size in
                Button { layout.resizeWidget(widget.id, to: size); reconcile() } label: { if widget.size == size { Label(size.title, systemImage: "checkmark") } else { Text(size.title) } }
            }
        }
        Menu("Move to Page", systemImage: "rectangle.on.rectangle") {
            ForEach(layout.pages.indices, id: \.self) { target in
                Button("Page \(target + 1)") { layout.place(widget.id, on: target); page = target + 1 }
            }
            Button("Left page") { layout.placeSide(widget.id); page = 0 }
        }
        Button("Edit Home Screen", systemImage: "square.grid.3x3") { startEditing() }
        Button("Remove Widget", systemImage: "trash", role: .destructive) { removeHomeWidget(widget.id) }
    }

    /// Only the icon is lifted, never the label under it.
    private var itemLift: StrataLiftShape { StrataLiftShape(size: iconSize, radius: StrataIcons.shared.style.radius(iconSize * 0.23, size: iconSize), edge: .top) }
    private func homeItem(_ key: String, showLabel: Bool) -> some View {
        Group {
            if let folder = layout.folders.first(where: { $0.id == key }) {
                folderIcon(folder, showLabel: showLabel)
            } else if let app = appMap[key] {
                LiveBoardHomeIcon(app: app, title: title(key), size: largeIcons ? 76 : 64,
                                  showLabel: showLabel, dark: darkIcons, editing: editing,
                                  reduceMotion: reduceMotion, pressed: { down in if homeMusic && !editing { StrataGameSounds.shared.press(key, down: down) } }, action: {
                    if editing { if selected.remove(key) == nil { selected.insert(key) }; return }
                    launch(app)
                })
                .overlay(alignment: .top) { if editing { tick(key) } }
                .opacity(moving && key != dragged && selected.contains(key) && dragged.map { selected.contains($0) } == true ? 0.4 : 1)
                .strataLift(itemLift)
                .contextMenu { appMenu(key, app: app) }
                .overlay(alignment: .topLeading) {
                    if editing {
                        Button { layout.hide(key); reconcile(); if let id = openFolder, !layout.folders.contains(where: { $0.id == id }) { closeHomeFolder() } } label: {
                            Image(systemName: "minus").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white).frame(width: 24, height: 24)
                                .liveBoardGlass(radius: 12)
                        }.offset(x: -7, y: -7).accessibilityLabel("Remove \(title(key)) from Home Screen")
                    }
                }
            }
        }
        .strataLift(itemLift)
        .onDrag { lifted(key) }
        .accessibilityIdentifier("home.icon.\(key)")
    }

    /// A circle in the icon's corner; a tap anywhere on the icon ticks it.
    private func tick(_ key: String) -> some View {
        let on = selected.contains(key)
        return Color.clear.frame(width: iconSize, height: iconSize).overlay(alignment: .bottomTrailing) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white, on ? Color.blue : Color.clear).background(Circle().fill(.black.opacity(on ? 0 : 0.35)))
                .shadow(color: .black.opacity(0.5), radius: 2).offset(x: 5, y: 5)
        }.allowsHitTesting(false)
    }
    @ViewBuilder private func appMenu(_ key: String, app: LCAppModel) -> some View {
        let items = StrataGameMenu.items(app, favorite: favoriteKeys.contains(key), launch: { launch(app) },
                                         performance: { searching = false; gameSheet = StrataGameSheet(app: app, page: .performance) }, nx: { searching = false; gameSheet = StrataGameSheet(app: app, page: .nx) },
                                         design: { searching = false; gameSheet = StrataGameSheet(app: app) }, toggleFavorite: { toggleFavorite(key) },
                                         category: { searching = false; gameSheet = StrataGameSheet(app: app, page: .category) }, settings: { searching = false; manage(app) })
        ForEach(items) { item in
            Button(item.title.ui, systemImage: item.symbol, action: item.action).disabled(item.id == "Launch" && (app.isAppRunning || app.isSigningInProgress))
        }
        Divider()
        Button("Edit Home Screen", systemImage: "square.grid.3x3") { searching = false; expandedCategory = nil; page = min(max(1, page), layout.pages.count); startEditing() }
        if layout.shows(key) {
            Button("Remove from Home Screen", systemImage: "minus.circle", role: .destructive) { layout.hide(key); reconcile() }
        } else {
            Button("Add to Home Screen", systemImage: "plus.app") { addToHome(key) }
        }
    }

    private func dock(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if layout.dock.isEmpty { Spacer() }
            ForEach(layout.dock, id: \.self) { key in
                homeItem(key, showLabel: false).frame(width: (width - 32) / 4)
            }
            if layout.dock.isEmpty { Spacer() }
        }
        .frame(height: 110)
        .frame(maxWidth: .infinity)
        .liveBoardGlass(radius: 34, interactive: false)
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(dockTargeted ? 0.8 : 0), lineWidth: 2).allowsHitTesting(false))
        // Glass alone takes no touches between the icons, so a drop there went to the page behind it.
        .contentShape(Rectangle())
        .onDrop(of: [UTType.text], delegate: StrataHomeDrop(update: { _ in if !moving { moving = true }; if !dockTargeted { dockTargeted = true; hover = nil } }, exit: { dockTargeted = false; endDragLater() }, drop: { location, providers in
            dockTargeted = false
            let count = layout.dock.count, cell = (width - 32) / 4
            let start = (width - 24 - CGFloat(count) * cell) / 2
            let place = count == 0 ? 0 : min(count, max(0, Int(((location.x - start) / cell).rounded())))
            // The middle of a folder in the dock takes the app in.
            let over = cell > 0 ? Int((location.x - start) / cell) : -1
            let middle = abs(location.x - start - (CGFloat(over) + 0.5) * cell) < iconSize * 0.3
            let inside = location.x >= start && middle && layout.dock.indices.contains(over) ? layout.dock[over] : nil
            return acceptDrop(providers) { key in
                endDrag()
                if !editing { startEditing() }
                let keys = group(key)
                if let folder = inside, folder.hasPrefix("folder:"), appMap[key] != nil {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { for app in keys where appMap[app] != nil { layout.put(app, in: folder) }; selected = []; reconcile() }
                    return
                }
                let target = place - layout.dock.prefix(place).filter { keys.contains($0) }.count
                let home = max(0, min(page, layout.pages.count) - 1)
                withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) {
                    if keys.count > 1 { layout.putInDock(keys, at: target, overflow: home); selected = [] } else { layout.putInDock(key, at: target, overflow: home) }
                    reconcile()
                }
            }
        }))
        .accessibilityIdentifier("home.dock")
    }

    private func pagerPages(width: CGFloat, height: CGFloat) -> [AnyView] {
        [AnyView(sidePage(width: width))] + layout.pages.indices.map { index in
            AnyView(homePage(index, width: width, height: max(400, height - 126)))
        } + [AnyView(appLibrary)]
    }
    private var pageControl: some View {
        HStack(spacing: 5) {
            Button { beginSearch() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 32)
            }.accessibilityLabel("Search")
            Rectangle().fill(.white.opacity(0.22)).frame(width: 0.5, height: 12).padding(.trailing, 3)
            HStack(spacing: 0) {
                ForEach(0..<layout.pages.count, id: \.self) { index in
                    Button { page = index + 1 } label: {
                        StrataHomePageDot(motion: pagerMotion, page: index + 1).frame(width: 22, height: 32)
                    }.accessibilityLabel("Page \(index + 1)").accessibilityValue(page == index + 1 ? "Selected" : "")
                        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                            acceptDrop(providers) { key in placeGroup(key, on: index); openFolder = nil; page = index + 1; reconcile() }
                        }
                }
            }.contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 5).onChanged { value in
                    let fraction = min(CGFloat(max(0, layout.pages.count - 1)), max(0, value.location.x / 22 - 0.5)) + 1
                    pagerMotion.scrub?(fraction, false)
                }.onEnded { value in
                    let fraction = min(CGFloat(max(0, layout.pages.count - 1)), max(0, value.location.x / 22 - 0.5)) + 1
                    pagerMotion.scrub?(fraction.rounded(), true)
                })
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(height: 32)
        .liveBoardGlass(radius: 16)
        .blur(radius: openFolder == nil ? 0 : 18)
        .accessibilityIdentifier("home.pages")
    }

    private func showHomeFolder(_ id: String) { folderPage = 0; withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { openFolder = id } }
    private func closeHomeFolder() { withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { openFolder = nil } }
    private func folderIcon(_ folder: LiveBoardHomeLayout.Folder, showLabel: Bool) -> some View {
        let size: CGFloat = largeIcons ? 76 : 64
        return Button {
            showHomeFolder(folder.id)
        } label: {
            VStack(spacing: 5) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(0..<9, id: \.self) { slot in
                        Group {
                            if slot < folder.apps.count, let app = appMap[folder.apps[slot]] {
                                LiveBoardIconImage(app: app, dark: darkIcons)
                            } else { Color.clear }
                        }.aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(6).frame(width: size, height: size)
                // Stays still while editing: its glass flickers when it is turned, like that of widgets.
                .liveBoardGlass(radius: size * 0.23)
                if showLabel { Text(verbatim: folder.name).font(.system(size: 12)).lineLimit(1).shadow(color: .black.opacity(0.8), radius: 2, y: 1).frame(width: 80) }
            }
        }.buttonStyle(.plain)
        .strataLift(itemLift)
        .contextMenu {
            Button("Edit Home Screen", systemImage: "square.grid.3x3") { startEditing() }
            Button("Rename", systemImage: "pencil") { renameKey = folder.id; renameValue = folder.name }
            Menu("Move to Page") {
                ForEach(layout.pages.indices, id: \.self) { index in Button("Page \(index + 1)") { layout.place(folder.id, on: index) } }
                if !layout.dock.contains(folder.id) { Button("Dock") { layout.putInDock(folder.id, overflow: max(0, min(page, layout.pages.count) - 1)); reconcile() } }
            }
            Button("Remove Folder", systemImage: "folder.badge.minus", role: .destructive) { layout.dissolveFolder(folder.id); reconcile() }
        }
        .accessibilityLabel("\(folder.name), folder, \(folder.apps.count) apps")
    }

    private func folderOverlay(_ folder: LiveBoardHomeLayout.Folder, width: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.12).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { closeHomeFolder() }
                .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                    acceptDrop(providers) { key in
                        endDrag()
                        guard appMap[key] != nil else { return }
                        placeGroup(key, on: min(max(0, page - 1), layout.pages.count - 1)); reconcile(); closeHomeFolder(); editing = true
                    }
                }
            VStack(spacing: 28) {
                Button { renameKey = folder.id; renameValue = folder.name } label: { Text(verbatim: folder.name).font(.system(size: 30, weight: .semibold)) }.buttonStyle(.plain)
                TabView(selection: $folderPage) {
                    ForEach(0..<max(1, (folder.apps.count + 8) / 9), id: \.self) { p in
                        VStack(spacing: 0) {
                            ForEach(0..<3, id: \.self) { row in
                                HStack(alignment: .top, spacing: 0) {
                                    ForEach(0..<3, id: \.self) { col in
                                        let index = p * 9 + row * 3 + col
                                        Group {
                                            if index < folder.apps.count {
                                                let target = folder.apps[index]
                                                homeItem(target, showLabel: !largeIcons).onDrop(of: [UTType.text], isTargeted: nil) { providers in
                                                    acceptDrop(providers) { key in endDrag(); layout.reorder(key, before: target, in: folder.id); reconcile() }
                                                }
                                            }
                                            else { Color.clear.frame(width: 60, height: 80) }
                                        }.frame(maxWidth: .infinity).frame(height: 96, alignment: .top)
                                    }
                                }
                            }
                        }.padding(.horizontal, 12).padding(.top, 28).tag(p)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: folder.apps.count > 9 ? .always : .never))
                .frame(width: min(width - 56, 340), height: 340)
                .liveBoardGlass(radius: 38, interactive: false)
                Button("Close") { closeHomeFolder() }.font(.subheadline).accessibilityIdentifier("home.folder.close")
            }.offset(y: -25)
        }
        .accessibilityAddTraits(.isModal)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity))
    }

    /// The page left of the first one: the same widgets as everywhere else, in a list that scrolls.
    private func sidePage(width: CGFloat) -> some View {
        let widgets = layout.side.compactMap { id in layout.widgets.first { $0.id == id } }
        let cell = (width - 28) / 4, plan = LiveBoardHomeLayout.flow(widgets.map(\.size))
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                if display.canSend {
                    Button { display.showOnExternal() } label: { Label("Show Omni on the TV", systemImage: "tv").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 44) }
                        .buttonStyle(.plain).liveBoardGlass(radius: 22).padding(.horizontal, 7)
                }
                ZStack(alignment: .topLeading) {
                    ForEach(Array(widgets.enumerated()), id: \.element.id) { index, widget in
                        sideWidget(widget, cell: cell)
                            .offset(x: CGFloat(plan.origins[index].column) * cell * (layoutDirection == .rightToLeft ? -1 : 1), y: CGFloat(plan.origins[index].row) * cell)
                    }
                }.frame(width: width - 28, height: max(cell * 2, CGFloat(plan.rows) * cell), alignment: .topLeading)
                if widgets.isEmpty { Text("Hold here to add widgets").foregroundStyle(.white.opacity(0.7)) }
            }.padding(.horizontal, 14).padding(.top, pageTop).padding(.bottom, 40)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { emptyTapped() })
        }
        .coordinateSpace(name: "home.side")
        .onPreferenceChange(StrataSideFrames.self) { frames in sideFrames.all = frames }
        .accessibilityIdentifier("home.controls.scroll")
        .onDrop(of: [UTType.text], isTargeted: Binding(get: { false }, set: { inside in if inside && !moving { moving = true } })) { providers in
            acceptDrop(providers) { key in
                endDrag()
                if key.hasPrefix("widget:") { layout.placeSide(key) }
            }
        }
        .task(id: page == 0) {
            guard page == 0 else { return }
            toolsMemory = LCUtils.strataMemoryStatus() as? [String: Any] ?? [:]
            await toolsStorage.refresh(apps: toolsSharedModel.apps, hiddenApps: toolsSharedModel.hiddenApps)
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
                toolsMemory = LCUtils.strataMemoryStatus() as? [String: Any] ?? [:]
            }
        }
    }
    private func sideWidget(_ widget: LiveBoardHomeLayout.Widget, cell: CGFloat) -> some View {
        homeWidget(widget, cellWidth: cell, pitch: cell + 2)
            .background(GeometryReader { place in Color.clear.preference(key: StrataSideFrames.self, value: [widget.id: place.frame(in: .named("home.side"))]) })
            .frame(width: cell * CGFloat(widget.size.columns), height: cell * CGFloat(widget.size.rows))
            .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                acceptDrop(providers) { key in
                    endDrag()
                    guard key.hasPrefix("widget:") else { return }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { layout.placeSide(key, before: widget.id) }
                }
            }
    }
    /// Once: what the page showed before it held ordinary widgets.
    private func fillSide() {
        guard !layout.sideReady else { return }
        layout.sideReady = true
        for widget in StrataToolsPage.widgets(available: homeTools.map(\.id).filter { !["together", "saves", "playtime"].contains($0) }) { layout.addSide(widget) }
    }
    private var homeTools: [StrataToolsPage.Tool] {
        [
            .init(id: "runtimes", title: "Runtime Manager", detail: "Guests · Files · Backups · Signing", symbol: "shippingbox.fill", action: { runtimeSetup = true }),
            .init(id: "interface", title: "Interface", detail: "iOS Home Screen", symbol: "square.grid.3x3.fill", action: openInterface),
            .init(id: "refresh", title: "Automatic refresh", detail: toolsRefresh.enabled ? "With \(toolsRefresh.daysLeft) days left" : "Off", symbol: "arrow.triangle.2.circlepath", action: { refreshSetup = true }),
            .init(id: "framegen", title: "Game performance", detail: "Switches for each game", symbol: "speedometer", action: { frameGenSetup = true }),
            .init(id: "sources", title: "lc.tabView.sources".loc, detail: secondaryInstance ? "Manage in primary instance" : "Discover & install", symbol: "books.vertical", disabled: secondaryInstance, action: { openTab(.sources) }),
            .init(id: "tweaks", title: "lc.tabView.tweaks".loc, detail: secondaryInstance ? "Manage in primary instance" : "App extensions", symbol: "wrench.and.screwdriver", disabled: secondaryInstance, action: { openTab(.tweaks) }),
            .init(id: "together", title: "Play Together", detail: "Nearby iPhones", symbol: "person.2.fill", action: { openSettings("together") }),
            .init(id: "saves", title: "Backup & Saves", detail: "Saves and settings", symbol: "externaldrive.fill", action: { openSettings("saves") }),
            .init(id: "playtime", title: "Playtime", detail: "Hours played", symbol: "clock.fill", action: { openSettings("playtime") }),
            .init(id: "wallpaper", title: "Wallpaper", detail: "Customize", symbol: "photo", action: { customizing = true }),
            .init(id: "addgame", title: "Add game", detail: "Web or iPhone game", symbol: "plus.circle", action: { addingGame = true }),
            .init(id: "apps", title: "Apps", detail: "Install & manage", symbol: "square.stack.3d.up", action: openManagement),
            .init(id: "settings", title: "lc.tabView.settings".loc, detail: StrataVersion.full, symbol: "gearshape.fill", action: { NotificationCenter.default.post(name: .strataOpenSettings, object: nil) }),
            .init(id: "jit", title: "JIT", detail: "Setup & providers", symbol: "bolt.fill", action: { jitSetup = true }),
            .init(id: "storage", title: "Storage", detail: toolsStorageDetail, symbol: "internaldrive", disabled: secondaryInstance, action: { storageSetup = true }),
            .init(id: "memory", title: "Memory", detail: toolsMemoryDetail, symbol: "memorychip", action: { memorySetup = true })
        ]
    }
    private func openSettings(_ page: String) { NotificationCenter.default.post(name: .strataOpenSettings, object: page) }
    private var toolsStorageDetail: String {
        if let breakdown = toolsStorage.breakdown { return ByteCountFormatter.string(fromByteCount: breakdown.totalSize, countStyle: .file) + " used by Omni" }
        return toolsStorage.errorInfo == nil ? "Calculating…" : "Open storage management"
    }
    private var toolsMemoryDetail: String {
        guard let available = toolsMemory["availableMB"] as? NSNumber else { return "Memory & signing permissions" }
        let used = (toolsMemory["usedMB"] as? NSNumber).map { "\($0.uint64Value) MB used\n" } ?? ""
        return used + "\(available.uint64Value) MB available to Omni"
    }

    private var searchResults: [LCAppModel] {
        apps.filter { query.isEmpty || title(liveBoardAppKey($0)).localizedCaseInsensitiveContains(query) || $0.bundleIdentifier.localizedCaseInsensitiveContains(query) }
    }
    private func beginSearch() { openFolder = nil; searching = true }
    private func closeSearch() { searchFocused = false; searching = false; query = "" }

    private func searchOverlay(height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.12).contentShape(Rectangle()).onTapGesture { closeSearch() }
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").font(.system(size: 21)).foregroundStyle(.white.opacity(0.75))
                        TextField("Search Apps", text: $query)
                            .font(.system(size: 22, weight: .regular))
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .submitLabel(.search).focused($searchFocused)
                            .accessibilityIdentifier("home.search.field")
                            .onSubmit {
                                if !query.isEmpty, let app = searchResults.first { closeSearch(); launch(app) }
                            }
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.65)) }
                                .accessibilityLabel("Clear search")
                        }
                    }.padding(.horizontal, 18).frame(height: 58).liveBoardGlass(radius: 28)
                    Button { closeSearch() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).frame(width: 48, height: 48)
                    }.liveBoardGlass(radius: 24).accessibilityLabel("Done").accessibilityIdentifier("home.search.done")
                }
                if query.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Suggestions").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
                            ForEach(Array(searchResults.prefix(8)), id: \.self) { app in
                                searchIcon(app)
                            }
                        }
                    }.padding(18).liveBoardGlass(radius: 30, interactive: false)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(searchResults, id: \.self) { app in
                                let key = liveBoardAppKey(app)
                                Button { closeSearch(); launch(app) } label: {
                                    HStack(spacing: 14) {
                                        LiveBoardIconImage(app: app, dark: darkIcons).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        Text(title(key)).font(.system(size: 17)).lineLimit(1)
                                        Spacer()
                                        if layout.hidden.contains(key) { Image(systemName: "plus.circle").foregroundStyle(.white.opacity(0.6)) }
                                    }.padding(.horizontal, 18).padding(.vertical, 11)
                                }.buttonStyle(.plain).contextMenu { searchMenu(key, app: app) }
                            }
                            if searchResults.isEmpty { Text("No Results").foregroundStyle(.white.opacity(0.65)).padding(24) }
                        }
                    }
                    .frame(height: min(380, height * 0.48, CGFloat(max(1, searchResults.count)) * 66))
                    .liveBoardGlass(radius: 30, interactive: false)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { closeSearch() }
    }
    private func searchIcon(_ app: LCAppModel) -> some View {
        let key = liveBoardAppKey(app)
        return Button { closeSearch(); launch(app) } label: {
            VStack(spacing: 6) {
                LiveBoardIconImage(app: app, dark: darkIcons).frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(title(key)).font(.system(size: 12)).lineLimit(1)
            }
        }.buttonStyle(.plain).contextMenu { searchMenu(key, app: app) }
    }
    @ViewBuilder private func searchMenu(_ key: String, app: LCAppModel) -> some View {
        appMenu(key, app: app)
    }

    private func importWallpaperVideo(_ url: URL, removeTemporary: Bool) {
        wallpaperImportBusy = true
        Task {
            defer { wallpaperImportBusy = false; if removeTemporary { try? FileManager.default.removeItem(at: url) } }
            do { let item = try await wallpapers.add(video: url); selectedWallpaper = item.id; wallpaperStyle = "catalogue" } catch { wallpaperError = error.localizedDescription }
        }
    }
    /// The first page as it looks now, with its own icons.
    private var wallpaperPreview: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Color.black.aspectRatio(0.47, contentMode: .fit)
            .overlay { wallpaperSurface(animate: true, preview: true) }
            .overlay { wallpaperPreviewIcons }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 1.5))
            .allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Your Home Screen now")
    }
    private var wallpaperPreviewIcons: some View {
        let slots: [String?] = layout.pages.first ?? []
        return GeometryReader { geo in
            let side = geo.size.width * 0.16
            VStack(spacing: 0) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: side * 0.42) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, key in miniature(key, side) }
                }.padding(.top, geo.size.height * 0.07)
                Spacer(minLength: 0)
                HStack(spacing: side * 0.4) { ForEach(layout.dock, id: \.self) { key in miniature(key, side) } }
                    .frame(maxWidth: .infinity).padding(.vertical, side * 0.3)
                    .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: side * 0.5, style: .continuous))
            }.padding(geo.size.width * 0.05)
        }
    }
    @ViewBuilder private func miniature(_ key: String?, _ side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)
        if let key, let app = appMap[key] { LiveBoardIconImage(app: app, dark: darkIcons).frame(width: side, height: side).clipShape(shape) }
        else { shape.fill(.white.opacity(key == nil ? 0 : 0.3)).frame(width: side, height: side) }
    }
    private var wallpaperName: String {
        if let item = ownWallpaper { return item.name }
        switch wallpaperStyle {
        case "effect": return homeLook.style.title
        case "blue": return "Blue"
        case "black": return "Black"
        case "photo", "catalogue": return "Your photo"
        default: return "Red"
        }
    }
    private var wallpaperHero: some View {
        HStack(alignment: .center, spacing: 18) {
            wallpaperPreview.frame(height: 300)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ON NOW").font(.caption2.weight(.bold)).tracking(0.8).foregroundStyle(.secondary)
                    Text(verbatim: wallpaperName).font(.title3.weight(.semibold)).lineLimit(2)
                }
                Menu {
                    Button("Photo or Video", systemImage: "photo.on.rectangle") { choosingWallpaper = true }
                    Button("From Files", systemImage: "folder") { importingWallpaper = true }
                } label: { Label("Add", systemImage: "plus").font(.body.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 9).foregroundStyle(.white).background(Color.blue, in: Capsule()) }
                if wallpaperStyle == "effect" { Button("Edit effect") { editingLook = true }.buttonStyle(.strataPlain).foregroundStyle(.blue) }
                if wallpaperImportBusy { ProgressView() }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 6)
    }
    private let wallpaperColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
    /// Every tile has the same shape; what is in it never decides the size.
    private func wallpaperTile<Picture: View>(_ title: String, on: Bool, live: Bool = false, @ViewBuilder picture: () -> Picture) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 6) {
            Color(white: 0.14).aspectRatio(0.65, contentMode: .fit)
                .overlay { picture() }
                .clipShape(shape)
                .overlay(shape.strokeBorder(on ? Color.blue : .white.opacity(0.12), lineWidth: on ? 3 : 1))
                .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .blue).padding(7) } }
                .overlay(alignment: .bottomLeading) { if live { Image(systemName: "play.circle.fill").foregroundStyle(.white).shadow(radius: 3).padding(7) } }
            Text(title).font(.caption).lineLimit(1)
        }.contentShape(Rectangle())
    }
    private var ownWallpapers: some View {
        LazyVGrid(columns: wallpaperColumns, spacing: 14) {
            ForEach(wallpapers.items) { item in
                Button { if heldWallpaper == nil { selectedWallpaper = item.id; wallpaperStyle = "catalogue" } } label: {
                    wallpaperTile(item.name, on: ownWallpaper?.id == item.id, live: item.live) {
                        if let image = wallpapers.image(item) { Image(uiImage: image).resizable().scaledToFill() }
                    }
                }.buttonStyle(.plain)
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in UIImpactFeedbackGenerator(style: .medium).impactOccurred(); heldWallpaper = item })
                    .accessibilityAction(named: "Remove") { heldWallpaper = item }
                    .accessibilityLabel("Apply \(item.name), \(item.live ? "live" : "static") wallpaper")
            }
        }.padding(.vertical, 6)
    }
    private var builtInWallpapers: some View {
        LazyVGrid(columns: wallpaperColumns, spacing: 14) {
            Button { if wallpaperStyle == "effect" { editingLook = true } else { wallpaperStyle = "effect"; selectedWallpaper = "" } } label: {
                wallpaperTile("Effect", on: wallpaperStyle == "effect", live: true) { StrataBackdropView(look: homeLook, colors: homeLook.palette.colors) }
            }.buttonStyle(.plain)
            ForEach(["red", "blue", "black"], id: \.self) { style in
                Button { wallpaperStyle = style; selectedWallpaper = "" } label: {
                    wallpaperTile(style.capitalized, on: wallpaperStyle == style) { ZStack { Color.black; if style != "black" { LiveBoardRibbonWallpaper(blue: style == "blue") } } }
                }.buttonStyle(.plain)
            }
        }.padding(.vertical, 6)
    }
    private var ownWallpaper: StrataWallpaper? {
        guard wallpaperStyle == "catalogue" || wallpaperStyle == "photo" else { return nil }
        return wallpapers.items.first { $0.id == selectedWallpaper }
    }
    private func removeWallpaper(_ item: StrataWallpaper) {
        let used = ownWallpaper?.id == item.id
        do { try wallpapers.remove(item) } catch { wallpaperError = error.localizedDescription; return }
        guard used else { return }
        if let next = wallpapers.items.last { selectedWallpaper = next.id } else { selectedWallpaper = ""; wallpaperStyle = "red" }
    }
    private var wallpaperPage: some View {
        Form {
            Section { wallpaperHero.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if !wallpapers.items.isEmpty { Section { ownWallpapers } header: { Text("Yours") } footer: { Text("Hold one to remove it") } }
            Section("Built in") { builtInWallpapers }
            Section {
                if wallpapers.items.count > 1 {
                    StrataPicker("Shuffle", selection: $wallpaperShuffle, options: StrataWallpapers.Shuffle.allCases) { $0.title }
                    if wallpaperShuffle != .off {
                        let count = wallpapers.pool(wallpaperShuffle).count
                        Text(count > 1 ? "Another of \(count) each time you open Omni" : "Add more pictures of this shape").font(.caption).foregroundStyle(.secondary)
                    }
                }
                // Only a picture or video of your own can be fitted, and only a picture can be set in motion.
                if let item = ownWallpaper {
                    if !item.live {
                        Picker("Photo movement", selection: $wallpaperMovement) {
                            Text("None").tag("none")
                            ForEach([StrataLook.Style.water, .silk, .flow, .glass, .aurora, .dust]) { Text($0.title).tag($0.rawValue) }
                        }
                    }
                    if item.live || wallpaperMovement == "none" { Toggle("Fit entire image", isOn: $wallpaperFit) }
                }
                VStack(alignment: .leading) { Text("Dim wallpaper"); Slider(value: $wallpaperDim, in: 0...0.7) }
            }
        }
            .sheet(isPresented: $editingLook) {
                NavigationView { StrataLookEditor(app: nil, artwork: artwork, home: true).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { editingLook = false } } } }.navigationViewStyle(.stack)
            }
            .navigationTitle("Wallpaper").navigationBarTitleDisplayMode(.inline)
            .alert("Remove this wallpaper?", isPresented: Binding(get: { heldWallpaper != nil }, set: { if !$0 { heldWallpaper = nil } }), presenting: heldWallpaper) { item in
                Button("Remove", role: .destructive) { removeWallpaper(item) }
                Button("Cancel", role: .cancel) {}
            } message: { item in Text(item.name) }
    }
    private var customizeSheet: some View {
        NavigationView {
            Form {
                Section {
                    Button { customizing = false; page = min(page, layout.pages.count); startEditing() } label: {
                        Label("Edit Home Screen", systemImage: "hand.draw.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                    }.buttonStyle(.strataPlain)
                }
                Section {
                    StrataPageLink { wallpaperPage } label: { Label("Wallpaper", systemImage: "photo.fill") }
                    StrataCustomizeSections(app: nil, artwork: artwork, home: true) { customizing = false }
                    // The name shows here only in a Name widget.
                    if layout.widgets.contains(where: { $0.kind == .name }) { StrataPageLink { StrataHomeNameEditor() } label: { Label("Home name", systemImage: "textformat") } }
                }
                Section { Toggle("Large icons", isOn: $largeIcons); Toggle("Reduce motion", isOn: $customReduceMotion) }
            }
            .navigationTitle("Customize").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizing = false } } }
        }.navigationViewStyle(.stack)
        .sheet(isPresented: $choosingWallpaper) {
            StrataWallpaperMediaPicker { image, video, error in
                choosingWallpaper = false
                if let error { wallpaperError = error; return }
                if let image { do { let item = try wallpapers.add(image: image); selectedWallpaper = item.id; wallpaperStyle = "catalogue" } catch { wallpaperError = error.localizedDescription } }
                if let video { importWallpaperVideo(video, removeTemporary: true) }
            }
        }
        .fileImporter(isPresented: $importingWallpaper, allowedContentTypes: [.image, .movie]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource()
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true {
                    wallpaperImportBusy = true
                    Task { defer { if access { url.stopAccessingSecurityScopedResource() }; wallpaperImportBusy = false }
                        do { let item = try await wallpapers.add(video: url); selectedWallpaper = item.id; wallpaperStyle = "catalogue" } catch { wallpaperError = error.localizedDescription }
                    }
                } else {
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let image = UIImage(contentsOfFile: url.path) else { throw CocoaError(.fileReadCorruptFile) }
                    let item = try wallpapers.add(image: image, name: url.deletingPathExtension().lastPathComponent); selectedWallpaper = item.id; wallpaperStyle = "catalogue"
                }
            } catch { wallpaperError = error.localizedDescription }
        }
        .alert("Wallpaper", isPresented: Binding(get: { wallpaperError != nil }, set: { if !$0 { wallpaperError = nil } })) {
            Button("OK") { wallpaperError = nil }
        } message: { Text(wallpaperError ?? "") }
    }
    private var libraryGroups: [(String, [LCAppModel])] {
        let assignments = (try? JSONDecoder().decode([String: String].self, from: Data(categories.utf8))) ?? [:]
        let grouped = Dictionary(grouping: apps) { assignments[liveBoardAppKey($0)] ?? "Other" }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }
    private func openCategory(_ name: String) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88)) { expandedCategory = name }
    }
    private func dismissCategory() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88)) { expandedCategory = nil }
    }
    private var appLibrary: some View {
        GeometryReader { geometry in
            let side = max(120, (geometry.size.width - 48 - 18) / 2)
            if #available(iOS 26.0, *) {
                // iOS blurs what scrolls under the bar. A mask would switch off the glass of the groups.
                libraryList(side).safeAreaBar(edge: .top) { librarySearch.padding(.top, 12).padding(.bottom, 8) }
            } else {
                VStack(spacing: 16) { librarySearch; libraryList(side) }.padding(.top, 12)
            }
        }.accessibilityIdentifier("home.appLibrary")
    }
    private var librarySearch: some View {
        Button { beginSearch() } label: {
            Label("App Library", systemImage: "magnifyingglass").font(.system(size: 20))
                .frame(maxWidth: .infinity).frame(height: 50).liveBoardGlass(radius: 25)
        }.buttonStyle(.plain).padding(.horizontal, 20)
    }
    private func libraryList(_ side: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.fixed(side), spacing: 18), GridItem(.fixed(side))], alignment: .center, spacing: 20) {
                ForEach(libraryGroups, id: \.0) { name, members in
                    libraryCategory(name, members: members, side: side)
                }
            }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 30)
        }
    }
    private func libraryCategory(_ name: String, members: [LCAppModel], side: CGFloat) -> some View {
        let icon = (side - 34) / 2
        return VStack(spacing: 7) {
            ZStack {
                Button { openCategory(name) } label: { Color.clear.frame(width: side, height: side).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(("Open " + name).ui).accessibilityIdentifier("home.category." + name)
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        libraryLargeIcon(members.first, size: icon)
                        libraryLargeIcon(members.count > 1 ? members[1] : nil, size: icon)
                    }
                    HStack(spacing: 10) {
                        libraryLargeIcon(members.count > 2 ? members[2] : nil, size: icon)
                        Button { openCategory(name) } label: {
                            VStack(spacing: 4) {
                                ForEach(0..<2, id: \.self) { row in
                                    HStack(spacing: 4) {
                                        ForEach(0..<2, id: \.self) { column in
                                            let index = 3 + row * 2 + column
                                            Group {
                                                if members.indices.contains(index) {
                                                    LiveBoardIconImage(app: members[index], dark: darkIcons).clipShape(RoundedRectangle(cornerRadius: 6))
                                                } else { Color.clear }
                                            }.frame(width: (icon - 4) / 2, height: (icon - 4) / 2)
                                        }
                                    }
                                }
                            }.frame(width: icon, height: icon).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(("Show all " + name).ui).accessibilityIdentifier("home.category.expand." + name)
                    }
                }.padding(12).allowsHitTesting(true)
            }.frame(width: side, height: side).liveBoardGlass(radius: 28, interactive: false)
            Button { openCategory(name) } label: { Text(name).font(.system(size: 13)).lineLimit(2).multilineTextAlignment(.center).frame(width: side, height: 32, alignment: .top) }
                .buttonStyle(.plain).accessibilityLabel(("Expand " + name).ui)
        }.frame(width: side, height: side + 39)
    }
    @ViewBuilder private func libraryLargeIcon(_ app: LCAppModel?, size: CGFloat) -> some View {
        if let app {
            Button { launch(app) } label: {
                LiveBoardIconImage(app: app, dark: darkIcons).frame(width: size, height: size).strataIcon(radius: size * 0.23, size: size)
            }.buttonStyle(.plain).accessibilityLabel(appCustomization.name(app)).contextMenu { appMenu(liveBoardAppKey(app), app: app) }
        } else { Color.clear.frame(width: size, height: size).allowsHitTesting(false) }
    }
    private func expandedCategoryView(_ name: String) -> some View {
        GeometryReader { geometry in
            let members = libraryGroups.first(where: { $0.0 == name })?.1 ?? []
            let icon = min(78, (geometry.size.width - 40 - 48) / 4)
            let rows = CGFloat((members.count + 3) / 4)
            let height = rows * (icon + 18) + 60
            let top = max(70, (geometry.size.height - height) / 2 - 12)
            ZStack {
                wallpaperSurface(animate: false).blur(radius: 26)
                Color.black.opacity(0.12)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        Color.clear.frame(height: max(0, top - 22)).contentShape(Rectangle()).onTapGesture { dismissCategory() }
                        Text(name).font(.system(size: 30, weight: .bold)).accessibilityIdentifier("home.category.title")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { dismissCategory() }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 18) {
                            ForEach(members, id: \.self) { app in
                                Button { launch(app) } label: {
                                    LiveBoardIconImage(app: app, dark: darkIcons).frame(width: icon, height: icon)
                                        .strataIcon(radius: icon * 0.23, size: icon)
                                }.buttonStyle(.plain).accessibilityLabel(appCustomization.name(app))
                                    .contextMenu { appMenu(liveBoardAppKey(app), app: app) }
                            }
                        }
                        Color.clear.frame(height: max(90, geometry.size.height - top - height)).contentShape(Rectangle()).onTapGesture { dismissCategory() }
                    }.padding(.horizontal, 20)
                        .frame(minHeight: geometry.size.height, alignment: .top)
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.height > 80 && abs(value.translation.width) < 70 { dismissCategory() }
            })
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.expandedCategory").accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismissCategory() }
        .accessibilityAction(named: Text("Close category")) { dismissCategory() }
    }
    private var pagesSheet: some View {
        NavigationView {
            List {
                Section {
                    ForEach(layout.pages.indices, id: \.self) { index in
                        HStack {
                            Image(systemName: "square.grid.3x3").font(.title2).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Page \(index + 1)").font(.headline)
                                Text("\(layout.pages[index].compactMap { $0 }.count) items").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { page = index + 1; managingPages = false } label: { Image(systemName: page == index + 1 ? "checkmark.circle.fill" : "circle") }
                                .accessibilityLabel("Show page \(index + 1)")
                            Button(role: .destructive) { removingPage = index; showingRemovePage = true } label: { Image(systemName: "minus.circle.fill").padding(6) }
                                .disabled(layout.pages.count <= 1)
                                .accessibilityLabel("Remove page \(index + 1)").accessibilityIdentifier("home.removePage.\(index)")
                        }.buttonStyle(.borderless)
                    }
                }
                Button { addPage() } label: { Label("Add Page", systemImage: "plus") }.accessibilityIdentifier("home.addPage")
            }
            .navigationTitle("Edit Pages").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { managingPages = false } } }
            .confirmationDialog("Remove Page \((removingPage ?? 0) + 1)?", isPresented: $showingRemovePage, titleVisibility: .visible, presenting: removingPage) { index in
                Button("Remove Page", role: .destructive) {
                    var updated = layout
                    updated.removePage(at: index)
                    layout = updated
                    page = min(max(1, page), layout.pages.count)
                    removingPage = nil
                }
                Button("Cancel", role: .cancel) { removingPage = nil }
            } message: { _ in Text("Apps stay in the App Library. Its widgets are removed.") }
        }.navigationViewStyle(.stack)
    }
    @ViewBuilder private func widgetConfiguration(_ id: String) -> some View {
        NavigationView {
            if let widget = layout.widgets.first(where: { $0.id == id }) {
                StrataWidgetChooser(widget: widget, context: widgetContext, action: "Save", change: LiveBoardHomeLayout.Widget.Kind.picks.contains(widget.kind) ? { widgetPhotoID = id; pendingWidgetPhoto = true; configuringWidget = nil } : nil) { value in
                    if let index = layout.widgets.firstIndex(where: { $0.id == id }) {
                        var next = layout
                        next.widgets[index] = value
                        if value.size != widget.size { next.widgets[index].size = widget.size; next.resizeWidget(id, to: value.size) }
                        layout = next; reconcile()
                    }
                    configuringWidget = nil
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { configuringWidget = nil } } }
            }
        }.navigationViewStyle(.stack)
    }
    private var widgetGallery: some View {
        StrataWidgetGallery(context: widgetContext, add: { widget in
            if LiveBoardHomeLayout.Widget.Kind.picks.contains(widget.kind) { widgetPhotoID = nil; newWidget = widget; pendingWidgetPhoto = true } else { addHomeWidget(widget) }
            addingWidget = false
        }, close: { addingWidget = false })
    }
    private func addHomeWidget(_ widget: LiveBoardHomeLayout.Widget) {
        if page == 0 { layout.addSide(widget); editing = true; return }
        let target = max(0, min(page, layout.pages.count) - 1)
        layout.addWidget(widget, on: target)
        page = (layout.pages.firstIndex { $0.contains(widget.id) } ?? target) + 1
        editing = true
    }
    private func removeHomeWidget(_ id: String) {
        // Its picture is cleared at the next start, so Undo can bring it back whole.
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { layout.removeWidget(id) }
    }
    private func reconcile() { appMap = Dictionary(apps.map { (liveBoardAppKey($0), $0) }, uniquingKeysWith: { first, _ in first }); layout.reconcile(appKeys, favorites: favoriteKeys); selected.formIntersection(appKeys) }
    private func title(_ key: String) -> String { appMap[key].map { appCustomization.name($0) } ?? "App" }
    private func addPage() { layout.pages.append(Array(repeating: nil, count: LiveBoardHomeLayout.capacity)); page = layout.pages.count }
    private func toggleFavorite(_ key: String) {
        var values = favoriteKeys
        if values.contains(key) { values.removeAll { $0 == key } } else { values.append(key) }
        if let data = try? JSONEncoder().encode(values), let string = String(data: data, encoding: .utf8) { favorites = string }
    }
    private func acceptDrop(_ providers: [NSItemProvider], apply: @escaping (String) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let key = value as? String else { return }
            DispatchQueue.main.async {
                guard appMap[key] != nil || layout.folders.contains(where: { $0.id == key }) || layout.widgets.contains(where: { $0.id == key }) else { return }
                apply(key)
            }
        }
        return true
    }
}

private struct LiveBoardHomeIcon: View {
    @ObservedObject var app: LCAppModel
    let title: String
    let size: CGFloat
    let showLabel: Bool
    let dark: Bool
    let editing: Bool
    let reduceMotion: Bool
    var pressed: (Bool) -> Void = { _ in }
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                LiveBoardIconImage(app: app, dark: dark)
                    .frame(width: size, height: size)
                    .strataIcon(radius: size * 0.23, size: size)
                    .overlay { if app.isSigningInProgress { ProgressView(value: app.signProgress).padding(8).background(.ultraThinMaterial) } }
                    .modifier(LiveBoardEditWobble(active: editing && !reduceMotion))
                if showLabel {
                    Text(title).font(.system(size: 12, weight: .regular)).lineLimit(1)
                        .foregroundColor(.white).shadow(color: .black.opacity(0.85), radius: 2, x: 0, y: 1).frame(width: 82)
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(LiveBoardHomePressStyle(reduceMotion: reduceMotion, pressed: pressed))
        .disabled(!editing && (app.isAppRunning || app.isSigningInProgress))
        .accessibilityLabel(title.ui)
        .accessibilityHint(editing ? "Tap to select, drag to rearrange" : "Launch app. Touch and hold for more actions.")

    }
}
/// Follows a drag over one place on the Home Screen.
private struct StrataHomeDrop: DropDelegate {
    let update: (CGPoint) -> Void
    let exit: () -> Void
    let drop: (CGPoint, [NSItemProvider]) -> Bool
    func dropEntered(info: DropInfo) { update(info.location) }
    func dropUpdated(info: DropInfo) -> DropProposal? { update(info.location); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { exit() }
    func performDrop(info: DropInfo) -> Bool { drop(info.location, info.itemProviders(for: [UTType.text])) }
}
/// App icons rock gently while arranging. Widgets and folders stay still: their glass and text shimmer when turned.
private struct LiveBoardEditWobble: ViewModifier {
    let active: Bool
    @State private var phase = Double.random(in: 0...6)
    @ViewBuilder func body(content: Content) -> some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { time in
                content.rotationEffect(.degrees(sin(time.date.timeIntervalSinceReferenceDate * 17 + phase) * 1.2))
            }
        } else {
            content.rotationEffect(.zero).transaction { $0.animation = nil; $0.disablesAnimations = true }
        }
    }
}
/// Not observed: scrolling must not redraw the Home Screen.
private final class StrataFrameStore { var all: [String: CGRect] = [:] }
private struct StrataSideFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}
private struct LiveBoardHomePressStyle: ButtonStyle {
    let reduceMotion: Bool
    var pressed: (Bool) -> Void = { _ in }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed($0) }
    }
}
struct LiveBoardIconImage: View {
    @ObservedObject var app: LCAppModel
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    let dark: Bool
    var body: some View {
        Group {
            if let image = LiveBoardIconStore.image(app, dark: dark) { Image(uiImage: image).resizable().scaledToFill() }
            else {
                ZStack { Color(white: 0.2); Image(systemName: "app.dashed").resizable().scaledToFit().padding(14).foregroundColor(.white.opacity(0.6)) }
            }
        }.aspectRatio(1, contentMode: .fit)
    }
}

/// Original procedural wallpaper; user photos are rendered separately, without app-bundle changes.
struct LiveBoardRibbonWallpaper: View {
    let blue: Bool
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                Ellipse().fill(RadialGradient(colors: [accent.opacity(0.45), accent.opacity(0.08), .black], center: .center, startRadius: 0, endRadius: geometry.size.height * 0.48))
                    .frame(width: geometry.size.width * 1.5, height: geometry.size.height * 0.9).rotationEffect(.degrees(-20)).offset(x: -40, y: -70)
                ForEach(0..<3) { index in
                    Ellipse().stroke(LinearGradient(colors: [.black, accent.opacity(0.6), .black, accent.opacity(0.9), .black], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 3 + CGFloat(index) * 1.5)
                        .background(Ellipse().fill(LinearGradient(colors: [.black.opacity(0.9), accent.opacity(0.22), .black], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .frame(width: geometry.size.width * (0.7 + Double(index) * 0.13), height: geometry.size.height * (0.65 - Double(index) * 0.1))
                        .rotationEffect(.degrees(Double(index) * 38 - 34)).offset(x: CGFloat(index - 1) * 32, y: CGFloat(index - 1) * 35)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
    }
    private var accent: Color { blue ? Color(red: 0.04, green: 0.25, blue: 0.85) : Color(red: 0.7, green: 0.035, blue: 0.01) }
}

struct LiveBoardWallpaperPicker: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(); config.filter = .images; config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config); picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let completion: (UIImage?) -> Void
        init(_ completion: @escaping (UIImage?) -> Void) { self.completion = completion }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let item = results.first?.itemProvider, item.canLoadObject(ofClass: UIImage.self) else { completion(nil); return }
            item.loadObject(ofClass: UIImage.self) { image, _ in DispatchQueue.main.async { self.completion(image as? UIImage) } }
        }
    }
}

private struct LiveBoardGlassSurface: ViewModifier {
    let radius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            content.background(Color(white: 0.16), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.clear.interactive(interactive), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.04), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.6))
        }
    }
}
extension View {
    func liveBoardGlass(radius: CGFloat, interactive: Bool = true) -> some View {
        modifier(LiveBoardGlassSurface(radius: radius, interactive: interactive))
    }
}
