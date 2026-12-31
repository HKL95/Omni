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
    static func load(_ key: String) -> StrataPadLayout? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(StrataPadLayout.fileName(key))) }.flatMap { StrataPadLayout($0) }
    }
    static func save(_ layout: StrataPadLayout, parts: Set<StrataPadLayout.Part>, for key: String) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? layout.data(defaults: layout.fresh(parts, screen)).write(to: folder.appendingPathComponent(StrataPadLayout.fileName(key)), options: .atomic)
    }
    static func detail(_ key: String) -> String {
        guard let layout = load(key), layout.on else { return "Off" }
        if let preset = layout.preset { return preset.title }
        return layout.style != .plain ? layout.style.title : layout.custom ? "Your layout" : "Automatic"
    }
    static func forget(_ key: String) {
        guard let folder else { return }
        for file in files(key) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(file)) }
    }
    /// Its layout and its button pictures.
    static func files(_ key: String) -> [String] {
        guard let folder else { return [] }
        let layout = load(key)
        return (layout == nil ? [] : [StrataPadLayout.fileName(key)]) + (layout?.pictures.values.map { "Pictures/" + $0 } ?? []).filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
    // MARK: Layouts kept for other games
    static let savedKey = "StrataPadSaved", favoriteKey = "StrataPadDefault"
    static var saved: [String: StrataPadLayout] {
        (LCUtils.appGroupUserDefault.dictionary(forKey: savedKey) ?? [:]).compactMapValues { ($0 as? Data).flatMap { StrataPadLayout($0) } }
    }
    static func keep(_ layout: StrataPadLayout?, as name: String) {
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: savedKey) ?? [:]
        // A game's own pictures stay with it.
        var plain = layout; plain?.pictures = [:]
        all[name] = plain.flatMap { try? $0.data(defaults: $0) }
        LCUtils.appGroupUserDefault.set(all, forKey: savedKey)
        if layout == nil, favorite == name { favorite = nil }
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
            if let old = layout.pictures[part] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
            layout.pictures[part] = name; made = small
        } else if let old = layout.pictures.removeValue(forKey: part) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
        layout.custom = true
        return made
    }
}

/// One game's on-screen controller, in Game Design.
struct StrataPadView: View {
    let app: LCAppModel
    let artwork: LiveBoardArtworkStore
    @State private var pictures: [StrataPadLayout.Part: UIImage] = [:]
    @State private var editing = false
    @State private var resetting = false
    @State private var layout = StrataPadLayout.automatic(Set(StrataPadLayout.Part.allCases))
    @State private var parts: Set<StrataPadLayout.Part>?
    @State private var ready = false
    @State private var unsupported = false
    @State private var isSwitch = false
    /// Before another layout was chosen.
    @State private var before: StrataPadLayout?
    @State private var writing: Task<Void, Never>?
    @State private var saved = StrataPads.saved
    @Environment(\.scenePhase) private var phase
    private var key: String { liveBoardAppKey(app) }
    private var note: String {
        if !ready { return "Checking this game…" }
        return unsupported ? "This game doesn’t seem to support controllers" : "Set up for this game automatically"
    }
    var body: some View {
        Form {
            Section { StrataNotedToggle(title: "On-screen controller", note: note, isOn: change(\.on)).disabled(!ready) }
            if layout.on {
                Section {
                    Button { editing = true } label: {
                        VStack(spacing: 10) {
                            StrataPadPair(layout: layout, pictures: pictures).strataUnturned()
                            Label("Arrange & try", systemImage: "hand.draw.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.strataPlain).listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 12, trailing: 10))
                }
                Section("Layout") {
                    HStack(spacing: 10) { ForEach([StrataPadLayout.Style.playstation, .xbox, .nintendo], id: \.self) { style in standard(style) } }
                        .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                    StrataPageLink { StrataPadSavedPage(key: key, layout: layout, saved: $saved, use: use) } label: { titled("My layouts", saved.isEmpty ? "Save or copy" : "\(saved.count)") }
                    if let old = before { Button("Undo") { layout = old; pictures = StrataPads.pictures(old); before = nil; save() } }
                }
                Section {
                    StrataPageLink { looks } label: { titled("Look", layout.style.title) }
                    StrataPageLink { feel } label: { titled("Feel", "Sticks, D-pad, turbo") }
                    StrataPageLink { partList } label: { titled("Each button", "Icon, job, on or off") }
                }
                Section {
                    Button(resetting ? "Tap again to reset everything" : "Reset", role: .destructive) {
                        guard resetting else { resetting = true; return }
                        for part in Array(layout.pictures.keys) { StrataPads.setPicture(nil, part, &layout, key) }
                        var fresh = StrataPadLayout.automatic(shown); fresh.on = true; fresh.style = natural
                        layout = fresh; before = nil; pictures = [:]; resetting = false; save()
                    }
                }
            }
            // The same game's keys for a keyboard, kept here beside its touch controller.
            if #available(iOS 16.0, *) {
                Section {
                    StrataPageLink { StrataKeyMapView(game: key) } label: { titled("Keyboard keys", StrataKeyboardInput.gameKeys[key] == nil ? "Same as all games" : "This game’s own") }
                } header: { Text("Keyboard & mouse") } footer: {
                    if layout.on { Text("In this game the floating controller uses the layout above.") }
                }
            }
        }
        .navigationTitle("Controller").navigationBarTitleDisplayMode(.inline)
        .task { await look() }
        .onDisappear { if writing != nil { save() } }
        // The controller can also be changed inside the game.
        .onChange(of: phase) { now in
            if now != .active { if writing != nil { save() } }
            else if ready, let latest = StrataPads.load(key), latest != layout { layout = latest; pictures = StrataPads.pictures(latest) }
        }
        .fullScreenCover(isPresented: $editing) { StrataPadEditor(app: app, artwork: artwork, shown: shown, layout: $layout, pictures: $pictures, save: save).strataUnturned() }
    }
    private func titled(_ title: String, _ detail: String) -> some View {
        HStack { Text(title); Spacer(minLength: 8); Text(detail).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
    }
    private func use(_ other: StrataPadLayout) {
        if before == nil { before = layout }
        layout.take(other); save()
    }
    private var looks: some View {
        Form {
            Section { StrataPadPair(layout: layout, pictures: pictures).strataUnturned().listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)) }
            Section {
                StrataPicker("Buttons", selection: change(\.style), options: StrataPadLayout.Style.allCases) { $0.title }
                if layout.style != .nintendo { Toggle("Coloured", isOn: change(\.colors)) }
                if layout.style != .plain { StrataNotedToggle(title: "Game shows these too", note: "If it follows the controller’s type. Reopen the game", isOn: change(\.tell)) }
                StrataPicker("D-pad", selection: change(\.cross), options: StrataPadLayout.Cross.allCases) { $0.title }
            }
            Section {
                HStack(spacing: 12) { Text("Opacity"); Slider(value: slide(\.opacity), in: 0.15...1) }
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
            Section("D-pad") { StrataNotedToggle(title: "Diagonals", note: layout.diagonals ? "Eight ways" : "Up, down, left and right only", isOn: change(\.diagonals)) }
            Section("Buttons") {
                Toggle("Vibrate", isOn: change(\.haptics))
                StrataPicker("Turbo", selection: change(\.turbo), options: [5, 10, 15, 20, 30]) { "\(Int($0)) a second" }
            }
            Section { Button("Standard feel") { layout.floating = false; layout.sense = 1; layout.dead = 0.08; layout.diagonals = true; layout.haptics = true; layout.turbo = 10; save() } }
        }.navigationTitle("Feel").navigationBarTitleDisplayMode(.inline)
    }
    /// Fitted to this iPhone's shape and camera.
    private func standard(_ style: StrataPadLayout.Style) -> some View {
        var sample = StrataPadLayout.standard(style, shown, StrataPads.screen); sample.opacity = 1; sample.colors = layout.colors
        let on = layout.preset == style, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            if before == nil { before = layout }
            layout.apply(style, on: StrataPads.screen); save()
        } label: {
            VStack(spacing: 6) {
                StrataPadPicture(layout: sample, pictures: [:]).strataUnturned().background(Color(white: 0.1), in: shape).overlay(shape.strokeBorder(on ? Color.blue : .white.opacity(0.12), lineWidth: on ? 2 : 1))
                Text(style == .nintendo ? "Switch" : style.title).font(.caption.weight(on ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel((style.title + " layout").ui)
    }
    private var partList: some View {
        Form {
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                HStack(spacing: 12) {
                    StrataPageLink { StrataPadPartPage(part: part, layout: $layout, pictures: $pictures, key: key, save: save) } label: {
                        HStack(spacing: 12) {
                            StrataPadPartView(part: part, layout: layout, scale: 32 / max(part.size.width, part.size.height), picture: pictures[part]).frame(width: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(StrataPadLayout.name(part, layout.style))
                                if let job = layout.job(part) { Text(job).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    Toggle("Show", isOn: Binding(get: { layout.shows(part) }, set: { layout.show(part, $0); save() })).labelsHidden()
                }
            }
        }.navigationTitle("Each button").navigationBarTitleDisplayMode(.inline)
    }
    /// NX2Apple's games are Switch games, with A at the right.
    private var natural: StrataPadLayout.Style { isSwitch ? .nintendo : .plain }
    private var shown: Set<StrataPadLayout.Part> { parts ?? Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3]) }
    private func change<Value>(_ path: WritableKeyPath<StrataPadLayout, Value>) -> Binding<Value> {
        Binding(get: { layout[keyPath: path] }, set: { layout[keyPath: path] = $0; save() })
    }
    /// A slider moves many times a second; its last place is written.
    private func slide(_ path: WritableKeyPath<StrataPadLayout, Double>) -> Binding<Double> {
        Binding(get: { layout[keyPath: path] }, set: { value in
            layout[keyPath: path] = value
            writing?.cancel()
            writing = Task { try? await Task.sleep(nanoseconds: 300_000_000); if !Task.isCancelled { save() } }
        })
    }
    private func save() {
        writing?.cancel(); writing = nil
        if ready { StrataPads.save(layout, parts: shown, for: key) }
    }
    private func look() async {
        guard !ready else { return }
        let saved = StrataPads.load(key)
        if let saved { layout = saved }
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
        if saved == nil || !layout.custom { layout.arrange(shown) }
        if saved == nil {
            layout.style = natural
            if let mine = StrataPads.favorite.flatMap({ StrataPads.saved[$0] }) { layout.take(mine) }
        }
        pictures = StrataPads.pictures(layout)
        ready = true
        if saved != nil { save() }
    }
}

/// Layouts to use again: saved ones, and those of other games.
struct StrataPadSavedPage: View {
    let key: String
    let layout: StrataPadLayout
    @Binding var saved: [String: StrataPadLayout]
    let use: (StrataPadLayout) -> Void
    @State private var name = ""
    @State private var favorite = StrataPads.favorite
    @State private var used = ""
    @State private var removing = ""
    private struct Other: Identifiable { let id: String; let name: String; let layout: StrataPadLayout }
    @State private var others: [Other] = []
    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        Form {
            Section("Save this game’s layout") {
                TextField("Name, such as Racing", text: $name).submitLabel(.done)
                Button(saved[title] == nil ? "Save" : "Replace “\(title)”") { StrataPads.keep(layout, as: title); name = ""; saved = StrataPads.saved }.disabled(title.isEmpty)
            }
            if !saved.isEmpty {
                Section {
                    ForEach(saved.keys.sorted(), id: \.self) { item in if let one = saved[item] { own(item, one) } }
                } header: { Text("Saved") } footer: { Text("★ New games start with this one.") }
            }
            if !others.isEmpty {
                Section("From another game") {
                    ForEach(others) { item in row(item.name, item.layout) }
                }
            }
        }
        .navigationTitle("My layouts").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            others = DataManager.shared.model.apps.compactMap { (app: LCAppModel) -> Other? in
                let other = liveBoardAppKey(app)
                guard other != key, let found = StrataPads.load(other), found.on else { return nil }
                return Other(id: other, name: app.appInfo.displayName(), layout: found)
            }
        }
    }
    private func own(_ item: String, _ one: StrataPadLayout) -> some View {
        HStack(spacing: 14) {
            row(item, one)
            icon(favorite == item ? "star.fill" : "star", "Start new games with this", tint: .yellow) { favorite = favorite == item ? nil : item; StrataPads.favorite = favorite }
            icon(removing == item ? "trash.fill" : "trash", removing == item ? "Tap again to delete" : "Delete", tint: .red) {
                guard removing == item else { removing = item; return }
                StrataPads.keep(nil, as: item); saved = StrataPads.saved; favorite = StrataPads.favorite; removing = ""
            }
        }
    }
    private func row(_ name: String, _ one: StrataPadLayout) -> some View {
        Button { use(one); used = name } label: {
            HStack(spacing: 12) {
                StrataPadPicture(layout: one, pictures: [:]).strataUnturned().frame(width: 84).background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(name).lineLimit(2)
                Spacer(minLength: 4)
                if used == name { Image(systemName: "checkmark").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
    private func icon(_ symbol: String, _ label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).foregroundStyle(tint).frame(width: 32, height: 36).contentShape(Rectangle()) }.buttonStyle(.strataPlain).accessibilityLabel(label.ui)
    }
}
