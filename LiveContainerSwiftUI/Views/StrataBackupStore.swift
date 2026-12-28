import Foundation

/// Mirrors Omni's own files into the main folder: what belongs to a game in Games/<name>, the rest by kind. Not thread-safe: used from one queue.
/// Only files Omni wrote there itself are ever replaced or deleted.
final class StrataBackupStore {
    struct Entry: Codable, Equatable { var size: Int64; var modified: Int64 }
    struct Manifest: Codable, Equatable { var id: String; var device: String; var date: Date; var files: [String: Entry]
        /// Where a file is in the folder, when that isn't its own name: "Game Pictures/x.jpg" is in "Games/Zelda/Pictures".
        var places: [String: String]?
        func place(_ path: String) -> String { places?[path] ?? path }
    }
    enum State: Equatable { case none, mine(Manifest), other(Manifest) }
    static let file = "Omni Backup.json", settings = "Settings/Settings.plist"
    let root: URL
    /// Folder name in the backup, and where it lives on this device.
    let parts: [String: URL]
    private var fm: FileManager { .default }

    /// The game's name for a file of a game.
    let owner: (String) -> String?

    init(root: URL, parts: [String: URL], owner: @escaping (String) -> String? = { _ in nil }) { self.root = root; self.parts = parts; self.owner = owner }

    // MARK: Folders for each game
    /// A short name that stays the same for the same file.
    func place(_ path: String) -> String? {
        guard let name = owner(path), let slash = path.firstIndex(of: "/") else { return nil }
        let part = String(path[..<slash]), rest = String(path[path.index(after: slash)...])
        var folder: String, title: String
        switch part {
        case "Game Pictures": folder = "Pictures"; title = rest.contains("Portrait Backgrounds/") ? "Portrait" : rest.contains("Backgrounds/") ? "Landscape" : "Icon"
        case "Original Pictures": folder = "Pictures"; title = "Original"
        case "Game Icons": folder = "Icon"; title = "Icon"
        case "Game Music": folder = "Music"; title = "Music"
        case "Controllers": folder = "Controller"; title = rest.contains("/") ? "Button" : "Layout"
        default: return nil
        }
        var code: UInt32 = 2166136261
        for byte in path.utf8 { code = (code ^ UInt32(byte)) &* 16777619 }
        let mark = String(code, radix: 36), end = (rest as NSString).pathExtension
        return ["Games", StrataSaveGame.safe(name), folder, title + " " + mark + (end.isEmpty ? "" : "." + end)].joined(separator: "/")
    }
    /// A place read from a list is only followed into the folder itself.
    private func remote(_ manifest: Manifest, _ path: String) -> URL? {
        let place = manifest.place(path), pieces = place.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard place == path || pieces.first == "Games", pieces.count > 1, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }) else { return nil }
        return root.appendingPathComponent(place)
    }
    /// Folders this left empty go too.
    private func tidy(above url: URL) {
        var folder = url.deletingLastPathComponent().standardizedFileURL
        let top = root.standardizedFileURL.path
        while folder.path.hasPrefix(top + "/"), let items = try? fm.contentsOfDirectory(atPath: folder.path), items.isEmpty {
            guard (try? write(folder, deleting: true) { try fm.removeItem(at: $0) }) != nil else { return }
            folder = folder.deletingLastPathComponent().standardizedFileURL
        }
    }

    // MARK: iCloud
    private func read(_ url: URL) throws -> Data {
        #if canImport(Darwin)
        try? fm.startDownloadingUbiquitousItem(at: url)
        var problem: NSError?, result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { real in result = Result { try Data(contentsOf: real, options: .mappedIfSafe) } }
        if let problem { throw problem }
        guard let result else { throw StrataSaveError("iCloud didn’t hand over the file.") }
        return try result.get()
        #else
        return try Data(contentsOf: url)
        #endif
    }
    private func write(_ url: URL, deleting: Bool = false, _ work: (URL) throws -> Void) throws {
        #if canImport(Darwin)
        var problem: NSError?, result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: deleting ? .forDeleting : .forReplacing, error: &problem) { real in result = Result { try work(real) } }
        if let problem { throw problem }
        guard let result else { throw StrataSaveError("iCloud didn’t accept the file.") }
        try result.get()
        #else
        try work(url)
        #endif
    }
    /// Also when it is still in iCloud and only listed as ".name.icloud".
    private func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path) || fm.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud").path)
    }

    // MARK: Looking
    func manifest() throws -> Manifest? {
        let url = root.appendingPathComponent(Self.file)
        // The folder itself must be readable, so "no backup" is never a guess.
        _ = try fm.contentsOfDirectory(atPath: root.path)
        guard exists(url) else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Manifest.self, from: read(url))
    }
    /// A backup made since by another device, or before this one was set up, is not ours to replace.
    func state(seen: String?) throws -> State {
        guard let found = try manifest() else { return .none }
        return found.id == seen ? .mine(found) : .other(found)
    }
    /// Names from a backup are only used when they stay inside a known folder.
    func local(_ path: String) -> URL? {
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count > 1, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }), let base = parts[pieces[0]] else { return nil }
        return pieces.dropFirst().reduce(base) { $0.appendingPathComponent($1) }
    }
    /// Everything on this device, by its name in the backup.
    func current() -> [String: Entry] {
        var result: [String: Entry] = [:]
        // A folder that has a place of its own is not repeated inside another.
        let own = Set(parts.values.map { $0.standardizedFileURL.path })
        func visit(_ folder: URL, _ name: String, _ depth: Int) {
            guard depth < 12, let items = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
            for item in items where !item.hasPrefix(".") {
                let url = folder.appendingPathComponent(item), path = name + "/" + item
                guard let values = try? fm.attributesOfItem(atPath: url.path), let kind = values[.type] as? FileAttributeType else { continue }
                if kind == .typeDirectory { if !own.contains(url.standardizedFileURL.path) { visit(url, path, depth + 1) } }
                else if kind == .typeRegular {
                    result[path] = Entry(size: (values[.size] as? NSNumber)?.int64Value ?? 0, modified: Int64(((values[.modificationDate] as? Date) ?? .distantPast).timeIntervalSince1970))
                }
            }
        }
        for (name, folder) in parts { visit(folder, name, 0) }
        return result
    }

    // MARK: Backing up
    /// Copies what changed since `last`, then writes the list. `full` also looks for files that went missing in the folder.
    func backUp(over last: Manifest?, device: String, full: Bool) throws -> Manifest {
        let now = current(), before = last?.files ?? [:]
        var places: [String: String] = [:]
        for path in now.keys { places[path] = place(path) }
        if let last, !full, now == before, places == last.places ?? [:] { return last }
        for (path, entry) in now.sorted(by: { $0.key < $1.key }) {
            let target = root.appendingPathComponent(places[path] ?? path)
            if before[path] == entry, last?.place(path) == places[path] ?? path, !full || exists(target) { continue }
            guard let source = local(path) else { continue }
            let data = try Data(contentsOf: source, options: .mappedIfSafe)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(target) { try data.write(to: $0, options: .atomic) }
        }
        let next = Manifest(id: UUID().uuidString, device: device, date: Date(), files: now, places: places.isEmpty ? nil : places)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let list = try encoder.encode(next)
        try write(root.appendingPathComponent(Self.file)) { try list.write(to: $0, options: .atomic) }
        // Only what an earlier list of ours names, and only once the new list no longer does.
        guard let last else { return next }
        // iCloud Drive sees no difference between small and capital letters.
        let kept = Set(now.keys.map { next.place($0).lowercased() })
        for path in before.keys where local(path) != nil && !kept.contains(last.place(path).lowercased()) {
            guard let old = remote(last, path) else { continue }
            if exists(old) { try? write(old, deleting: true) { try fm.removeItem(at: $0) } }
            tidy(above: old)
        }
        return next
    }

    // MARK: Restoring
    /// Brings everything next to its place first. Returns the names that didn't arrive; nothing on this device has changed yet.
    func fetch(_ manifest: Manifest, to stage: URL) throws -> [String] {
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        var missing: [String] = []
        for path in manifest.files.keys.sorted() where local(path) != nil {
            do {
                guard let place = remote(manifest, path) else { throw StrataSaveError("This backup names a file outside its folder.") }
                let data = try read(place), target = stage.appendingPathComponent(path)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target)
            } catch { missing.append(path) }
        }
        return missing
    }
    /// Puts the fetched files in place. Other files on this device stay.
    func apply(_ manifest: Manifest, from stage: URL) throws {
        for path in manifest.files.keys.sorted() {
            let source = stage.appendingPathComponent(path)
            guard fm.fileExists(atPath: source.path), let target = local(path) else { continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: source, options: .mappedIfSafe).write(to: target, options: .atomic)
        }
        try? fm.removeItem(at: stage)
    }
}

/// The settings that make sense on another iPhone. Pairing, signing and refresh belong to one device and stay there.
enum StrataBackupSettings {
    static let keys = ["darkModeIcon", "LiveBoardMode", "LiveBoardModeLibraries", "LiveBoardFavorites", "LiveBoardCategories", "LiveBoardHomeCategories", "LiveBoardHomeLayout", "LiveBoardConsoleSounds", "LiveBoardConsoleArtwork", "LiveBoardLargeIcons", "LiveBoardReduceMotion", "LiveBoardWallpaperStyle", "LiveBoardWallpaperFit", "LiveBoardWallpaperDim",
        "StrataAppNames", "StrataAppIcons", "StrataButtons", "StrataArtworkTransition", "StrataConsoleLayouts", "StrataCropForTV", "StrataExternalDisplay", "StrataFrameGenApps", "StrataMetalHUDApps", "StrataGameLinks", "StrataGameNames", "StrataGamePreviews", "StrataGamePreviewSounds", "StrataHiddenInterfaces", "StrataHomeName", "StrataIconStyle", "StrataPortraitMode", "StrataLandscapeMode", "StrataSplitInterfaces", "StrataLauncherOrder", "StrataLauncherSort", "StrataLooks", "StrataMemoryOverlay",
        "StrataMusicAutomatic", "StrataMusicChoices", "StrataMusicDelay", "StrataMusicEnding", "StrataMusicOnlineFirst", "StrataMusicShuffle", "StrataMusicHome", "StrataMusicHomeSource", "StrataMusicLength", "StrataMusicOnline", "StrataMusicVolume", "StrataMusicWhole", "StrataMusicWords", "StrataMusicRemoved", "StrataSoundVolume", "StrataMorePictures", "StrataWallpaperShuffle", "StrataOneGameIcon", "StrataOriginalPictures", "StrataPhoneApps", "StrataPlayerName", "StrataPlaytime", "StrataQuickSettings", "StrataRecentApps", "StrataReturnTouch", "StrataReturnHomeButton", "StrataReturnConfirm", "StrataReturnCombo", "StrataRotation", "StrataSeamlessSwitching",
        "StrataSelectedWallpaper", "StrataSoundStyle", "StrataSoundsRespectSilent", "StrataToolsLayout", "StrataToolStyles", "StrataToolWidths", "StrataUniversalCategories", "StrataWallpaperMovement", "StrataUpdateCheck", "StrataSavesAuto", "StrataSavesLatestOnly"]
    /// Written only when something changed, so an unchanged file isn't uploaded again.
    static func save(_ defaults: UserDefaults, to file: URL) throws {
        var values: [String: Any] = [:]
        for key in keys { values[key] = defaults.object(forKey: key) }
        if let old = try? Data(contentsOf: file), let known = try? PropertyListSerialization.propertyList(from: old, options: [], format: nil) as? [String: Any], NSDictionary(dictionary: known).isEqual(to: values) { return }
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
    static func load(_ file: URL, into defaults: UserDefaults) throws {
        guard let values = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), options: [], format: nil) as? [String: Any] else { throw StrataSaveError("The settings in this backup can’t be read.") }
        for key in keys { if let value = values[key] { defaults.set(value, forKey: key) } }
    }
}
