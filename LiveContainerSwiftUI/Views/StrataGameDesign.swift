import SwiftUI

/// One of a game's pictures. Choosing one applies it to every interface that shows it.
enum StrataArtSlot: String, CaseIterable, Identifiable {
    case cover, background, portrait, tall, icon
    /// The four pictures, as pairs for each way of holding the screen.
    static let artwork: [Self] = [.cover, .background, .portrait, .tall]
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cover: return "Landscape icon"
        case .background: return "Landscape background"
        case .portrait: return "Portrait icon"
        case .tall: return "Portrait background"
        case .icon: return "App icon"
        }
    }
    var symbol: String {
        switch self {
        case .cover: return "rectangle"
        case .background: return "rectangle.fill"
        case .portrait: return "rectangle.portrait"
        case .tall: return "rectangle.portrait.fill"
        case .icon: return "app"
        }
    }
    var guidance: String {
        switch self {
        case .cover: return "The game’s wide tile. Some interfaces show only its middle, as a square."
        case .background: return "Fills the screen behind the game when the screen is held sideways, and on a TV."
        case .portrait: return "The game’s tall tile, in Shelf and Big Picture."
        case .tall: return "Fills the screen behind the game when the iPhone is held upright."
        case .icon: return "The small square icon, used in iOS Home and wherever a game has no picture. A video or GIF becomes a still."
        }
    }
    /// The one used instead while this one isn't set.
    var partner: Self? {
        switch self {
        case .cover: return .portrait
        case .portrait: return .cover
        case .background: return .tall
        case .tall: return .background
        case .icon: return nil
        }
    }
    var ratio: CGFloat {
        switch self {
        case .background, .cover: return 16 / 9
        case .portrait: return 0.68
        case .tall: return 0.462
        case .icon: return 1
        }
    }
    /// The shape to crop to: this iPhone's own screen for backgrounds, or a TV's.
    @MainActor func screenRatio(tv: Bool) -> CGFloat {
        let screen = UIScreen.main.bounds.size, long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        guard short > 0 else { return ratio }
        if self == .background { return tv ? 16 / 9 : long / short }
        return self == .tall ? short / long : ratio
    }
    /// What to search the web for.
    var searchWords: String {
        switch self {
        case .cover: return "game cover art landscape"
        case .background: return "game wallpaper"
        case .portrait: return "game poster"
        case .tall: return "game phone wallpaper"
        case .icon: return "game icon"
        }
    }
    private var kind: LiveBoardArtworkStore.Kind {
        switch self {
        case .background: return .background
        case .tall: return .tall
        case .portrait: return .portrait
        case .cover, .icon: return .cover
        }
    }

    @MainActor func image(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> UIImage? {
        switch self {
        case .icon: return LiveBoardIconStore.image(app, dark: false)
        case .background, .tall:
            let key = liveBoardAppKey(app), other: LiveBoardArtworkStore.Kind = self == .tall ? .background : .tall
            return store.image(for: key, kind: store.hasArtwork(for: key, kind: kind) ? kind : other)
        case .cover, .portrait: return store.tile(for: liveBoardAppKey(app), kind: kind)
        }
    }
    @MainActor func motion(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> URL? { self == .icon ? nil : store.motionURL(for: liveBoardAppKey(app), kind: kind) }
    @MainActor func isSet(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> Bool {
        self == .icon ? LiveBoardAppCustomization.shared.image(app) != nil : store.hasArtwork(for: liveBoardAppKey(app), kind: kind)
    }
    @MainActor func save(_ image: UIImage, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        if self == .icon { try LiveBoardAppCustomization.shared.saveIcon(image, app: app) } else { try store.save(image, for: liveBoardAppKey(app), kind: kind) }
    }
    @MainActor func saveMotion(_ url: URL, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        let key = liveBoardAppKey(app)
        try store.saveMotion(url, for: key, kind: kind)
        // A video plays on its own, so an effect picked earlier for this game would hide it.
        if self == .background || self == .tall, let own = StrataLooks.shared.own(key), own.style != .artwork { StrataLooks.shared.set(nil, for: key) }
    }
    @MainActor func remove(_ app: LCAppModel, _ store: LiveBoardArtworkStore) {
        if self == .icon { LiveBoardAppCustomization.shared.resetIcon(app) } else { store.remove(for: liveBoardAppKey(app), kind: kind) }
    }
    /// A copy of the saved file, to crop again.
    @MainActor func copy(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> StrataFoundPicture? {
        guard self != .icon, let file = store.fileURL(for: liveBoardAppKey(app), kind: kind) else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(file.pathExtension)
        guard (try? FileManager.default.copyItem(at: file, to: copy)) != nil else { return nil }
        return .file(copy)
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
                    heading("Pictures", "Icon is the game’s tile. Background fills the screen behind it. Set once for every interface.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) { ForEach(StrataArtSlot.artwork) { slot in slotCard(slot) } }
                    StrataLinkBar(app: app, slot: nil, artwork: artwork)
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Style", "Give this game its own mood.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StrataDesignLink(title: "Background effect", detail: effectDetail, symbol: "drop.fill", tint: .cyan) { StrataLookEditor(app: app, artwork: artwork) }
                        StrataDesignLink(title: "Preview sound", detail: sounds.url(key) == nil ? "None" : "Added", symbol: "music.note", tint: .pink) { StrataPreviewSoundView(app: app) }
                        StrataDesignLink(title: "App icon", detail: StrataArtSlot.icon.isSet(app, artwork) ? "Your picture" : "Original", symbol: "app.fill", tint: .green) { StrataArtSlotView(app: app, slot: .icon, artwork: artwork) }
                        StrataDesignLink(title: "Name", detail: customization.name(app), symbol: "character.cursor.ibeam", tint: .orange) { StrataNameView(app: app) }
                        StrataDesignLink(title: "Discord & forums", detail: links == 0 ? "None" : links == 1 ? "1 link" : "\(links) links", symbol: "bubble.left.and.bubble.right.fill", tint: .indigo) { StrataCommunityView(app: app) }
                    }
                }
                resetButton
            }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle("Game Design")
    }
    private var effectDetail: String {
        guard let own = looks.own(key) else { return "Same as other games" }
        return own.style.title
    }
    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }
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
        if let partner = slot.partner, partner.isSet(app, artwork) { return "Uses \(partner.title.lowercased())" }
        return "Automatic"
    }
    private var resetButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if confirmingReset { StrataArtSlot.artwork.forEach { $0.remove(app, artwork) }; confirmingReset = false } else { confirmingReset = true }
            } label: {
                Label(confirmingReset ? "Tap again to remove all four pictures" : "Reset pictures", systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.red.opacity(confirmingReset ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(!StrataArtSlot.artwork.contains { $0.isSet(app, artwork) })
            Text("Goes back to the automatic pictures. The effect, sound, name and app icon stay.").font(.caption).foregroundStyle(.secondary)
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
    private var video: URL? { slot.motion(app, artwork) ?? (slot.isSet(app, artwork) ? nil : slot.partner?.motion(app, artwork)) }
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Color.black
            .overlay { background }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    StrataSlotThumbnail(app: app, slot: tall ? .portrait : .cover, artwork: artwork).frame(width: tall ? 34 : 78, height: tall ? 50 : 44)
                    if !tall { Text(customization.name(app)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6) }
                    Text(tall ? "PORTRAIT" : "LANDSCAPE").font(.system(size: 7, weight: .bold)).tracking(0.8).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
                }.shadow(color: .black.opacity(0.5), radius: 5).padding(tall ? 8 : 12)
            }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.12)))
            .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var background: some View {
        let look = looks.backdrop(key, video: video != nil)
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
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Color(white: 0.14).aspectRatio(slot.ratio, contentMode: .fit)
            .overlay {
                if let image = slot.image(app, artwork) { Image(uiImage: image).resizable().scaledToFill() }
                else if slot == .background || slot == .tall, let image = LiveBoardIconStore.background(app, dark: false) { Image(uiImage: image).resizable().scaledToFill() }
                else { LiveBoardIconImage(app: app, dark: false).padding(slot == .icon ? 0 : 10) }
            }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.14)))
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
                        if slot != .icon { Button { cropping = slot.copy(app, artwork) } label: { row("Adjust crop", detail: "Zoom or move the picture you have", symbol: "crop", tint: .orange) }.buttonStyle(.strataPlain) }
                        Button { slot.remove(app, artwork) } label: { row("Remove", detail: slot == .icon ? "Use the original icon" : "Use the automatic picture", symbol: "trash.fill", tint: .red) }.buttonStyle(.strataPlain)
                    }
                }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }.padding(18).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle(slot.title)
        .sheet(isPresented: $picking, onDismiss: { cropping = picked; picked = nil }) {
            StrataArtworkPicker { image, motion, error in
                if let motion { picked = .file(motion) } else if let image { picked = .photo(image) } else { failure = error }
                picking = false
            }
        }
        .sheet(item: $cropping) { StrataPictureUse(app: app, slot: slot, picture: $0, referer: nil, artwork: artwork) }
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

/// The game menu, the same everywhere: Launch, Game Design, favorite, folder, settings.
enum StrataGameMenu {
    @MainActor static func items(_ app: LCAppModel, favorite: Bool, launch: @escaping () -> Void, design: @escaping () -> Void,
                                 toggleFavorite: @escaping () -> Void, settings: @escaping () -> Void) -> [StrataMenuPanel.Item] {
        var items: [StrataMenuPanel.Item] = [
            .init(title: "Launch", symbol: "play.fill", action: launch),
            .init(title: "Game Design", symbol: "paintpalette.fill", action: design),
            .init(title: favorite ? "Remove Favorite" : "Add Favorite", symbol: favorite ? "star.slash" : "star", action: toggleFavorite)]
        if StrataGameFolder.url(app) != nil { items.append(.init(title: "Open Game Folder", symbol: "folder") { StrataGameFolder.open(app) }) }
        items.append(.init(title: "App Settings", symbol: "gearshape", action: settings))
        return items
    }
}
