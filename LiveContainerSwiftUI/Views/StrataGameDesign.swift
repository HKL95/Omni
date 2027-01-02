import SwiftUI

/// One of a game's pictures. Every interface uses the same ones.
enum StrataArtSlot: String, CaseIterable, Identifiable {
    case icon, background, tall
    var id: String { rawValue }
    var title: String {
        switch self {
        case .icon: return "Game icon"
        case .background: return "Landscape background"
        case .tall: return "Portrait background"
        }
    }
    var symbol: String {
        switch self {
        case .icon: return "app.fill"
        case .background: return "rectangle.fill"
        case .tall: return "rectangle.portrait.fill"
        }
    }
    var guidance: String {
        switch self {
        case .icon: return "One square icon for this game, the same in every interface, upright or sideways. A video or GIF plays while the game is selected in Cinematic and Big Picture."
        case .background: return "Fills the screen behind the game when the screen is held sideways, and on a TV. It fits either one by itself. The portrait background isn’t affected."
        case .tall: return "Fills the screen behind the game when the iPhone is held upright. The landscape background isn’t affected."
        }
    }
    var ratio: CGFloat {
        switch self {
        case .icon: return 1
        case .background: return 16 / 9
        case .tall: return 0.462
        }
    }
    /// The shape to crop to: this iPhone's own screen for backgrounds.
    @MainActor var screenRatio: CGFloat {
        let screen = UIScreen.main.bounds.size, long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        guard short > 0, self != .icon else { return ratio }
        if self == .background { return long / short }
        return short / long
    }
    /// The shape to look for online.
    var shape: StrataPictureShape { self == .icon ? .square : self == .tall ? .portrait : .landscape }
    /// Searches that suit it, the most fitting first.
    var searches: [(title: String, words: String)] {
        switch self {
        case .icon: return [("App icon", "app icon"), ("Cover", "game cover art"), ("Logo", "game logo"), ("Character", "main character art"), ("SteamGridDB", "steamgriddb icon")]
        case .background: return [("Wallpaper", "game desktop wallpaper 4k"), ("Key art", "key art"), ("Hero art", "steamgriddb hero"), ("Screenshot", "game screenshot"), ("Scenery", "game landscape scenery"), ("Fan art", "fan art wallpaper")]
        case .tall: return [("Phone wallpaper", "phone wallpaper vertical"), ("Poster", "game poster"), ("Key art", "key art vertical"), ("Character", "character art full body"), ("Box art", "game box art"), ("Fan art", "fan art phone wallpaper")]
        }
    }
    var kind: LiveBoardArtworkStore.Kind { self == .tall ? .tall : self == .background ? .background : .cover }

    @MainActor func image(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> UIImage? {
        self == .icon ? LiveBoardIconStore.image(app, dark: false) : store.image(for: liveBoardAppKey(app), kind: kind)
    }
    @MainActor func motion(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> URL? {
        let key = liveBoardAppKey(app)
        return self == .icon ? store.iconMotion(for: key) : store.motionURL(for: key, kind: kind)
    }
    @MainActor func isSet(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> Bool {
        if self == .icon { return LiveBoardAppCustomization.shared.image(app) != nil || motion(app, store) != nil }
        return store.hasArtwork(for: liveBoardAppKey(app), kind: kind)
    }
    @MainActor func save(_ image: UIImage, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        let key = liveBoardAppKey(app)
        if self == .icon { try store.saveIcon(image, for: key) } else { try store.save(image, for: key, kind: kind) }
    }
    /// `still` stands in for a moving icon wherever it doesn't play.
    @MainActor func saveMotion(_ url: URL, still: UIImage, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        let key = liveBoardAppKey(app)
        if self == .icon { try store.saveIconMotion(url, still: still, for: key); return }
        try store.saveMotion(url, for: key, kind: kind)
        // A video plays on its own, so an effect picked earlier for this game would hide it.
        if let own = StrataLooks.shared.own(key), own.style != .artwork, own.style != .smart { StrataLooks.shared.set(nil, for: key) }
    }
    @MainActor func remove(_ app: LCAppModel, _ store: LiveBoardArtworkStore) {
        let key = liveBoardAppKey(app)
        StrataOriginals.remove(self, key)
        store.remove(for: key, kind: kind)
        if self == .icon { store.remove(for: key, kind: .portrait); LiveBoardAppCustomization.shared.resetIcon(app) }
    }
    /// A copy of the whole picture it was cut from, to crop again; or of the saved one if that is all there is.
    @MainActor func copy(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> StrataFoundPicture? {
        let key = liveBoardAppKey(app)
        let original = StrataOriginals.find(self, key)
        let saved = self == .icon ? store.iconMotion(for: key) ?? LiveBoardAppCustomization.shared.iconFile(key) : store.fileURL(for: key, kind: kind)
        guard let file = original?.file ?? saved else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(file.pathExtension)
        guard (try? FileManager.default.copyItem(at: file, to: copy)) != nil else { return nil }
        var picture = StrataFoundPicture.file(copy)
        picture.crop = original?.crop
        return picture
    }
}

/// The uncropped pictures behind the saved ones, so a crop can be moved later.
@MainActor enum StrataOriginals {
    private struct Record: Codable { let file: String; let zoom: Double; let x: Double; let y: Double }
    private static let key = "StrataOriginalPictures"
    private static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Strata/Originals", isDirectory: true) }
    private static var records: [String: Record] {
        get { (try? JSONDecoder().decode([String: Record].self, from: Data((LCUtils.appGroupUserDefault.string(forKey: key) ?? "{}").utf8))) ?? [:] }
        set { if let data = try? JSONEncoder().encode(newValue) { LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: key) } }
    }
    static func find(_ slot: StrataArtSlot, _ game: String) -> (file: URL, crop: StrataCrop)? {
        guard let record = records[slot.rawValue + ":" + game] else { return nil }
        let file = folder.appendingPathComponent(record.file)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return (file: file, crop: StrataCrop(zoom: CGFloat(record.zoom), center: CGPoint(x: record.x, y: record.y)))
    }
    static func keep(_ slot: StrataArtSlot, _ game: String, motion: URL?, still: UIImage, crop: StrataCrop) {
        let name = UUID().uuidString + "." + (motion?.pathExtension ?? "jpg"), target = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var stored = false
        if let motion {
            // Long videos aren't worth keeping twice.
            let size = (try? motion.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
            stored = size < 40 * 1024 * 1024 && (try? FileManager.default.copyItem(at: motion, to: target)) != nil
        } else if let data = still.jpegData(compressionQuality: 0.92) { stored = (try? data.write(to: target)) != nil }
        remove(slot, game)
        guard stored else { return }
        records[slot.rawValue + ":" + game] = Record(file: name, zoom: Double(crop.zoom), x: Double(crop.center.x), y: Double(crop.center.y))
    }
    /// File name of each original, with the game it belongs to.
    static var owners: [String: String] {
        var result: [String: String] = [:]
        for (id, record) in records { if let mark = id.firstIndex(of: ":") { result[record.file] = String(id[id.index(after: mark)...]) } }
        return result
    }
    static func forget(_ game: String) { for slot in StrataArtSlot.allCases { remove(slot, game) } }
    static func remove(_ slot: StrataArtSlot, _ game: String) {
        guard let old = records.removeValue(forKey: slot.rawValue + ":" + game) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(old.file))
    }
}

/// Everything about how one game looks and sounds, in one place.
struct StrataGameDesign: View {
    let app: LCAppModel
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var sounds = StrataGameSounds.shared
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @State private var confirmingReset = false
    private var key: String { liveBoardAppKey(app) }
    private var links: Int { StrataGameLink.all(key).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Color.clear.aspectRatio(2.3, contentMode: .fit).overlay {
                    GeometryReader { geo in
                        let tall = geo.size.height * StrataArtSlot.tall.ratio
                        HStack(spacing: 10) {
                            StrataDesignPreview(app: app, artwork: artwork, tall: false).frame(width: max(0, geo.size.width - tall - 10), height: geo.size.height)
                            StrataDesignPreview(app: app, artwork: artwork, tall: true).frame(width: tall, height: geo.size.height)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Pictures")
                    slotCard(.icon)
                    HStack(spacing: 12) { slotCard(.background); slotCard(.tall) }
                    StrataLinkBar(app: app, slot: nil, artwork: artwork)
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Style")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StrataDesignLink(title: "Background effect", detail: effectDetail, symbol: "drop.fill", tint: .cyan) { StrataLookEditor(app: app, artwork: artwork) }
                        StrataDesignLink(title: "Music", detail: sounds.detail(key), symbol: "music.note", tint: .pink) { StrataGameMusicView(app: app) }
                        StrataDesignLink(title: "Name", detail: customization.name(app), symbol: "character.cursor.ibeam", tint: .orange) { StrataNameView(app: app) }
                        StrataDesignLink(title: "Discord & forums", detail: links == 0 ? "None" : links == 1 ? "1 link" : "\(links) links", symbol: "bubble.left.and.bubble.right.fill", tint: .indigo) { StrataCommunityView(app: app) }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Library")
                    StrataJournalCard(game: key)
                    StrataGameLibrarySection(app: app)
                }
                resetButton
            }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle("Game Config")
    }
    private var effectDetail: String {
        guard let own = looks.own(key) else { return "Same as other games" }
        return own.style.title
    }
    private func heading(_ title: String) -> some View { Text(title).font(.title3.weight(.semibold)) }
    private func slotCard(_ slot: StrataArtSlot) -> some View {
        StrataDesignPageButton { StrataArtSlotView(app: app, slot: slot, artwork: artwork) } label: {
            VStack(alignment: .leading, spacing: 8) {
                StrataSlotThumbnail(app: app, slot: slot, artwork: artwork).frame(maxWidth: .infinity).frame(height: 96)
                Label(slot.title, systemImage: slot.symbol).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(state(slot)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(10).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
    private func state(_ slot: StrataArtSlot) -> String {
        if slot.motion(app, artwork) != nil { return "Video or GIF" }
        if slot.isSet(app, artwork) { return "Your picture" }
        return slot == .icon ? "Original icon" : "Automatic"
    }
    private var resetButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if confirmingReset { StrataArtSlot.allCases.forEach { $0.remove(app, artwork) }; confirmingReset = false } else { confirmingReset = true }
            } label: {
                Label(confirmingReset ? "Tap again to remove all three pictures" : "Reset pictures", systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.red.opacity(confirmingReset ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(!StrataArtSlot.allCases.contains { $0.isSet(app, artwork) })
        }
    }
}

/// How the game appears in the launcher right now.
private struct StrataDesignPreview: View {
    let app: LCAppModel
    @ObservedObject var artwork: LiveBoardArtworkStore
    let tall: Bool
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    private var slot: StrataArtSlot { tall ? .tall : .background }
    private var video: URL? { slot.motion(app, artwork) }
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Color.black
            .overlay { background }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    StrataSlotThumbnail(app: app, slot: .icon, artwork: artwork).frame(width: tall ? 36 : 50, height: tall ? 36 : 50)
                    if !tall { Text(verbatim: customization.name(app)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6) }
                    Text(tall ? "PORTRAIT" : "LANDSCAPE").font(.system(size: 7, weight: .bold)).tracking(0.8).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
                }.shadow(color: .black.opacity(0.5), radius: 5).padding(tall ? 8 : 12)
            }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.12)))
            .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var background: some View {
        let look = looks.backdrop(app, video: video != nil, store: artwork)
        ZStack {
            if look.style != .artwork { StrataBackdropView(look: look, colors: StrataLooks.colors(look, app: app, store: artwork)) }
            if let video {
                if look.style == .artwork { StrataMotionView(url: video, playing: true, maxPixels: 640).id(video) }
            } else if let image = slot.image(app, artwork) {
                fill(image).opacity(look.style == .artwork ? 1 : look.artwork)
            } else if look.style == .artwork, let image = LiveBoardIconStore.background(app, dark: false) { fill(image) }
        }
    }
    private func fill(_ image: UIImage) -> some View { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
}

private struct StrataSlotThumbnail: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    @ObservedObject var artwork: LiveBoardArtworkStore
    var body: some View {
        if slot == .icon {
            GeometryReader { geo in
                LiveBoardIconImage(app: app, dark: false).strataIcon(radius: geo.size.width * 0.2, size: geo.size.width)
            }.aspectRatio(1, contentMode: .fit)
        } else {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            Color(white: 0.14).aspectRatio(slot.ratio, contentMode: .fit)
                .overlay { if let image = slot.image(app, artwork) ?? LiveBoardIconStore.background(app, dark: false) { Image(uiImage: image).resizable().scaledToFill() } }
                .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.14)))
        }
    }
}

/// A button that opens another page and works with a controller.
private struct StrataDesignPageButton<Page: View, Label: View>: View {
    @ViewBuilder let page: () -> Page
    @ViewBuilder let label: () -> Label
    @State private var open = false
    var body: some View {
        Button { open = true } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.strataPlain)
            .background(NavigationLink(isActive: $open) { page() } label: { EmptyView() }.hidden())
    }
}
private struct StrataDesignLink<Page: View>: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    @ViewBuilder let page: () -> Page
    var body: some View {
        StrataDesignPageButton(page: page) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(tint.gradientOrPlain, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
private extension Color {
    var gradientOrPlain: LinearGradient { LinearGradient(colors: [opacity(0.95), opacity(0.6)], startPoint: .top, endPoint: .bottom) }
}

/// Changes one picture: what it is for, how it looks now, and where to get another.
private struct StrataArtSlotView: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @State private var picking = false
    @State private var failure: String?
    /// Waits for the photo picker to close before the crop screen opens.
    @State private var picked: StrataFoundPicture?
    @State private var cropping: StrataFoundPicture?
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                preview.frame(maxWidth: .infinity).frame(height: 230)
                Text(slot.guidance).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button { failure = nil; picking = true } label: { row("Choose from Photos", detail: "Picture, video or GIF", symbol: "photo.on.rectangle", tint: .green) }.buttonStyle(.strataPlain)
                    StrataDesignPageButton { StrataArtworkBrowser(app: app, slot: slot, artwork: artwork) } label: { row("Find online", detail: "Pictures, GIFs and videos by the game’s name", symbol: "magnifyingglass", tint: .blue) }
                    StrataLinkBar(app: app, slot: slot, artwork: artwork)
                    if slot.isSet(app, artwork) {
                        if slot != .icon { StrataShuffleCard(key: liveBoardAppKey(app), kind: slot.kind, ratio: slot.ratio, artwork: artwork) }
                        Button { artwork.replacesNext = true; cropping = slot.copy(app, artwork) } label: { row("Adjust crop", detail: "Move or resize the part that shows", symbol: "crop", tint: .orange) }.buttonStyle(.strataPlain)
                        Button { slot.remove(app, artwork) } label: { row(slot != .icon && artwork.pictures(liveBoardAppKey(app), slot.kind).count > 1 ? "Remove all" : "Remove", detail: slot == .icon ? "Use the original icon" : "Use the automatic picture", symbol: "trash.fill", tint: .red) }.buttonStyle(.strataPlain)
                    }
                }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }.padding(18).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle(slot.title.ui)
        .sheet(isPresented: $picking, onDismiss: { cropping = picked; picked = nil }) {
            StrataArtworkPicker { image, motion, error in
                if let motion { picked = .file(motion) } else if let image { picked = .photo(image) } else { failure = error }
                picking = false
            }
        }
        .sheet(item: $cropping, onDismiss: { artwork.replacesNext = false }) { StrataPictureUse(app: app, slot: slot, picture: $0, referer: nil, artwork: artwork).strataUnturned() }
    }
    @ViewBuilder private var preview: some View {
        if let video = slot.motion(app, artwork) {
            Color.black.aspectRatio(slot.ratio, contentMode: .fit).overlay { StrataMotionView(url: video, playing: true, maxPixels: 640).id(video) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else { StrataSlotThumbnail(app: app, slot: slot, artwork: artwork) }
    }
    private func row(_ title: String, detail: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 40, height: 40).background(tint.gradientOrPlain, in: Circle())
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(12).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(Rectangle())
    }
}

/// Several pictures for one orientation, a different one at each visit.
private struct StrataShuffleCard: View {
    let key: String
    let kind: LiveBoardArtworkStore.Kind
    let ratio: CGFloat
    @ObservedObject var artwork: LiveBoardArtworkStore
    private var on: Bool { StrataMorePictures.shuffles(kind, key) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StrataNotedToggle(title: "Shuffle", note: on ? "Every picture you choose joins these" : "Show another picture at each visit", isOn: Binding(get: { on }, set: { artwork.shuffle($0, key, kind) }))
            if on {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(artwork.pictures(key, kind), id: \.self) { file in tile(file) } }.padding(.top, 6)
                }
            }
        }.padding(12).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    private func tile(_ file: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Color(white: 0.14).frame(width: 96 * ratio, height: 96)
            .overlay { if let image = artwork.picture(file, key, kind) { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(shape)
            .overlay(alignment: .topTrailing) {
                Button { artwork.removePicture(file, key, kind) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(.white, .black.opacity(0.6)).padding(3) }
                    .buttonStyle(.strataPlain).accessibilityLabel("Remove this picture")
            }
    }
}

/// The game menu, the same everywhere: the long press and the "..." button show exactly this.
enum StrataGameMenu {
    @MainActor static func items(_ app: LCAppModel, launch: @escaping () -> Void, performance: @escaping () -> Void,
                                 controller: @escaping () -> Void, design: @escaping () -> Void) -> [StrataMenuPanel.Item] {
        var items: [StrataMenuPanel.Item] = [
            .init(title: StrataRunningGames.isOpen(app) ? "Resume" : "Launch", symbol: "play.fill", action: launch)]
        if StrataPerformance.supports(app) { items.append(.init(title: "Performance", symbol: "speedometer", action: performance)) }
        if StrataPads.supports(app) { items.append(.init(title: "Controller", symbol: "gamecontroller.fill", action: controller)) }
        items += [
            // Favorite, category and app settings are inside.
            .init(title: "Game Config", symbol: "paintpalette.fill", action: design),
            .init(title: "Mods", symbol: "wand.and.stars") { StrataModsPresenter.show(app) }]
        if StrataGameFolder.url(app) != nil { items.append(.init(title: "Open Game Folder", symbol: "folder") { StrataGameFolder.open(app) }) }
        // Only while the game is still open behind Omni.
        if StrataRunningGames.isOpen(app) { items.append(.init(title: "Close Game", symbol: "xmark.circle") { StrataRunningGames.close(app) }) }
        return items
    }
}

/// Game Config's own part: favorite, category and the app's settings.
private struct StrataGameLibrarySection: View {
    let app: LCAppModel
    @AppStorage("LiveBoardFavorites", store: LCUtils.appGroupUserDefault) private var favorites = "[]"
    private var key: String { liveBoardAppKey(app) }
    private var keys: [String] { (try? JSONDecoder().decode([String].self, from: Data(favorites.utf8))) ?? [] }
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            let on = keys.contains(key)
            Button {
                let next = on ? keys.filter { $0 != key } : keys + [key]
                if let data = try? JSONEncoder().encode(next), let text = String(data: data, encoding: .utf8) { favorites = text }
            } label: { card("Favorite", on ? "Yes" : "No", on ? "star.fill" : "star", .yellow) }.buttonStyle(.strataPlain)
            StrataDesignLink(title: "Category", detail: "Where it is filed", symbol: "tag.fill", tint: .mint) { StrataCategoryPicker(app: app) }
            if app.appInfo is StrataPhoneAppInfo {
                StrataDesignLink(title: "App Settings", detail: "iPhone app", symbol: "gearshape.fill", tint: .gray) { StrataPhoneAppsView() }
            } else if !(app.appInfo is BuiltInSideStoreAppInfo) && !(app.appInfo is StrataSettingsAppInfo) {
                StrataDesignLink(title: "App Settings", detail: "Data, JIT, language", symbol: "gearshape.fill", tint: .gray) { LCAppSettingsView(model: app).environmentObject(DataManager.shared.model) }
            }
        }
    }
    private func card(_ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 38, height: 38).background(tint.gradientOrPlain, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// Games that stay open in their own process after returning to Omni.
@MainActor enum StrataRunningGames {
    static func isOpen(_ app: LCAppModel) -> Bool {
        guard #available(iOS 16.0, *), MultitaskManager.isMultitasking(), let folder = app.uiSelectedContainer?.folderName else { return false }
        return MultitaskDockManager.shared.apps.contains { $0.appUUID == folder }
    }
    static func close(_ app: LCAppModel) {
        guard #available(iOS 16.0, *), let folder = app.uiSelectedContainer?.folderName else { return }
        MultitaskDockManager.shared.closeAppFromControls(uuid: folder)
    }
}

/// Puts one game in a category, by touch or controller.
struct StrataCategoryPicker: View {
    let app: LCAppModel
    @AppStorage("LiveBoardModeLibraries", store: LCUtils.appGroupUserDefault) private var saved = "{}"
    @State private var name = ""
    @State private var problem = false
    private var library: LiveBoardModeLibrary { LiveBoardSharedCategories.library(LiveBoardLibraryCache.decode(saved), mode: "cinematic") }
    private var key: String { liveBoardAppKey(app) }
    private func change(_ action: (inout LiveBoardModeLibrary) -> Void) {
        var all = LiveBoardLibraryCache.decode(saved), state = library
        action(&state)
        LiveBoardSharedCategories.store(state, mode: "cinematic", into: &all)
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) { saved = text }
    }
    var body: some View {
        Form {
            Section {
                row("None", value: nil)
                ForEach(library.categories, id: \.self) { value in row(value, value: value) }
            }
            Section("New category") {
                TextField("Name", text: $name).submitLabel(.done).onSubmit(add)
                Button("Add and use", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                if problem { Text("That name is already used or too long.").font(.footnote).foregroundStyle(.red) }
            }
        }.navigationTitle("Category")
    }
    private func add() {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var added = false
        change { state in added = state.addCategory(value); if added { state.assignments[key] = value } }
        problem = !added
        if added { name = "" }
    }
    private func row(_ title: String, value: String?) -> some View {
        let chosen = library.assignments[key] == value
        return Button { change { $0.assignments[key] = value } } label: {
            HStack { Text(title); Spacer(minLength: 8); if chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(.blue) } }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
