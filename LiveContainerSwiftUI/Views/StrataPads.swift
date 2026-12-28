import SwiftUI

/// Keeps each game's on-screen controller. The controller itself runs in the game: LiveContainer/StrataTouchPad.m.
@MainActor enum StrataPads {
    private static var folder: URL? { LCSharedUtils.appGroupPath()?.appendingPathComponent("Library/StrataPads", isDirectory: true) }
    static func supports(_ app: LCAppModel) -> Bool { !(app.appInfo is StrataPhoneAppInfo) && !(app.appInfo is BuiltInSideStoreAppInfo) && !(app.appInfo is StrataSettingsAppInfo) }
    static func load(_ key: String) -> StrataPadLayout? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(StrataPadLayout.fileName(key))) }.flatMap { StrataPadLayout($0) }
    }
    static func save(_ layout: StrataPadLayout, parts: Set<StrataPadLayout.Part>, for key: String) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? layout.data(defaults: .automatic(parts)).write(to: folder.appendingPathComponent(StrataPadLayout.fileName(key)), options: .atomic)
    }
    static func detail(_ key: String) -> String {
        guard let layout = load(key), layout.on else { return "Off" }
        return layout.custom ? "Your layout" : "Automatic"
    }
}

/// One game's on-screen controller, in Game Design.
struct StrataPadView: View {
    let app: LCAppModel
    @State private var layout = StrataPadLayout.automatic(Set(StrataPadLayout.Part.allCases))
    @State private var parts: Set<StrataPadLayout.Part>?
    @State private var ready = false
    @State private var unsupported = false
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
                    HStack(spacing: 12) { Text("Opacity"); Slider(value: change(\.opacity), in: 0.15...1) }
                    Toggle("Vibrate", isOn: change(\.haptics))
                    Text("In the game, tap ••• to move, resize or hide buttons").font(.caption).foregroundStyle(.secondary)
                }
                Section("Buttons") {
                    ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                        Toggle(part.title, isOn: Binding(get: { layout.shows(part) }, set: { layout.show(part, $0); save() }))
                    }
                }
                Section { Button("Reset layout", role: .destructive) { layout.arrange(shown); save() } }
            }
        }
        .navigationTitle("Controller").navigationBarTitleDisplayMode(.inline)
        .task { await look() }
    }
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
            parts = await Task.detached(priority: .userInitiated) { StrataPadLayout.detect(StrataMethodNames.inside(bundle)) }.value
        }
        unsupported = parts == nil
        // Moved buttons stay as they are; only an untouched layout follows the game.
        if saved == nil || !layout.custom { layout.arrange(shown) }
        ready = true
        if saved != nil { save() }
    }
}
