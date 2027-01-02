import SwiftUI
import CoreText

// MARK: Home name

/// The user's own name as a small piece of art behind the launcher, in one of five finished designs.
struct StrataHomeName: Codable, Equatable {
    enum Design: String, Codable, CaseIterable {
        case signature, horizon, gallery, monogram, aura
        var title: String { rawValue.capitalized }
        var note: String {
            switch self {
            case .signature: return "Handwritten, with one flowing line, like an artist signing a work."
            case .horizon: return "Thin, wide capitals resting on a fading line."
            case .gallery: return "A quiet exhibition label with the year."
            case .monogram: return "Your initial, large and faint, with your name across it."
            case .aura: return "Soft lettering inside a slowly breathing glow."
            }
        }
    }
    enum Place: String, Codable, CaseIterable {
        case topLeft, top, middle, bottom, bottomRight
        var title: String {
            switch self {
            case .topLeft: return "Top left"
            case .bottomRight: return "Bottom right"
            default: return rawValue.capitalized
            }
        }
        /// Where its middle goes, as shares of the screen.
        var spot: (x: Double, y: Double) {
            switch self {
            case .topLeft: return (0.28, 0.2)
            case .top: return (0.5, 0.2)
            case .middle: return (0.5, 0.5)
            case .bottom: return (0.5, 0.78)
            case .bottomRight: return (0.72, 0.8)
            }
        }
    }
    enum Finish: String, Codable, CaseIterable { case match, white, black, gold, chrome, neon, sunset, ice
        var title: String { self == .match ? "Match background" : rawValue.capitalized }
    }
    var text = ""
    var design: Design = .signature
    var place: Place = .bottom
    var finish: Finish = .white
    /// 1 is the usual size and strength.
    var size: Double = 1
    var strength: Double = 1
    /// Gentle movement; off, it is a still picture.
    var moves = true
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
}
extension StrataHomeName {
    /// Anything an earlier version didn't save keeps its usual value.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func read<Value: Decodable>(_ key: CodingKeys, _ usual: Value) -> Value { (try? values.decode(Value.self, forKey: key)) ?? usual }
        text = read(.text, text); design = read(.design, design); place = read(.place, place); finish = read(.finish, finish)
        size = min(1.8, max(0.6, read(.size, size))); strength = min(1.4, max(0.3, read(.strength, strength))); moves = read(.moves, moves)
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
                preview.frame(height: 220).clipped().listRowInsets(EdgeInsets())
                TextField("Your name, e.g. Alex’s Arcade", text: typed).submitLabel(.done)
            }
            if !name.text.isEmpty {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                        ForEach(StrataHomeName.Design.allCases, id: \.self) { design in tile(design) }
                    }.padding(.vertical, 6)
                } header: { Text("Design") } footer: { Text(name.design.note) }
                Section {
                    StrataPicker("Place", selection: binding(\.place), options: StrataHomeName.Place.allCases) { $0.title }
                    StrataPicker("Colour", selection: binding(\.finish), options: StrataHomeName.Finish.allCases) { $0.title }
                    slider("Size", \.size, 0.6...1.8)
                    slider("Strength", \.strength, 0.3...1.4)
                    Toggle("Gentle movement", isOn: binding(\.moves))
                }
                Section { Button("Remove name", role: .destructive) { saved = "" } }
            }
        }.navigationTitle("Home name").navigationBarTitleDisplayMode(.inline)
    }
    private func tile(_ design: StrataHomeName.Design) -> some View {
        var sample = name; sample.design = design; sample.size = 1; sample.strength = 1.2
        let chosen = name.design == design, shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { binding(\.design).wrappedValue = design } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.09, green: 0.12, blue: 0.22), Color(red: 0.24, green: 0.2, blue: 0.34)], startPoint: .top, endPoint: .bottom)
                    StrataNameArt(name: sample, text: sample.text, tint: nil, moving: false).strataUnturned().padding(8)
                }
                .frame(height: 92).clipShape(shape).overlay(shape.strokeBorder(chosen ? Color.blue : .clear, lineWidth: 3))
                Text(design.title).font(.caption.weight(chosen ? .semibold : .regular)).foregroundStyle(chosen ? Color.primary : Color.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel(design.title.ui).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private func slider(_ title: String, _ path: WritableKeyPath<StrataHomeName, Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 14) { Text(title).frame(width: 74, alignment: .leading); Slider(value: binding(path), in: range).accessibilityLabel(title.ui) }
    }
    private var picture: UIImage? {
        let style = StrataLooks.shared.common.style
        return style == .artwork || style == .smart ? StrataLastSelection.key.flatMap { artwork.backdrop(for: $0) } : nil
    }
    /// Over the picture of the game last selected, so it looks as it will in the launcher.
    @ViewBuilder private var preview: some View {
        ZStack {
            if let picture { Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped() }
            else { StrataBackdropView(look: previewLook, colors: previewLook.palette.colors) }
            if name.text.isEmpty { Text("Your name appears here").foregroundStyle(.white.opacity(0.7)) }
            else { StrataNameScene(name: name, tint: StrataLooks.tint(previewLook.palette.colors)).strataUnturned() }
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
    var sizes: (() -> AnyView)? = nil
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var previews = true
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var muted = false
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkIcons = false
    @ObservedObject private var icons = StrataIcons.shared
    var body: some View {
        switch page {
        case .interface: form {
            Section {
                interfaceRows
                if let sizes { StrataPageLink { sizes() } label: { Text("Sizes & layout") } }
            }
            StrataOwnSection(apps: DataManager.shared.model.apps)
        }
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
    /// The sizes of the interface on screen, shown inside its Interface page.
    var sizes: (() -> AnyView)? = nil
    let close: () -> Void
    var body: some View {
        ForEach(StrataCustomizePage.allCases.filter { !home || $0.home }) { page in
            StrataPageLink { StrataCustomizePageView(page: page, app: app, artwork: artwork, close: close, sizes: sizes) } label: { Label(page.title, systemImage: page.symbol) }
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
                Section { StrataCustomizeSections(app: app, artwork: artwork, sizes: Advanced.self == EmptyView.self ? nil : { AnyView(Form { advanced() }.navigationTitle("Sizes & layout").navigationBarTitleDisplayMode(.inline)) }) { dismiss() } } footer: { Text("Also in Settings") }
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
