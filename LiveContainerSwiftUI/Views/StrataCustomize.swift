import SwiftUI

// MARK: Home name

/// A name that appears now and then in the background, with a finish and an animation.
struct StrataHomeName: Codable, Equatable {
    enum Font: String, Codable, CaseIterable { case modern, rounded, serif, mono }
    enum Finish: String, Codable, CaseIterable { case match, white, gold, chrome, neon, sunset, ice
        var title: String { self == .match ? "Match background" : rawValue.capitalized }
    }
    enum Motion: String, Codable, CaseIterable { case none, shimmer, glow, wave }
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
        var detail: String {
            switch self {
            case .rarely: return "One at a time, now and then"
            case .sometimes: return "Up to 3 at once"
            case .often: return "Up to 5 at once"
            case .always: return "Up to 7 at once"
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
    var frequency: Frequency = .sometimes
    var font: Font = .modern
    var finish: Finish = .match
    var motion: Motion = .shimmer
    static let key = "StrataHomeName"
    static func decode(_ text: String) -> StrataHomeName { (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? .init() }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    func colors(_ tint: [Color]?) -> [Color] {
        switch finish {
        case .match: return tint ?? [.white, .white.opacity(0.8)]
        case .white: return [.white, .white.opacity(0.85)]
        case .gold: return [Color(red: 1, green: 0.93, blue: 0.70), Color(red: 0.93, green: 0.70, blue: 0.32), Color(red: 0.74, green: 0.50, blue: 0.18)]
        case .chrome: return [.white, Color(white: 0.62), Color(white: 0.92), Color(white: 0.5)]
        case .neon: return [Color(red: 0.45, green: 1, blue: 0.95), Color(red: 0.35, green: 0.65, blue: 1)]
        case .sunset: return [Color(red: 1, green: 0.82, blue: 0.45), Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.75, green: 0.35, blue: 0.95)]
        case .ice: return [Color(red: 0.88, green: 0.97, blue: 1), Color(red: 0.55, green: 0.80, blue: 1)]
        }
    }
    /// Letters, so each can move on its own. Scripts with joined letters stay whole.
    var pieces: [String] {
        let joined = text.unicodeScalars.contains { (0x0590...0x10FF).contains($0.value) }
        return joined ? [text] : text.map(String.init)
    }
    func width(_ size: CGFloat) -> CGFloat {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        let design: UIFontDescriptor.SystemDesign = font == .serif ? .serif : font == .mono ? .monospaced : font == .rounded ? .rounded : .default
        let measured = base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
        return pieces.reduce(0) { $0 + ($1 as NSString).size(withAttributes: [.font: measured]).width }
    }
    func uiFont(_ size: CGFloat) -> SwiftUI.Font {
        switch font {
        case .modern: return .system(size: size, weight: .semibold)
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .serif: return .system(size: size, weight: .semibold, design: .serif)
        case .mono: return .system(size: size, weight: .semibold, design: .monospaced)
        }
    }
}
extension StrataHomeName {
    /// Names saved by earlier versions have no frequency.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        frequency = (try? values.decode(Frequency.self, forKey: .frequency)) ?? .sometimes
        font = (try? values.decode(Font.self, forKey: .font)) ?? .modern
        finish = (try? values.decode(Finish.self, forKey: .finish)) ?? .match
        motion = (try? values.decode(Motion.self, forKey: .motion)) ?? .shimmer
    }
}
/// How often the name appears; also shown directly in Customize.
struct StrataNameFrequencyPicker: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    var body: some View {
        let name = StrataHomeName.decode(saved)
        if !name.text.isEmpty {
            StrataPicker("How often it appears", selection: Binding(get: { name.frequency }, set: { var next = name; next.frequency = $0; saved = next.encoded }),
                         options: StrataHomeName.Frequency.allCases) { $0.title }
            Text(name.frequency.detail + ", where there is free space.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct StrataHomeNameEditor: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    private var name: StrataHomeName { StrataHomeName.decode(saved) }
    private var previewLook: StrataLook { var look = StrataLooks.shared.common; if look.style == .artwork || look.style == .smart { look.style = .flow }; return look }
    private func binding<Value>(_ path: WritableKeyPath<StrataHomeName, Value>) -> Binding<Value> {
        Binding(get: { name[keyPath: path] }, set: { value in var next = name; next[keyPath: path] = value; saved = next.encoded })
    }
    var body: some View {
        Form {
            Section {
                ZStack {
                    StrataBackdropView(look: previewLook, colors: previewLook.palette.colors)
                    if name.text.isEmpty { Text("Your name appears here").foregroundStyle(.white.opacity(0.7)) }
                    else { StrataAmbientName(name: name, tint: StrataLooks.tint(previewLook.palette.colors), avoidsControls: false) }
                }.frame(height: 190).clipped().listRowInsets(EdgeInsets())
                TextField("e.g. Alex’s Arcade", text: Binding(get: { name.text }, set: { var next = name; next.text = String($0.prefix(32)); saved = next.encoded }))
                    .submitLabel(.done)
            } footer: { Text("It appears in several sizes, angles and directions across the background, away from the games and buttons. Leave it empty to show no name.") }
            Section { StrataNameFrequencyPicker() }
            Section("Style") {
                StrataPicker("Font", selection: binding(\.font), options: StrataHomeName.Font.allCases) { $0.rawValue.capitalized }
                StrataPicker("Finish", selection: binding(\.finish), options: StrataHomeName.Finish.allCases) { $0.title }
                StrataPicker("Animation", selection: binding(\.motion), options: StrataHomeName.Motion.allCases) { $0.rawValue.capitalized }
            }
        }.navigationTitle("Home name").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Background effect

/// Edits the common background, or one game's own when `app` is given.
struct StrataLookEditor: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @AppStorage(StrataArtworkTransition.key, store: LCUtils.appGroupUserDefault) private var transition = StrataArtworkTransition.fade
    private var key: String? { app.map(liveBoardAppKey) }
    private var look: StrataLook { looks.look(for: key) }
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
                        ForEach(StrataLook.Style.choices) { style in styleTile(style) }
                    }.padding(.vertical, 6)
                    if look.style == .smart { Text("Strata looks at each game’s background, or its icon, and picks the effect, colours and strength that suit it.").font(.footnote).foregroundStyle(.secondary) }
                }
                if look.style != .artwork, look.style != .smart {
                    Section("Colours") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 10)], spacing: 12) {
                            ForEach(StrataLook.Palette.allCases) { palette in swatch(palette) }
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
                if look.style != .artwork, look.style != .smart {
                    Section { Slider(value: Binding(get: { look.artwork }, set: { value in change { $0.artwork = value } }), in: 0...1) } header: { Text("Game artwork showing through") } footer: { Text("For games with their own background picture. A video background always plays on its own, unless you give that game its own effect.") }
                }
            }
            if app == nil {
                Section("When you change game, the picture") {
                    Picker("Transition", selection: $transition) { ForEach(StrataArtworkTransition.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                        .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle(app == nil ? "Background" : "Background effect").navigationBarTitleDisplayMode(.inline)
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
}
struct StrataInterfaceSplitSettings: View {
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    @AppStorage(StrataInterfaceSplit.portraitKey, store: LCUtils.appGroupUserDefault) private var portrait = ""
    @AppStorage(StrataInterfaceSplit.landscapeKey, store: LCUtils.appGroupUserDefault) private var landscape = ""
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    private let all = LiveBoardMode.allCases.map(\.rawValue)
    private func title(_ id: String) -> String { LiveBoardMode(rawValue: id)?.title ?? "Cinematic" }
    var body: some View {
        Toggle("Different in portrait and landscape", isOn: Binding(get: { split }, set: { on in
            if on {
                if portrait.isEmpty { portrait = mode }
                if landscape.isEmpty { landscape = mode == "ios" ? "cinematic" : mode }
                // Both can only appear if Strata is allowed to rotate.
                rotation = .automatic
            }
            split = on
        })).accessibilityIdentifier("interface.split")
        if split {
            StrataPicker("Portrait", selection: $portrait, options: all, name: title)
            // iOS Home is laid out for portrait only.
            StrataPicker("Landscape", selection: $landscape, options: all.filter { $0 != "ios" }, name: title)
            if rotation != .automatic { Text("Screen rotation is set to \(rotation.title), so only that interface appears.").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

// MARK: Customize panel

/// Look, interface and sound: the same choices in every interface's Customize window.
struct StrataCustomizeSections: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    let close: () -> Void
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var icons = StrataIcons.shared
    private var smart: Binding<Bool> {
        Binding(get: { looks.common.style == .smart }, set: { on in
            var next = looks.common
            next.style = on ? .smart : .artwork
            looks.set(next, for: nil)
        })
    }
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var previews = true
    var body: some View {
        Section("Look") {
            Toggle(isOn: smart) { Label("Smart background", systemImage: "sparkles") }.accessibilityIdentifier("customize.smart")
            Text("Picks the effect and colours for each game from its background.").font(.footnote).foregroundStyle(.secondary)
            StrataPageLink { StrataLookEditor(app: nil, artwork: artwork) } label: { Label("Background for all games", systemImage: "drop.fill") }
            if let app {
                StrataPageLink { StrataLookEditor(app: app, artwork: artwork) } label: { Label("Only for \(LiveBoardAppCustomization.shared.name(app))", systemImage: "gamecontroller.fill").lineLimit(1) }
            }
            StrataPageLink { StrataHomeNameEditor() } label: { Label("Name in the background", systemImage: "textformat") }
            StrataNameFrequencyPicker()
        }
        Section("Icons") {
            StrataPicker("Icon style", selection: $icons.style.preset, options: StrataIconStyle.Preset.allCases) { $0.title }
            StrataPageLink { StrataIconEditor(app: app) } label: { Label("Depth, corners & 3D", systemImage: "cube.fill") }
        }
        Section("Interface") {
            Button {
                close()
                // The list can only open once this window is gone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NotificationCenter.default.post(name: .strataOpenInterface, object: nil) }
            } label: { Label("Choose Interface", systemImage: "square.grid.3x3.fill").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                .buttonStyle(.strataPlain).accessibilityIdentifier("customize.interface")
            StrataInterfaceSplitSettings()
            StrataRotationPicker()
        }
        Section {
            StrataSoundModeToggle()
            Toggle("Navigation sounds", isOn: $sounds)
            Toggle("Game previews", isOn: $previews)
            if sounds { StrataSoundSettings() }
        } header: { Text("Sound") } footer: { Text("Strata’s own sounds, at the media volume. Your games’ sound isn’t affected.") }
    }
}

/// The one place to change how Strata looks and sounds.
struct StrataCustomizeView<Advanced: View>: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    /// Starts arranging on screen, where the interface supports it.
    var arrange: (() -> Void)?
    @ViewBuilder let advanced: () -> Advanced
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Form {
                if let arrange {
                    Section {
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: arrange) } label: {
                            Label("Arrange on screen", systemImage: "hand.draw.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                        }.buttonStyle(.strataPlain).accessibilityIdentifier("customize.arrange")
                    } footer: { Text("Drag things where you want them and pinch to resize. Portrait and landscape are saved separately.") }
                }
                StrataCustomizeSections(app: app, artwork: artwork) { dismiss() }
                if Advanced.self != EmptyView.self {
                    Section {
                        StrataPageLink {
                            Form { advanced() }.navigationTitle("Sizes & layout").navigationBarTitleDisplayMode(.inline)
                        } label: { Label("Sizes & layout", systemImage: "slider.horizontal.3") }
                    }
                }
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
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}
