import SwiftUI
import CoreText

// MARK: Home name

/// A name that appears now and then in the background, with a finish and an animation.
struct StrataHomeName: Codable, Equatable {
    enum Font: String, Codable, CaseIterable {
        case poster, marquee, tubes, royal, fashion, signature, retro, brush, gothic, arcade, tall
        case modern, light, rounded, serif, mono, elegant, geometric, engraved, script, typewriter
        var title: String { rawValue.capitalized }
        /// Letters that touch each other can't be spaced or moved apart.
        var joined: Bool { self == .script || self == .signature || self == .retro }
        /// The first row comes with Omni, the last five with iOS; the others are Apple's system designs.
        var family: String? {
            switch self {
            case .poster: return StrataFonts.named("Anton-Regular")
            case .marquee: return StrataFonts.named("Limelight-Regular")
            case .tubes: return StrataFonts.named("Monoton-Regular")
            case .royal: return StrataFonts.named("CinzelDecorative-Bold")
            case .fashion: return StrataFonts.named("AbrilFatface-Regular")
            case .signature: return StrataFonts.named("AlexBrush-Regular")
            case .retro: return StrataFonts.named("Pacifico-Regular")
            case .brush: return StrataFonts.named("SedgwickAveDisplay-Regular")
            case .gothic: return StrataFonts.named("UnifrakturCook-Bold")
            case .arcade: return StrataFonts.named("Audiowide-Regular")
            case .tall: return StrataFonts.named("BebasNeue-Regular")
            case .elegant: return "Didot"
            case .geometric: return "Futura-Medium"
            case .engraved: return "Copperplate"
            case .script: return "SnellRoundhand-Bold"
            case .typewriter: return "AmericanTypewriter"
            default: return nil
            }
        }
    }
    /// How the letters sit in the picture behind them.
    enum Blend: String, Codable, CaseIterable { case natural, frosted, solid, glow
        var title: String { rawValue.capitalized }
    }
    enum Finish: String, Codable, CaseIterable { case match, white, black, gold, chrome, neon, sunset, ice
        var title: String { self == .match ? "Match background" : rawValue.capitalized }
    }
    enum Motion: String, Codable, CaseIterable { case none, shimmer, glow, wave, drift, mist, breathe
        var title: String {
            switch self {
            case .drift: return "Peaceful drift"
            case .breathe: return "Breathing"
            default: return rawValue.capitalized
            }
        }
        /// Made for atmosphere: slow and few, and the whole name need not be on screen or complete.
        var mood: Bool { self == .drift || self == .mist || self == .breathe }
    }
    enum Tilt: String, Codable, CaseIterable { case straight, slight, free
        var title: String { rawValue.capitalized }
    }
    /// How many names there are, and how quickly they follow each other.
    enum Frequency: String, Codable, CaseIterable { case rarely, sometimes, often, always
        var title: String {
            switch self {
            case .rarely: return "Rarely"
            case .sometimes: return "Sometimes"
            case .often: return "Often"
            case .always: return "Almost always"
            }
        }
        /// How many may show together.
        var most: Int {
            switch self {
            case .rarely: return 1
            case .sometimes: return 3
            case .often: return 5
            case .always: return 7
            }
        }
        /// Seconds between two arrivals.
        var gap: ClosedRange<Double> {
            switch self {
            case .rarely: return 25...50
            case .sometimes: return 4...9
            case .often: return 1.6...4
            case .always: return 0.6...1.8
            }
        }
    }
    var text = ""
    var style: Style = .depth
    /// The styles switched on together. Empty in what an earlier version saved: then `style` alone.
    var styles: [Style] = []
    var frequency: Frequency = .sometimes
    var font: Font = .poster
    var finish: Finish = .match
    var motion: Motion = .none
    var blend: Blend = .natural
    var tilt: Tilt = .slight
    /// 1 is the usual size and strength.
    var size: Double = 1
    var strength: Double = 1
    var spacing: Double = 0.07
    var capitals = false
    static let key = "StrataHomeName"
    static func decode(_ text: String) -> StrataHomeName { (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? .init() }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    func colors(_ tint: [Color]?) -> [Color] {
        switch finish {
        case .match: return tint ?? [.white, .white.opacity(0.8)]
        case .white: return [.white]
        case .black: return [Color(white: 0.04)]
        case .gold: return [Color(red: 1, green: 0.93, blue: 0.70), Color(red: 0.93, green: 0.70, blue: 0.32), Color(red: 0.74, green: 0.50, blue: 0.18)]
        case .chrome: return [.white, Color(white: 0.62), Color(white: 0.92), Color(white: 0.5)]
        case .neon: return [Color(red: 0.45, green: 1, blue: 0.95), Color(red: 0.35, green: 0.65, blue: 1)]
        case .sunset: return [Color(red: 1, green: 0.82, blue: 0.45), Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.75, green: 0.35, blue: 0.95)]
        case .ice: return [Color(red: 0.88, green: 0.97, blue: 1), Color(red: 0.55, green: 0.80, blue: 1)]
        }
    }
    var shownText: String { capitals ? text.uppercased() : text }
    /// Letters, so each can move on its own. Scripts with joined letters stay whole.
    var pieces: [String] {
        let joined = font.joined || text.unicodeScalars.contains { (0x0590...0x10FF).contains($0.value) }
        return joined ? [shownText] : shownText.map(String.init)
    }
    private func measuring(_ size: CGFloat) -> UIFont {
        if let family = font.family, let named = UIFont(name: family, size: size) { return named }
        let base = UIFont.systemFont(ofSize: size, weight: font == .light ? .light : .bold)
        let design: UIFontDescriptor.SystemDesign = font == .serif ? .serif : font == .mono ? .monospaced : font == .rounded ? .rounded : .default
        return base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
    }
    func width(_ size: CGFloat) -> CGFloat {
        let font = measuring(size)
        return pieces.reduce(0) { $0 + ($1 as NSString).size(withAttributes: [.font: font]).width }
    }
    func uiFont(_ size: CGFloat) -> SwiftUI.Font {
        if let family = font.family { return .custom(family, fixedSize: size) }
        switch font {
        case .light: return .system(size: size, weight: .light)
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .serif: return .system(size: size, weight: .semibold, design: .serif)
        case .mono: return .system(size: size, weight: .semibold, design: .monospaced)
        default: return .system(size: size, weight: .semibold)
        }
    }
}
extension StrataHomeName {
    /// Anything an earlier version didn't save keeps its usual value.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func read<Value: Decodable>(_ key: CodingKeys, _ usual: Value) -> Value { (try? values.decode(Value.self, forKey: key)) ?? usual }
        text = read(.text, text); style = read(.style, style); styles = read(.styles, styles); frequency = read(.frequency, frequency); font = read(.font, font)
        finish = read(.finish, finish); motion = read(.motion, motion); blend = read(.blend, blend); tilt = read(.tilt, tilt)
        size = min(2, max(0.5, read(.size, size))); strength = min(1.6, max(0.3, read(.strength, strength)))
        spacing = min(0.5, max(0, read(.spacing, spacing))); capitals = read(.capitals, capitals)
    }
}
/// The fonts that come with Omni, under the Open Font License.
enum StrataFonts {
    private final class Place {}
    private static let ready: Bool = {
        let bundle = Bundle(for: Place.self)
        let files = (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []) + (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for file in files { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
        return !files.isEmpty
    }()
    static func named(_ name: String) -> String { _ = ready; return name }
}
/// How often the name appears; also shown directly in Customize.
struct StrataNameFrequencyPicker: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    var body: some View {
        let name = StrataHomeName.decode(saved)
        if !name.text.isEmpty {
            StrataPicker("How often it appears", selection: Binding(get: { name.frequency }, set: { var next = name; next.frequency = $0; saved = next.encoded }),
                         options: StrataHomeName.Frequency.allCases) { $0.title }
        }
    }
}

struct StrataHomeNameEditor: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    @StateObject private var artwork = LiveBoardArtworkStore()
    private var name: StrataHomeName { StrataHomeName.decode(saved) }
    private var previewLook: StrataLook { var look = StrataLooks.shared.common; if look.style == .artwork || look.style == .smart { look.style = .flow }; return look }
    private func binding<Value>(_ path: WritableKeyPath<StrataHomeName, Value>) -> Binding<Value> {
        Binding(get: { name[keyPath: path] }, set: { value in var next = name; next[keyPath: path] = value; saved = next.encoded })
    }
    private var typed: Binding<String> { Binding(get: { name.text }, set: { var next = name; next.text = String($0.prefix(32)); saved = next.encoded }) }
    var body: some View {
        Form {
            Section {
                preview.frame(height: 210).clipped().listRowInsets(EdgeInsets())
                TextField("Your name, e.g. Alex’s Arcade", text: typed).submitLabel(.done)
                StrataNameFrequencyPicker()
            }
            if !name.text.isEmpty { styles; letters; look }
        }.navigationTitle("Home name").navigationBarTitleDisplayMode(.inline)
    }
    private var styles: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) { ForEach(StrataHomeName.Style.allCases, id: \.self) { style in styleTile(style) } }.padding(.vertical, 4)
            }
            Toggle("All styles", isOn: Binding(get: { name.on.count == StrataHomeName.Style.allCases.count },
                                                set: { var next = name; next.use($0 ? StrataHomeName.Style.allCases : [name.on[0]]); saved = next.encoded }))
        } header: { Text("Style") } footer: { Text(name.on.count == 1 ? name.on[0].note : "Switched-on styles work together") }
    }
    private func styleTile(_ style: StrataHomeName.Style) -> some View {
        var sample = name; sample.use([style]); sample.size = 1
        let chosen = name.on.contains(style), shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let word = String(name.shownText.split(separator: " ").first.map(String.init)?.prefix(8) ?? "Omni")
        return Button { var next = name; next.toggle(style); saved = next.encoded } label: {
            VStack(spacing: 6) {
                ZStack {
                    if let picture { Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() } }
                    else { LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing) }
                    StrataNameFitted(name: sample, text: word, tint: StrataLooks.tint(previewLook.palette.colors), picture: picture).strataUnturned().padding(14)
                }.frame(width: 132, height: 82).clipShape(shape).overlay(shape.strokeBorder(.white, lineWidth: chosen ? 2.5 : 0))
                    .overlay(alignment: .topTrailing) { if chosen { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(.white, .blue).padding(5) } }
                Text(style.title).font(.caption.weight(chosen ? .semibold : .regular)).foregroundStyle(chosen ? Color.primary : Color.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel(style.title.ui).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private var letters: some View {
        Section("Letters") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) { ForEach(StrataHomeName.Font.allCases, id: \.self) { font in fontTile(font) } }.padding(.vertical, 4)
            }
            Toggle("Capitals", isOn: binding(\.capitals))
            slider("Size", \.size, 0.5...2)
            slider("Spacing", \.spacing, 0...0.5)
        }
    }
    private var look: some View {
        let floats = name.floats, titled = name.titled
        return Section("Look") {
            if floats { Picker("Blend", selection: binding(\.blend)) { ForEach(StrataHomeName.Blend.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented) }
            if titled || name.blend != .frosted { StrataPicker("Colour", selection: binding(\.finish), options: StrataHomeName.Finish.allCases) { $0.title } }
            slider("Strength", \.strength, 0.3...1.6)
            if floats { StrataPicker("Angle", selection: binding(\.tilt), options: StrataHomeName.Tilt.allCases) { $0.title }
            StrataPicker("Animation", selection: binding(\.motion), options: StrataHomeName.Motion.allCases) { $0.title } }
        }
    }
    private func slider(_ title: String, _ path: WritableKeyPath<StrataHomeName, Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 14) { Text(title).frame(width: 74, alignment: .leading); Slider(value: binding(path), in: range).accessibilityLabel(title.ui) }
    }
    private func fontTile(_ font: StrataHomeName.Font) -> some View {
        var sample = name; sample.font = font
        let chosen = name.font == font
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { binding(\.font).wrappedValue = font } label: {
            VStack(spacing: 4) {
                Text(String(sample.shownText.prefix(6))).font(sample.uiFont(21)).lineLimit(1).minimumScaleFactor(0.5).frame(width: 82, height: 40)
                Text(font.title).font(.caption2).foregroundStyle(.secondary)
            }.padding(8).background(Color.white.opacity(0.07), in: shape)
                .overlay(shape.strokeBorder(.white, lineWidth: chosen ? 2 : 0)).contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private var picture: UIImage? {
        let style = StrataLooks.shared.common.style
        return style == .artwork || style == .smart ? StrataLastSelection.key.flatMap { artwork.backdrop(for: $0) } : nil
    }
    /// Over the picture of the game last selected, so it looks as it will in the launcher.
    @ViewBuilder private var preview: some View {
        let picture = self.picture
        ZStack {
            if let picture { Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped() }
            else { StrataBackdropView(look: previewLook, colors: previewLook.palette.colors) }
            if name.text.isEmpty { Text("Your name appears here").foregroundStyle(.white.opacity(0.7)) }
            else { StrataNameScene(name: name, tint: StrataLooks.tint(previewLook.palette.colors), picture: picture, pictureID: picture.map { "preview:\(ObjectIdentifier($0).hashValue)" } ?? "", avoidsControls: false).strataUnturned() }
        }
    }
}

// MARK: Background effect

/// Edits the common background, or one game's own when `app` is given.
struct StrataLookEditor: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    /// As iOS Home's wallpaper: without a selected game, choices about game pictures and colours do nothing.
    var home = false
    @ObservedObject private var looks = StrataLooks.shared
    @AppStorage(StrataArtworkTransition.key, store: LCUtils.appGroupUserDefault) private var transition = StrataArtworkTransition.fade
    private var key: String? { app.map(liveBoardAppKey) }
    private var look: StrataLook {
        var look = looks.look(for: key)
        if home, look.style == .artwork || look.style == .smart { look.style = .flow }
        return look
    }
    private var styles: [StrataLook.Style] { StrataLook.Style.choices.filter { !home || ($0 != .artwork && $0 != .smart) } }
    private var follows: Bool { key.map { looks.own($0) == nil } ?? false }
    private func change(_ edit: (inout StrataLook) -> Void) { var next = look; edit(&next); looks.set(next, for: key) }

    var body: some View {
        Form {
            Section { preview.frame(height: 190).listRowInsets(EdgeInsets()) }
            if let key {
                Section { Toggle("Same as other games", isOn: Binding(get: { follows }, set: { looks.set($0 ? nil : looks.common, for: key) })) }
            }
            if !follows {
                Section("Effect") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                        ForEach(styles) { style in styleTile(style) }
                    }.padding(.vertical, 6)
                }
                if look.style != .artwork, look.style != .smart {
                    Section("Colours") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 10)], spacing: 12) {
                            ForEach(StrataLook.Palette.allCases.filter { !home || $0 != .game }) { palette in swatch(palette) }
                        }.padding(.vertical, 6)
                    }
                }
                if look.style != .artwork {
                    Section("Movement") {
                        Picker("Movement", selection: Binding(get: { look.motion }, set: { value in change { $0.motion = value } })) {
                            ForEach(StrataLook.Motion.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                }
                if !home, look.style != .artwork, look.style != .smart {
                    Section { Slider(value: Binding(get: { look.artwork }, set: { value in change { $0.artwork = value } }), in: 0...1) } header: { Text("Game picture showing through") }
                }
            }
            if app == nil, !home {
                Section("Change of game") {
                    Picker("Transition", selection: $transition) { ForEach(StrataArtworkTransition.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                        .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle(home ? "Effect" : app == nil ? "Background" : "Background effect").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var preview: some View {
        if look.style == .artwork {
            ZStack {
                Color(white: 0.1)
                if let app, let image = artwork.backdrop(for: liveBoardAppKey(app)) ?? LiveBoardIconStore.background(app, dark: false) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else { Label("Each game’s own picture", systemImage: "photo").foregroundStyle(.secondary) }
            }.frame(height: 190).clipped()
        } else {
            let shown = look.style == .smart ? looks.smart(look, app: app, store: artwork) : look
            StrataBackdropView(look: shown, colors: StrataLooks.colors(shown, app: app, store: artwork))
        }
    }
    private func styleTile(_ style: StrataLook.Style) -> some View {
        var sample = look; sample.style = style; sample.motion = .still
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { change { $0.style = style } } label: {
            VStack(spacing: 6) {
                ZStack {
                    if style == .artwork { Color(white: 0.2); Image(systemName: "photo").font(.title2) }
                    else if style == .smart {
                        LinearGradient(colors: [.blue, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "sparkles").font(.title2)
                    } else { StrataBackdropView(look: sample, colors: StrataLooks.colors(sample, app: app, store: artwork)) }
                }.frame(height: 62).clipShape(shape)
                    .overlay(shape.strokeBorder(look.style == style ? Color.white : Color.white.opacity(0.12), lineWidth: look.style == style ? 2.5 : 1))
                Text(style.title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(look.style == style ? .isSelected : [])
    }
    private func swatch(_ palette: StrataLook.Palette) -> some View {
        let list = palette.colors.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
        let selected = look.palette == palette
        return Button { change { $0.palette = palette } } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [list[2], list[1], list[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                    if palette == .game { Image(systemName: "gamecontroller.fill").font(.footnote) }
                }.frame(width: 40, height: 40).overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2.5 : 0))
                Text(palette.title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// How one game's picture gives way to the next.
enum StrataArtworkTransition: String, CaseIterable {
    case fade, zoom, slide
    static let key = "StrataArtworkTransition"
    static var current: Self { Self(rawValue: LCUtils.appGroupUserDefault.string(forKey: key) ?? "") ?? .fade }
}

// MARK: Portrait and landscape interfaces

/// Which interface shows in each orientation. Off by default: one interface for both.
enum StrataInterfaceSplit {
    static let key = "StrataSplitInterfaces"
    static let portraitKey = "StrataPortraitMode"
    static let landscapeKey = "StrataLandscapeMode"
    static var isOn: Bool { LCUtils.appGroupUserDefault.bool(forKey: key) }
    /// Whether an interface can appear now, in either orientation.
    static func uses(_ mode: LiveBoardMode) -> Bool {
        let store = LCUtils.appGroupUserDefault
        let keys = isOn ? [portraitKey, landscapeKey] : ["LiveBoardMode"]
        return keys.contains { (store.string(forKey: $0) ?? LiveBoardMode.ios.rawValue) == mode.rawValue }
    }
    private static func text(_ key: String) -> String? { LCUtils.appGroupUserDefault.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
    private static var mode: String { text("LiveBoardMode") ?? LiveBoardMode.ios.rawValue }
    static var upright: String { isOn ? text(portraitKey) ?? mode : mode }
    /// nil when Omni stays upright.
    static var sideways: String? {
        if isOn { return text(landscapeKey) ?? mode }
        return mode == LiveBoardMode.ios.rawValue || text(StrataRotation.key) == StrataRotation.portrait.rawValue ? nil : mode
    }
    static func choose(upright next: String, sideways other: String?) {
        let store = LCUtils.appGroupUserDefault
        store.set(next, forKey: portraitKey); store.set(next, forKey: "LiveBoardMode")
        guard let other else {
            store.set(false, forKey: key)
            store.set((next == LiveBoardMode.ios.rawValue ? StrataRotation.automatic : .portrait).rawValue, forKey: StrataRotation.key)
            return
        }
        store.set(other, forKey: landscapeKey)
        // Both can only appear if Omni may rotate.
        if text(StrataRotation.key) != StrataRotation.automatic.rawValue { store.set(StrataRotation.automatic.rawValue, forKey: StrataRotation.key) }
        store.set(next != other, forKey: key)
    }
    // MARK: The user's own designs
    /// Shows a design only where asked; the other way of holding the phone keeps its interface.
    @MainActor static func use(_ id: String, portrait: Bool, landscape: Bool) {
        let own = LiveBoardMode.mine.rawValue
        let up = portrait ? own : upright, side = landscape ? own : sideways
        var all = StrataOwnEditor.all
        if portrait { all.use(id, false) }
        if landscape { all.use(id, true) }
        StrataOwnEditor.all = all
        choose(upright: up, sideways: side)
    }
    @MainActor static func shows(_ id: String, wide: Bool) -> Bool { (wide ? sideways : upright) == LiveBoardMode.mine.rawValue && StrataOwnEditor.all.current(wide).id == id }
    @MainActor static func shows(_ id: String) -> Bool { shows(id, wide: false) || shows(id, wide: true) }
    @MainActor static func `where`(_ id: String) -> String? {
        switch (shows(id, wide: false), shows(id, wide: true)) {
        case (true, true): return "Portrait and landscape"
        case (true, false): return "Portrait"
        case (false, true): return "Landscape"
        default: return nil
        }
    }
}
// MARK: Customize panel

/// The pages about how Omni looks and sounds. Settings holds them; an interface's Customize opens the very same ones.
enum StrataCustomizePage: String, CaseIterable, Identifiable {
    case interface, background, icons, buttons, sound, name
    var id: String { rawValue }
    var title: String {
        switch self {
        case .interface: return "Interface"
        case .background: return "Background"
        case .icons: return "Icons"
        case .buttons: return "Buttons"
        case .sound: return "Sound"
        case .name: return "Home name"
        }
    }
    var symbol: String {
        switch self {
        case .interface: return "square.grid.3x3.fill"
        case .background: return "sparkles"
        case .icons: return "cube.fill"
        case .buttons: return "circle.grid.2x1.fill"
        case .sound: return "speaker.wave.2.fill"
        case .name: return "textformat"
        }
    }
    /// iOS Home has its own wallpapers and no round buttons.
    var home: Bool { self != .background && self != .buttons && self != .name }
}

struct StrataCustomizePageView: View {
    let page: StrataCustomizePage
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    let close: () -> Void
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var previews = true
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var muted = false
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkIcons = false
    @ObservedObject private var icons = StrataIcons.shared
    var body: some View {
        switch page {
        case .interface: form { Section { interfaceRows }; StrataOwnSection(apps: DataManager.shared.model.apps) }
        case .background: StrataLookEditor(app: nil, artwork: artwork)
        case .icons: form { iconRows }
        case .buttons: StrataDockEditor()
        case .sound: form { soundRows }
        case .name: StrataHomeNameEditor()
        }
    }
    private func form<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        Form { rows() }.navigationTitle(page.title.ui).navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var iconRows: some View {
        // Only Cinematic and Big Picture turn the icons at the sides.
        let turns = StrataInterfaceSplit.uses(.cinematic) || StrataInterfaceSplit.uses(.bigPicture)
        StrataPicker("Icon style", selection: $icons.style.preset, options: StrataIconStyle.Preset.allCases) { $0.title }
        StrataPageLink { StrataIconEditor(app: app, turns: turns) } label: { Text(turns ? "Depth, corners & 3D" : "Depth & corners") }
        Toggle("Dark app icons", isOn: $darkIcons)
    }
    @ViewBuilder private var interfaceRows: some View {
        Button {
            close()
            // The list can only open once this window is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NotificationCenter.default.post(name: .strataOpenInterface, object: nil) }
        } label: { Text("Choose Interface").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
            .buttonStyle(.strataPlain).accessibilityIdentifier("customize.interface")
        StrataSortPicker()
        // On its own, iOS Home always stays upright.
        if LiveBoardMode.allCases.contains(where: { $0 != .ios && StrataInterfaceSplit.uses($0) }) { StrataRotationPicker() }
    }
    @ViewBuilder private var soundRows: some View {
        Section { StrataSoundSwitches() }
        Group {
            Section {
                StrataPageLink { StrataMusicSettings() } label: { HStack { Text("Game music"); Spacer(minLength: 8); Text(previews ? "On" : "Off").foregroundStyle(.secondary) } }
                Toggle("Navigation sounds", isOn: $sounds)
                if sounds { StrataSoundSettings() }
            }
            Section("Volume") {
                StrataMusicVolume().disabled(!previews).opacity(previews ? 1 : 0.45)
                StrataCueVolume().disabled(!sounds).opacity(sounds ? 1 : 0.45)
            }
        }.disabled(muted).opacity(muted ? 0.45 : 1)
    }
}

/// The rows to those pages, in an interface's own Customize.
struct StrataCustomizeSections: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    var home = false
    let close: () -> Void
    var body: some View {
        ForEach(StrataCustomizePage.allCases.filter { !home || $0.home }) { page in
            StrataPageLink { StrataCustomizePageView(page: page, app: app, artwork: artwork, close: close) } label: { Label(page.title, systemImage: page.symbol) }
                .accessibilityIdentifier("customize." + page.rawValue)
        }
    }
}

/// What can be arranged in the interface on screen, then the same pages as in Settings.
struct StrataCustomizeView<Advanced: View>: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    /// Starts arranging on screen, where the interface supports it.
    var arrange: (() -> Void)?
    var arrangeTitle = "Arrange on screen"
    @ViewBuilder let advanced: () -> Advanced
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Form {
                if let arrange {
                    Section {
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: arrange) } label: {
                            Label(arrangeTitle, systemImage: "hand.draw.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                        }.buttonStyle(.strataPlain).accessibilityIdentifier("customize.arrange")
                    }
                }
                if Advanced.self != EmptyView.self {
                    Section {
                        StrataPageLink {
                            Form { advanced() }.navigationTitle("Sizes & layout").navigationBarTitleDisplayMode(.inline)
                        } label: { Label("Sizes & layout", systemImage: "slider.horizontal.3") }
                    }
                }
                Section { StrataCustomizeSections(app: app, artwork: artwork) { dismiss() } } footer: { Text("Also in Settings") }
            }
            .navigationTitle("Customize").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}

// MARK: Controller menu

/// The Layout menu as a panel, for the controller's Menu button.
struct StrataMenuPanel: View {
    struct Item: Identifiable {
        let title: String
        let symbol: String
        let action: () -> Void
        var id: String { title }
    }
    var title = "Menu"
    let items: [Item]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            List(items) { item in
                Button {
                    dismiss()
                    // The next panel can only open once this one is gone.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item.action)
                } label: { Label(item.title, systemImage: item.symbol).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.strataPlain)
            }
            .navigationTitle(title.ui).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}
