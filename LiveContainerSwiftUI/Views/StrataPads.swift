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
    /// Before a standard layout was chosen.
    @State private var before: StrataPadLayout?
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
                        ZStack(alignment: .bottomTrailing) {
                            StrataPadPicture(layout: layout, pictures: pictures).background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Label("Edit", systemImage: "hand.draw.fill").font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule()).padding(8)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.strataPlain).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)).accessibilityLabel("Edit layout")
                }
                Section("Standard layouts") {
                    HStack(spacing: 10) { ForEach([StrataPadLayout.Style.playstation, .xbox, .nintendo], id: \.self) { style in standard(style) } }
                        .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                    if let old = before { Button("Undo") { layout = old; before = nil; save() } }
                }
                Section {
                    StrataPicker("Buttons", selection: change(\.style), options: StrataPadLayout.Style.allCases) { $0.title }
                    if layout.style != .nintendo { Toggle("Coloured", isOn: change(\.colors)) }
                    if layout.style != .plain { StrataNotedToggle(title: "Game shows these too", note: "If it follows the controller’s type. Reopen the game", isOn: change(\.tell)) }
                    StrataPicker("D-pad", selection: change(\.cross), options: StrataPadLayout.Cross.allCases) { $0.title }
                    StrataPageLink { partList } label: { HStack { Text("Icons & jobs"); Spacer(minLength: 8); Text("Each button").foregroundStyle(.secondary) } }
                }
                Section {
                    HStack(spacing: 12) { Text("Opacity"); Slider(value: change(\.opacity), in: 0.15...1) }
                    HStack(spacing: 12) { Text("Stick speed"); Slider(value: change(\.sense), in: 0.5...2) }
                    if layout.modes.values.contains(.turbo) { StrataPicker("Turbo", selection: change(\.turbo), options: [5, 10, 15, 20, 30]) { "\(Int($0)) a second" } }
                    Toggle("Vibrate", isOn: change(\.haptics))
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
        }
        .navigationTitle("Controller").navigationBarTitleDisplayMode(.inline)
        .task { await look() }
        .fullScreenCover(isPresented: $editing) { StrataPadEditor(app: app, artwork: artwork, shown: shown, layout: $layout, pictures: $pictures, save: save) }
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
                StrataPadPicture(layout: sample, pictures: [:]).background(Color(white: 0.1), in: shape).overlay(shape.strokeBorder(on ? Color.blue : .white.opacity(0.12), lineWidth: on ? 2 : 1))
                Text(style == .nintendo ? "Switch" : style.title).font(.caption.weight(on ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel(style.title + " layout")
    }
    private var partList: some View {
        Form {
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                HStack(spacing: 12) {
                    StrataPageLink { StrataPadPartPage(part: part, layout: $layout, pictures: $pictures, key: key, save: save) } label: {
                        HStack(spacing: 12) {
                            StrataPadPartView(part: part, layout: layout, scale: 32 / max(part.size.width, part.size.height), picture: pictures[part]).frame(width: 36)
                            Text(StrataPadLayout.name(part, layout.style))
                        }
                    }
                    Toggle("Show", isOn: Binding(get: { layout.shows(part) }, set: { layout.show(part, $0); save() })).labelsHidden()
                }
            }
        }.navigationTitle("Icons & jobs").navigationBarTitleDisplayMode(.inline)
    }
    /// NX2Apple's games are Switch games, with A at the right.
    private var natural: StrataPadLayout.Style { isSwitch ? .nintendo : .plain }
    private var shown: Set<StrataPadLayout.Part> { parts ?? Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3]) }
    private func change<Value>(_ path: WritableKeyPath<StrataPadLayout, Value>) -> Binding<Value> {
        Binding(get: { layout[keyPath: path] }, set: { layout[keyPath: path] = $0; save() })
    }
    private func save() { if ready { StrataPads.save(layout, parts: shown, for: key) } }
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
        if saved == nil { layout.style = natural }
        pictures = StrataPads.pictures(layout)
        ready = true
        if saved != nil { save() }
    }
}
