import SwiftUI
import UIKit

/// Keeps each game's on-screen controller. The controller itself runs in the game: LiveContainer/StrataTouchPad.m.
@MainActor enum StrataPads {
    private static var folder: URL? { LCSharedUtils.appGroupPath()?.appendingPathComponent("Library/StrataPads", isDirectory: true) }
    /// This iPhone held upright, with its camera and home bar.
    static var screen: StrataPadLayout.Screen {
        let size = UIScreen.main.bounds.size
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.screen == UIScreen.main }.flatMap { $0.windows }.first { !$0.isHidden && $0.bounds.width > 200 }
        let safe = window?.safeAreaInsets ?? .zero
        // Held on its side, the camera's inset is at the sides.
        let camera = max(safe.top, safe.left, safe.right)
        return .init(width: Double(min(size.width, size.height)), height: Double(max(size.width, size.height)), top: Double(camera), bottom: safe.bottom > 0 ? 34 : 0)
    }
    static func supports(_ app: LCAppModel) -> Bool { !(app.appInfo is StrataPhoneAppInfo) && !(app.appInfo is BuiltInSideStoreAppInfo) && !(app.appInfo is StrataSettingsAppInfo) }
    static let floatingKey = "builtin:floating", commonKey = "builtin:common", sameKey = "StrataPadSame"
    /// What the two controllers of all games show; L3 and R3 are rarely wanted.
    static let commonParts = Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3] + StrataPadLayout.Part.macroButtons)
    static func isShared(_ key: String) -> Bool { key == floatingKey || key == commonKey }
    /// The floating controller and the common one are kept alike.
    static var same: Bool {
        get { LCUtils.appGroupUserDefault.bool(forKey: sameKey) }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: sameKey) }
    }
    static func plain() -> StrataPadLayout {
        var layout = StrataPadLayout.standard(.plain, commonParts, screen)
        layout.on = true
        return layout
    }
    static func load(_ key: String) -> StrataPadLayout? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(StrataPadLayout.fileName(key))) }.flatMap { StrataPadLayout($0) }
    }
    private static func write(_ layout: StrataPadLayout, _ parts: Set<StrataPadLayout.Part>, _ key: String) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? layout.data(defaults: layout.fresh(parts, screen)).write(to: folder.appendingPathComponent(StrataPadLayout.fileName(key)), options: .atomic)
    }
    static func changed(_ key: String) -> Date? {
        folder.flatMap { try? $0.appendingPathComponent(StrataPadLayout.fileName(key)).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    }
    /// Returns the layout as written: its pictures may have new names.
    @discardableResult static func save(_ layout: StrataPadLayout, parts: Set<StrataPadLayout.Part>, for key: String) -> StrataPadLayout {
        var layout = layout
        if isShared(key) {
            layout.follows = false
        } else if layout.follows, let common = load(commonKey), !layout.same(as: common) {
            layout.follows = false
        }
        if !layout.follows { own(&layout, key) }
        write(layout, parts, key)
        if same, isShared(key) {
            let other = key == commonKey ? floatingKey : commonKey
            copy(layout, to: other)
            if other == commonKey { updateFollowers() }
        }
        if key == commonKey { updateFollowers() }
        return layout
    }
    /// Makes one controller of all games the same as the other.
    static func copy(_ layout: StrataPadLayout, to key: String) {
        var next = layout
        next.follows = false; next.on = true
        let old = load(key)
        own(&next, key)
        for name in (old?.pictures.values).map(Array.init) ?? [] where !next.pictures.values.contains(name) { remove(picture: name, of: key) }
        write(next, commonParts, key)
        if key == commonKey { updateFollowers() }
    }
    /// Games that use the common controller get what was changed in it.
    private static func updateFollowers() {
        guard let folder, let common = load(commonKey) else { return }
        let skip = [StrataPadLayout.fileName(commonKey), StrataPadLayout.fileName(floatingKey)]
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "plist" && !skip.contains(file.lastPathComponent) {
            guard let old = (try? Data(contentsOf: file)).flatMap({ StrataPadLayout($0) }), old.follows else { continue }
            var next = common
            next.on = old.on; next.follows = true
            try? next.data(defaults: next).write(to: file, options: .atomic)
        }
    }
    static func detail(_ key: String) -> String {
        guard let layout = load(key), layout.on else { return "Off" }
        if layout.follows { return "Common" }
        if let preset = layout.preset { return preset.title }
        return layout.style != .plain ? layout.style.title : layout.custom ? "Your layout" : "Automatic"
    }
    static func forget(_ key: String) {
        guard let folder else { return }
        for file in files(key) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(file)) }
    }
    /// Its layout and its own button pictures.
    static func files(_ key: String) -> [String] {
        guard let folder else { return [] }
        let layout = load(key)
        let pictures = layout?.pictures.values.filter { isOwn($0, key) }.map { "Pictures/" + $0 } ?? []
        return ((layout == nil ? [] : [StrataPadLayout.fileName(key)]) + pictures).filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
    // MARK: Presets, each a file with its pictures, so that backup takes them along
    static let savedKey = "StrataPadSaved", favoriteKey = "StrataPadDefault"
    private static var presetFolder: URL? { folder?.appendingPathComponent("Presets", isDirectory: true) }
    private static func presetFile(_ name: String) -> URL? { presetFolder?.appendingPathComponent(StrataPadPackage.safeName(name) + "." + StrataPadPackage.fileType) }
    /// Saved ones by name, with those saved before pictures came along.
    static var presets: [String: StrataPadPackage] {
        var all: [String: StrataPadPackage] = [:]
        for (name, value) in LCUtils.appGroupUserDefault.dictionary(forKey: savedKey) ?? [:] {
            if let layout = (value as? Data).flatMap({ StrataPadLayout($0) }) { all[name] = StrataPadPackage(name: name, author: "", layout: layout, pictures: [:]) }
        }
        guard let presetFolder else { return all }
        for file in (try? FileManager.default.contentsOfDirectory(at: presetFolder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == StrataPadPackage.fileType {
            if let package = (try? Data(contentsOf: file)).flatMap({ StrataPadPackage($0) }) { all[file.deletingPathExtension().lastPathComponent] = package }
        }
        return all
    }
    static func package(_ layout: StrataPadLayout, name: String) -> StrataPadPackage {
        var data: [StrataPadLayout.Part: Data] = [:]
        if let folder { for (part, file) in layout.pictures { data[part] = try? Data(contentsOf: folder.appendingPathComponent("Pictures/" + file)) } }
        let author = LCUtils.appGroupUserDefault.string(forKey: "StrataPlayerName") ?? ""
        return StrataPadPackage(name: StrataPadPackage.safeName(name), author: author, layout: layout, pictures: data)
    }
    static func keep(_ package: StrataPadPackage) {
        guard let presetFolder, let file = presetFile(package.name) else { return }
        try? FileManager.default.createDirectory(at: presetFolder, withIntermediateDirectories: true)
        try? package.data().write(to: file, options: .atomic)
        forgetOld(package.name)
    }
    static func remove(preset name: String) {
        if let file = presetFile(name) { try? FileManager.default.removeItem(at: file) }
        forgetOld(name)
        if favorite == name { favorite = nil }
    }
    private static func forgetOld(_ name: String) {
        var old = LCUtils.appGroupUserDefault.dictionary(forKey: savedKey) ?? [:]
        guard old.removeValue(forKey: name) != nil else { return }
        LCUtils.appGroupUserDefault.set(old, forKey: savedKey)
    }
    /// The preset in place of a controller's layout, with its pictures as that controller's own.
    static func use(_ package: StrataPadPackage, in layout: StrataPadLayout, for key: String) -> StrataPadLayout {
        var next = layout
        for name in next.pictures.values { remove(picture: name, of: key) }
        next.pictures = [:]
        next.take(package.layout)
        next.pictures = [:]
        for (part, data) in package.pictures { if let image = UIImage(data: data) { setPicture(image, part, &next, key) } }
        return next
    }
    /// Every game whose controller wasn't set up yet starts with this one.
    static var favorite: String? {
        get { LCUtils.appGroupUserDefault.string(forKey: favoriteKey) }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: favoriteKey) }
    }
    // MARK: The user's own button pictures
    static func pictures(_ layout: StrataPadLayout) -> [StrataPadLayout.Part: UIImage] {
        guard let folder else { return [:] }
        return layout.pictures.compactMapValues { UIImage(contentsOfFile: folder.appendingPathComponent("Pictures/" + $0).path) }
    }
    /// Kept small, with its see-through parts. A new name each time, so an open game never reads half a file.
    @discardableResult static func setPicture(_ image: UIImage?, _ part: StrataPadLayout.Part, _ layout: inout StrataPadLayout, _ key: String) -> UIImage? {
        guard let folder = folder?.appendingPathComponent("Pictures", isDirectory: true) else { return nil }
        var made: UIImage?
        if let image {
            let factor = min(1, 372 / max(1, max(image.size.width, image.size.height) * image.scale))
            let size = CGSize(width: max(1, image.size.width * image.scale * factor), height: max(1, image.size.height * image.scale * factor))
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            let name = String(StrataPadLayout.fileName(key).dropLast(6)) + "-" + part.rawValue + "-" + String(UUID().uuidString.prefix(6)) + ".png"
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let data = small.pngData(), (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
            let old = layout.pictures[part]
            layout.pictures[part] = name; made = small
            // Partners may show the same file.
            if let old, !layout.pictures.values.contains(old) { remove(picture: old, of: key) }
        } else if let old = layout.pictures.removeValue(forKey: part), !layout.pictures.values.contains(old) { remove(picture: old, of: key) }
        layout.custom = true
        return made
    }
    /// A picture for one D-pad arrow; nil takes it away.
    @discardableResult static func setArm(_ image: UIImage?, _ index: Int, _ layout: inout StrataPadLayout, _ key: String) -> Bool {
        var spare = layout
        spare.pictures = [:]
        if image != nil, setPicture(image, .dpad, &spare, key) == nil { return false }
        if let old = layout.arms[index] { remove(picture: old, of: key) }
        layout.arms[index] = image == nil ? nil : spare.pictures[.dpad]
        layout.custom = true
        return true
    }
    static func armPictures(_ layout: StrataPadLayout) -> [UIImage?] {
        (0..<4).map { index in
            guard let folder, let name = layout.arms[index] else { return nil }
            return UIImage(contentsOfFile: folder.appendingPathComponent("Pictures/" + (name as NSString).lastPathComponent).path)
        }
    }
    /// The picture files a layout shows, so that discarding an edit can bring them back.
    static func pictureData(_ layout: StrataPadLayout) -> [String: Data] {
        guard let folder else { return [:] }
        return (Array(layout.pictures.values) + Array(layout.arms.values)).reduce(into: [:]) { $0[$1] = try? Data(contentsOf: folder.appendingPathComponent("Pictures/" + ($1 as NSString).lastPathComponent)) }
    }
    static func restore(_ files: [String: Data]) {
        guard let folder else { return }
        for (name, data) in files {
            let place = folder.appendingPathComponent("Pictures/" + (name as NSString).lastPathComponent)
            if !FileManager.default.fileExists(atPath: place.path) { try? data.write(to: place, options: .atomic) }
        }
    }
    private static func prefix(_ key: String) -> String { String(StrataPadLayout.fileName(key).dropLast(6)) + "-" }
    private static func isOwn(_ name: String, _ key: String) -> Bool { name.hasPrefix(prefix(key)) }
    /// A picture another controller also shows is that one's to delete.
    private static func remove(picture name: String, of key: String) {
        guard let folder, isOwn(name, key) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("Pictures/" + (name as NSString).lastPathComponent))
    }
    /// Gives a controller its own copy of pictures it took from another.
    private static func own(_ layout: inout StrataPadLayout, _ key: String) {
        guard let folder = folder?.appendingPathComponent("Pictures", isDirectory: true) else { return }
        for (part, name) in layout.pictures where !isOwn(name, key) {
            let next = prefix(key) + part.rawValue + "-" + String(UUID().uuidString.prefix(6)) + ".png"
            if (try? FileManager.default.copyItem(at: folder.appendingPathComponent(name), to: folder.appendingPathComponent(next))) != nil { layout.pictures[part] = next }
        }
    }
}

/// One controller's settings. Every controller has this same page and the same editor: a game's own (`app`), the
/// floating one and the common one (`target`).
struct StrataPadView: View {
    var app: LCAppModel? = nil
    let artwork: LiveBoardArtworkStore
    var target: String? = nil
    @State private var pictures: [StrataPadLayout.Part: UIImage] = [:]
    @State private var editing = false
    @State private var resetting = false
    @State private var following = false
    @State private var layout = StrataPadLayout.automatic(Set(StrataPadLayout.Part.allCases))
    @State private var parts: Set<StrataPadLayout.Part>?
    @State private var ready = false
    @State private var unsupported = false
    @State private var isSwitch = false
    /// Held on its side or upright: which one the page shows and changes.
    @State private var wide = true
    @State private var same = StrataPads.same
    @State private var copied = false
    @State private var writing: Task<Void, Never>?
    @Environment(\.scenePhase) private var phase
    private var key: String { app.map(liveBoardAppKey) ?? target ?? StrataPads.commonKey }
    private var title: String { app != nil ? "Controller" : key == StrataPads.floatingKey ? "Floating controller" : "In-game controller" }
    private var note: String {
        if !ready { return "Checking this game…" }
        return unsupported ? "This game doesn’t seem to support controllers" : "Set up for this game automatically"
    }
    var body: some View {
        Form {
            if app != nil {
                Section { StrataNotedToggle(title: "In-game controller", note: note, isOn: change(\.on)).disabled(!ready) }
            }
            if app == nil || layout.on { designer }
            if app != nil {
                if layout.on { Section { StrataPageLink { StrataMacroPage(game: key, layout: $layout, save: save) } label: { titled("Macro buttons", "Record and repeat") } } }
                // The same game's keys for a keyboard, kept here beside its touch controller.
                if #available(iOS 16.0, *) {
                    Section {
                        StrataPageLink { StrataKeyMapView(game: key) } label: { titled("Keys and mouse", StrataKeyboardInput.gameKeys[key] != nil ? "Yours" : StrataKeyboardInput.resolve(key).profile?.title ?? "Same as all games") }
                    } header: { Text("Keyboard & mouse") } footer: { Text("Set by the kind of game. Open it to change the kind or any key.") }
                }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { await look() }
        .onDisappear { if writing != nil { save() } }
        // The controller can also be changed while a game is open.
        .onChange(of: phase) { now in
            if now != .active { if writing != nil { save() } }
            else if ready, let latest = StrataPads.load(key), latest != layout { layout = latest; pictures = StrataPads.pictures(latest) }
        }
        .fullScreenCover(isPresented: $editing) {
            StrataPadEditor(app: app, key: key, artwork: artwork, shown: shown, layout: $layout, pictures: $pictures, save: save, wanted: wide).strataUnturned()
        }
    }
    @ViewBuilder private var designer: some View {
        Section {
            Picker("Held", selection: $wide) {
                Text("Landscape").tag(true)
                Text("Portrait").tag(false)
            }.pickerStyle(.segmented)
            Button { editing = true } label: {
                VStack(spacing: 10) {
                    StrataPadPicture(layout: layout.oriented(wide), pictures: pictures, wide: wide)
                        .strataUnturned().background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .frame(maxHeight: wide ? 220 : 300)
                    Label("Edit & try", systemImage: "hand.draw.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
                }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 12, trailing: 10))
        } footer: {
            Text(app != nil && layout.follows ? "This game uses the shared in-game layout. Change anything here and it gets its own."
                 : "Places and looks are kept separately for landscape and portrait.")
        }
        Section("Style") {
            StrataPadStyles(layout: layout, shown: shown, wide: wide) { style, only in
                layout.apply(style, on: StrataPads.screen, wide: only); save()
            }.listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
        }
        Section {
            StrataPageLink { StrataPadPresetsPage(key: key, layout: layout, artwork: artwork, use: use) } label: { titled("My presets", "Save, share, get") }
            StrataPageLink { looks } label: { titled("Look", layout.look(wide).style.title) }
            StrataPageLink { partList } label: { titled("Each button", "Picture, job, macro") }
            StrataPageLink { feel } label: { titled("Feel", "Sticks, D-pad, turbo") }
        }
        if app == nil { shared }
        Section {
            if app != nil, StrataPads.load(StrataPads.commonKey) != nil, !layout.follows {
                Button("Use the shared in-game layout") { following = true }
                    .confirmationDialog("This replaces this game’s own controller.", isPresented: $following, titleVisibility: .visible) {
                        Button("Replace", role: .destructive) { followCommon() }
                    }
            }
            Button("Reset", role: .destructive) { resetting = true }
                .confirmationDialog("This replaces your arrangement, pictures and macros.", isPresented: $resetting, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) { reset() }
                }
        }
    }
    /// For the floating controller and the common one: make them match, once or always.
    private var shared: some View {
        let other = key == StrataPads.floatingKey ? "in-game controller" : "floating controller"
        return Section {
            Button(copied ? "Copied" : "Copy this to the " + other) {
                StrataPads.copy(layout, to: key == StrataPads.floatingKey ? StrataPads.commonKey : StrataPads.floatingKey)
                copied = true
            }
            Toggle("Keep both the same", isOn: Binding(get: { same }, set: { same = $0; StrataPads.same = $0; if $0 { save() } }))
        } header: { Text("Match the two") } footer: {
            Text(key == StrataPads.floatingKey ? "Used in every game that has no layout of its own."
                 : "Games use this one unless they have their own.")
        }
    }
    private func titled(_ title: String, _ detail: String) -> some View {
        HStack { Text(title); Spacer(minLength: 8); Text(detail).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
    }
    private func use(_ package: StrataPadPackage) {
        layout = StrataPads.use(package, in: layout, for: key)
        pictures = StrataPads.pictures(layout)
        save()
    }
    private func followCommon() {
        guard var common = StrataPads.load(StrataPads.commonKey) else { return }
        for part in Array(layout.pictures.keys) { StrataPads.setPicture(nil, part, &layout, key) }
        common.on = layout.on; common.follows = true; common.custom = true
        layout = common; pictures = StrataPads.pictures(common); save()
    }
    private func reset() {
        for part in Array(layout.pictures.keys) { StrataPads.setPicture(nil, part, &layout, key) }
        var fresh: StrataPadLayout
        if app == nil { fresh = StrataPads.plain() } else { fresh = .automatic(shown); fresh.style = natural }
        fresh.on = layout.on || app == nil
        layout = fresh; pictures = [:]; save()
    }
    private var looks: some View {
        Form {
            Section {
                StrataPadPicture(layout: layout.oriented(wide), pictures: pictures, wide: wide).strataUnturned().frame(maxHeight: 260).frame(maxWidth: .infinity)
            }
            Section(wide ? "Landscape" : "Portrait") { StrataPadLookControls(layout: $layout, wide: wide, save: saveSoon) }
            Section("Both ways") {
                if layout.style != .plain { StrataNotedToggle(title: "Game shows these too", note: "If it follows the controller’s type. Reopen the game", isOn: change(\.tell)) }
                Toggle("Fade while not used", isOn: change(\.fades))
                StrataNotedToggle(title: "Below the game", note: "When the screen or window is tall", isOn: change(\.apart))
            }
        }.navigationTitle("Look").navigationBarTitleDisplayMode(.inline)
    }
    private var feel: some View {
        Form {
            Section("Sticks") {
                StrataNotedToggle(title: "Start under your thumb", note: "Touch near a stick and it comes to you", isOn: change(\.floating))
                HStack(spacing: 12) { Text("Speed"); Slider(value: slide(\.sense), in: 0.5...2) }
                HStack(spacing: 12) { Text("Dead zone"); Slider(value: slide(\.dead), in: 0...0.4) }
            }
            Section {
                StrataPicker("Gyro aim", selection: change(\.gyro), options: [0, 1, 2]) { $0 == 0 ? "Off" : $0 == 1 ? "While L2 is held" : "Always" }
                if layout.gyro != 0 {
                    HStack(spacing: 12) { Text("Speed"); Slider(value: slide(\.gyroSpeed), in: 0.25...3) }
                    Toggle("Flip up and down", isOn: change(\.gyroFlip))
                }
            } header: { Text("Tilt to aim") } footer: { Text("Tilting the iPhone moves the right stick. Reopen the game after changing it.") }
            Section("D-pad") { StrataNotedToggle(title: "Diagonals", note: layout.diagonals ? "Eight ways" : "Up, down, left and right only", isOn: change(\.diagonals)) }
            Section("Buttons") {
                Toggle("Vibrate", isOn: change(\.haptics))
                StrataPicker("Turbo", selection: change(\.turbo), options: [5, 10, 15, 20, 30]) { "\(Int($0)) a second" }
            }
            Section { Button("Standard feel") { layout.floating = false; layout.sense = 1; layout.dead = 0.08; layout.diagonals = true; layout.haptics = true; layout.turbo = 10; layout.gyro = 0; layout.gyroSpeed = 1; layout.gyroFlip = false; save() } }
        }.navigationTitle("Feel").navigationBarTitleDisplayMode(.inline)
    }
    /// Buttons that belong together, shown as one card each.
    private static let cards: [(title: String, parts: [StrataPadLayout.Part])] = [
        ("Sticks", [.leftStick, .rightStick]), ("D-pad", [.dpad]), ("Shoulders and triggers", [.l1, .r1, .l2, .r2]), ("Stick clicks", [.l3, .r3]),
        ("A B X Y", [.y, .x, .b, .a]), ("Menu and Options", [.options, .menu]), ("Macro buttons", StrataPadLayout.Part.macroButtons)]
    private var partList: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(Self.cards, id: \.title) { card in partCard(card.title, card.parts) }
                Text("Tap a button to change it alone. Edit together changes the whole card at once.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(14).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Each button").navigationBarTitleDisplayMode(.inline)
    }
    private func partCard(_ title: String, _ parts: [StrataPadLayout.Part]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if parts.count > 1 {
                    StrataPageLink { StrataPadGroupPage(title: title, parts: parts, layout: $layout, pictures: $pictures, save: save) } label: {
                        Label("Edit together", systemImage: "square.on.square").font(.footnote.weight(.semibold)).foregroundStyle(.blue)
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8, alignment: .top)], spacing: 8) {
                ForEach(parts, id: \.self) { part in partTile(part) }
            }
        }
        .padding(12).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func partTile(_ part: StrataPadLayout.Part) -> some View {
        let shown = layout.shows(part), size = layout.size(part)
        return VStack(spacing: 4) {
            StrataPageLink { StrataPadPartPage(part: part, layout: $layout, pictures: $pictures, key: key, save: save) } label: {
                VStack(spacing: 4) {
                    StrataPadPartView(part: part, layout: layout.oriented(wide), scale: 44 / max(size.width, size.height), picture: pictures[part])
                        .frame(width: 52, height: 48).background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(StrataPadLayout.name(part, layout.style)).font(.caption).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
                    if let job = layout.job(part) { Text(job).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }.frame(maxWidth: .infinity).contentShape(Rectangle()).opacity(shown ? 1 : 0.45)
            }
            Button { layout.show(part, !shown); save() } label: {
                Image(systemName: shown ? "eye.fill" : "eye.slash").font(.footnote).foregroundStyle(shown ? Color.blue : Color.secondary).frame(maxWidth: .infinity, minHeight: 24).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityLabel((shown ? "Hide " : "Show ") + StrataPadLayout.name(part, layout.style))
        }
    }
    /// NX2Apple's games are Switch games, with A at the right.
    private var natural: StrataPadLayout.Style { isSwitch ? .nintendo : .plain }
    private var shown: Set<StrataPadLayout.Part> { app == nil ? StrataPads.commonParts : parts ?? Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3] + StrataPadLayout.Part.macroButtons) }
    private func change<Value>(_ path: WritableKeyPath<StrataPadLayout, Value>) -> Binding<Value> {
        Binding(get: { layout[keyPath: path] }, set: { layout[keyPath: path] = $0; save() })
    }
    /// A slider moves many times a second; its last place is written.
    private func slide(_ path: WritableKeyPath<StrataPadLayout, Double>) -> Binding<Double> {
        Binding(get: { layout[keyPath: path] }, set: { layout[keyPath: path] = $0; saveSoon() })
    }
    private func saveSoon() {
        writing?.cancel()
        writing = Task { try? await Task.sleep(nanoseconds: 300_000_000); if !Task.isCancelled { save() } }
    }
    private func save() {
        writing?.cancel(); writing = nil
        guard ready else { return }
        layout = StrataPads.save(layout, parts: shown, for: key)
    }
    private func look() async {
        guard !ready else { return }
        let saved = StrataPads.load(key)
        if let saved { layout = saved }
        guard let app else {
            if saved == nil { layout = StrataPads.plain() }
            pictures = StrataPads.pictures(layout)
            ready = true
            return
        }
        if let path = app.appInfo.bundlePath() {
            let bundle = URL(fileURLWithPath: path, isDirectory: true)
            let found = await Task.detached(priority: .userInitiated) { () -> (Set<StrataPadLayout.Part>?, Bool) in
                let names = StrataMethodNames.inside(bundle)
                return (StrataPadLayout.detect(names), StrataPadLayout.isNX2Apple(names))
            }.value
            parts = found.0; isSwitch = found.1
        }
        unsupported = parts == nil
        // Moved buttons stay as they are; only an untouched layout follows the game.
        if saved == nil || (!layout.custom && !layout.follows) { layout.arrange(shown) }
        if saved == nil {
            layout.style = natural
            // A new one starts with the favorite preset, else with the common controller.
            if let mine = StrataPads.favorite.flatMap({ StrataPads.presets[$0] }) {
                layout = StrataPads.use(mine, in: layout, for: key)
            } else if var common = StrataPads.load(StrataPads.commonKey) {
                common.on = false; common.follows = true; common.custom = true
                layout = common
            }
        }
        pictures = StrataPads.pictures(layout)
        ready = true
        if saved != nil { save() }
    }
}

/// PlayStation, Xbox and Switch. Each asks first, since it moves every button.
struct StrataPadStyles: View {
    let layout: StrataPadLayout
    let shown: Set<StrataPadLayout.Part>
    let wide: Bool
    /// `only` nil: both ways of holding it.
    let apply: (StrataPadLayout.Style, Bool?) -> Void
    @State private var asked: StrataPadLayout.Style?
    var body: some View {
        HStack(spacing: 10) {
            ForEach([StrataPadLayout.Style.playstation, .xbox, .nintendo], id: \.self) { style in one(style) }
        }
        .confirmationDialog("This replaces your own arrangement.", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), titleVisibility: .visible) {
            if let style = asked {
                Button("Replace both ways", role: .destructive) { apply(style, nil) }
                Button(wide ? "Replace landscape only" : "Replace portrait only", role: .destructive) { apply(style, wide) }
            }
        }
    }
    private func one(_ style: StrataPadLayout.Style) -> some View {
        var sample = StrataPadLayout.standard(style, shown, StrataPads.screen); sample.opacity = 1; sample.colors = layout.colors
        let on = layout.look(wide).preset == style, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { asked = style } label: {
            VStack(spacing: 6) {
                StrataPadPicture(layout: sample, pictures: [:]).strataUnturned().background(Color(white: 0.1), in: shape).overlay(shape.strokeBorder(on ? Color.blue : .white.opacity(0.12), lineWidth: on ? 2 : 1))
                Text(style == .nintendo ? "Switch" : style.title).font(.caption.weight(on ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel((style.title + " layout").ui)
    }
}

/// Opacity, button signs, colour and D-pad shape of one way of holding it.
struct StrataPadLookControls: View {
    @Binding var layout: StrataPadLayout
    let wide: Bool
    let save: () -> Void
    var body: some View {
        HStack(spacing: 12) { Text("Opacity"); Slider(value: value(\.opacity), in: 0.15...1) }
        StrataPicker("Buttons", selection: value(\.style), options: StrataPadLayout.Style.allCases) { $0.title }
        if layout.look(wide).style != .nintendo { Toggle("Coloured", isOn: value(\.colors)) }
        StrataPicker("D-pad", selection: value(\.cross), options: StrataPadLayout.Cross.allCases) { $0.title }
    }
    private func value<Value>(_ path: WritableKeyPath<StrataPadLayout.Look, Value>) -> Binding<Value> {
        Binding(get: { layout.look(wide)[keyPath: path] }, set: { next in layout.editLook(wide: wide) { $0[keyPath: path] = next }; save() })
    }
}
