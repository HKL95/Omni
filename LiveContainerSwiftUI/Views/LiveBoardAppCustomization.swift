import SwiftUI

/// Shared launcher names/icons; never alters guest metadata or executable bundles.
@MainActor final class LiveBoardAppCustomization: ObservableObject {
    static let shared = LiveBoardAppCustomization()
    @Published private(set) var revision = 0
    private let cache = NSCache<NSString, UIImage>()
    private let defaults = LCUtils.appGroupUserDefault
    private var names: [String: String] { defaults.dictionary(forKey: "StrataAppNames") as? [String: String] ?? [:] }
    private var icons: [String: String] { defaults.dictionary(forKey: "StrataAppIcons") as? [String: String] ?? [:] }
    private var directory: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Strata/Icons") }
    private var cachedLegacy = ""
    private var legacyAliases: [String: String] = [:]
    func name(_ app: LCAppModel) -> String {
        let key = liveBoardAppKey(app)
        if let name = names[key] { return name }
        let encoded = defaults.string(forKey: LiveBoardHomeLayout.storageKey(scheme: LCUtils.appUrlScheme())) ?? ""
        if encoded != cachedLegacy { cachedLegacy = encoded; legacyAliases = LiveBoardHomeLayout.decode(encoded).aliases }
        return legacyAliases[key] ?? app.displayName
    }
    func rename(_ app: LCAppModel, to value: String) {
        let key = liveBoardAppKey(app); var map = names
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        map[key] = name.isEmpty ? nil : String(name.prefix(100))
        defaults.set(map, forKey: "StrataAppNames")
        // Clear a previous Home-only alias so resetting the name also restores the original.
        var layout = LiveBoardHomeLayout.decode(defaults.string(forKey: LiveBoardHomeLayout.storageKey(scheme: LCUtils.appUrlScheme())) ?? "")
        if layout.aliases.removeValue(forKey: key) != nil { defaults.set(layout.encoded, forKey: LiveBoardHomeLayout.storageKey(scheme: LCUtils.appUrlScheme())) }
        revision += 1
    }
    func image(_ app: LCAppModel) -> UIImage? {
        guard let file = icons[liveBoardAppKey(app)] else { return nil }
        if let image = cache.object(forKey: file as NSString) { return image }
        guard let read = UIImage(contentsOfFile: directory.appendingPathComponent(file).path) else { return nil }
        // Decoded once here, not again while a tile scrolls in.
        let image = read.preparingForDisplay() ?? read
        cache.setObject(image, forKey: file as NSString)
        return image
    }
    /// The saved file itself, for adjusting it later.
    func iconFile(_ key: String) -> URL? { icons[key].map { directory.appendingPathComponent($0) } }
    func saveIcon(_ image: UIImage, key: String, keepsPrevious: Bool = false) throws {
        guard image.size.width > 0, image.size.height > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let side: CGFloat = 640
        let solid = image.cgImage.map { [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = solid
        let result = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = side / min(image.size.width, image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (side - size.width)/2, y: (side - size.height)/2, width: size.width, height: size.height))
        }
        guard let data = solid ? result.jpegData(compressionQuality: 0.93) : result.pngData() else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = UUID().uuidString + (solid ? ".jpg" : ".png")
        try data.write(to: directory.appendingPathComponent(file), options: .atomic)
        var map = icons; let old = map.updateValue(file, forKey: key)
        defaults.set(map, forKey: "StrataAppIcons")
        if let old, !keepsPrevious { try? FileManager.default.removeItem(at: directory.appendingPathComponent(old)) }
        cache.setObject(result, forKey: file as NSString)
        revision += 1
    }
    func resetIcon(_ app: LCAppModel) { resetIcon(liveBoardAppKey(app)) }
    func resetIcon(_ key: String) {
        var map = icons
        if let file = map.removeValue(forKey: key) { try? FileManager.default.removeItem(at: directory.appendingPathComponent(file)) }
        defaults.set(map, forKey: "StrataAppIcons"); revision += 1
    }
}

/// Pushed from Game Design.
struct StrataNameView: View {
    let app: LCAppModel
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @State private var name = ""
    var body: some View {
            Form {
                Section("App name") {
                    TextField("Name", text: $name).accessibilityIdentifier("appearance.name")
                        .submitLabel(.done).onSubmit { customization.rename(app, to: name); UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    Button("Save name") { customization.rename(app, to: name); name = customization.name(app) }.accessibilityIdentifier("appearance.saveName")
                    Button("Restore original name") { customization.rename(app, to: ""); name = customization.name(app) }
                }
                Section { Text("The name appears in every interface.").font(.footnote).foregroundStyle(.secondary) }
            }.navigationTitle("Name")
        .onAppear { name = customization.name(app) }
    }
}
