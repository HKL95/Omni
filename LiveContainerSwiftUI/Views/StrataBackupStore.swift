import Foundation

/// Mirrors Omni's own files into the main folder: what belongs to a game in Games/<name>, the rest in Omni UI. Not thread-safe: used from one queue.
/// Only files Omni wrote there itself are ever replaced or deleted.
final class StrataBackupStore {
    struct Entry: Codable, Equatable { var size: Int64; var modified: Int64 }
    struct Manifest: Codable, Equatable { var id: String; var device: String; var date: Date; var files: [String: Entry]
        /// Where a file is in the folder, when that isn't its own name: "Game Pictures/x.jpg" is in "Games/Zelda/Pictures".
        var places: [String: String]?
        func place(_ path: String) -> String { places?[path] ?? path }
    }
    enum State: Equatable { case none, mine(Manifest), other(Manifest) }
    static let home = "Omni UI", file = home + "/Omni Backup.json", oldFile = "Omni Backup.json"
    /// Lists of all games together. Each game has its own instead.
    static let left: Set<String> = ["Game Music/Found Music.json", "Game Pictures/Artwork Index.json", "Game Pictures/About Artwork.txt"]
    static let settings = "Settings/Settings.plist"
    let root: URL
    /// Folder name in the backup, and where it lives on this device.
    let parts: [String: URL]
    private var fm: FileManager { .default }

    /// The game's name for a file of a game.
    let owner: (String) -> String?

    init(root: URL, parts: [String: URL], owner: @escaping (String) -> String? = { _ in nil }) { self.root = root; self.parts = parts; self.owner = owner }

    // MARK: Folders for each game
    /// A short name that stays the same for the same file.
    func place(_ path: String) -> String {
        guard let slash = path.firstIndex(of: "/") else { return path }
        let part = String(path[..<slash]), rest = String(path[path.index(after: slash)...])
        if part == StrataBackupDetails.part { return "Games/" + rest }
        // Only sounds and pictures that belong to no visible game are left over here.
        let others = ["Game Music": "Sounds", "Game Pictures": "Other Pictures", "Original Pictures": "Other Pictures/Originals", "Game Icons": "Other Pictures/Icons", "Controllers": "Other Controllers"]
        guard let name = owner(path) else { return [Self.home, others[part] ?? part, rest].joined(separator: "/") }
        var folder: String, title: String
        switch part {
        case "Game Pictures": folder = "Pictures"; title = rest.contains("Portrait Backgrounds/") ? "Portrait" : rest.contains("Backgrounds/") ? "Landscape" : "Icon"
        case "Original Pictures": folder = "Pictures"; title = "Original"
        case "Game Icons": folder = "Icon"; title = "Icon"
        case "Game Music": folder = "Music"; title = "Music"
        case "Controllers": folder = "Controller"; title = rest.contains("/") ? "Button" : "Layout"
        default: return [Self.home, part, rest].joined(separator: "/")
        }
        var code: UInt32 = 2166136261
        for byte in path.utf8 { code = (code ^ UInt32(byte)) &* 16777619 }
        let mark = String(code, radix: 36), end = (rest as NSString).pathExtension
        return ["Games", StrataSaveGame.safe(name), folder, title + " " + mark + (end.isEmpty ? "" : "." + end)].joined(separator: "/")
    }
    /// A place read from a list is only followed into the folder itself.
    private func remote(_ manifest: Manifest, _ path: String) -> URL? {
        let place = manifest.place(path), pieces = place.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard place == path || ["Games", Self.home].contains(pieces.first), pieces.count > 1, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }) else { return nil }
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
        // The folder itself must be readable, so "no backup" is never a guess.
        _ = try fm.contentsOfDirectory(atPath: root.path)
        guard let url = [Self.file, Self.oldFile].map({ root.appendingPathComponent($0) }).first(where: exists) else { return nil }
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
                else if kind == .typeRegular, !Self.left.contains(path) {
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
        let target = root.appendingPathComponent(Self.file), old = root.appendingPathComponent(Self.oldFile)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(target) { try list.write(to: $0, options: .atomic) }
        if exists(old) { try? write(old, deleting: true) { try fm.removeItem(at: $0) } }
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
    static let keys = ["darkModeIcon", "StrataPadSame", "StrataKeyboardGameKeys", "StrataOnScreenMode", "StrataPlayerOrder", "StrataKeyboardPlayer", "StrataCoopPlayer", "StrataKeyboardKeys", "StrataInputChoice", "StrataNXLandingPresets", "StrataGuidePages", "StrataGameNotes", "StrataGuideStrength", "StrataPlayHandle", "StrataSharedPad", "StrataTheme", "StrataThemeOptions", "StrataMemoryOverlayDetail", "StrataNXGames", "StrataJournal", "StrataMacroSlots", "StrataMacroPresets", "StrataKeyProfile", "StrataKeySmart", "StrataMouseSettings", "StrataModSources", "LiveBoardMode", "LiveBoardModeLibraries", "LiveBoardFavorites", "LiveBoardCategories", "LiveBoardHomeCategories", "LiveBoardHomeLayout", "LiveBoardConsoleSounds", "LiveBoardConsoleArtwork", "LiveBoardLargeIcons", "LiveBoardReduceMotion", "LiveBoardWallpaperStyle", "LiveBoardWallpaperFit", "LiveBoardWallpaperDim",
        "StrataAppNames", "StrataAppIcons", "StrataButtons", "StrataArtworkTransition", "StrataConsoleLayouts", "StrataFrameGenApps", "StrataLanguage", "StrataPauseHidden", "StrataMetalHUDOn", "StrataNoGameMode", "StrataGameLinks", "StrataGameNames", "StrataGamePreviews", "StrataGamePreviewSounds", "StrataHiddenInterfaces", "StrataInterfaceOrder", "StrataHomeName", "StrataIconStyle", "StrataPortraitMode", "StrataLandscapeMode", "StrataSplitInterfaces", "StrataLauncherOrder", "StrataLauncherSort", "StrataLooks", "StrataMemoryOverlay", "StrataOwnInterfaces",
        "StrataMusicAutomatic", "StrataMusicChoices", "StrataMusicDelay", "StrataMusicEnding", "StrataMusicOnlineFirst", "StrataMusicShuffle", "StrataMusicHome", "StrataMusicHomeSource", "StrataMusicLength", "StrataMusicOnline", "StrataMusicVolume", "StrataSoundSyncsSilent", "StrataUpdateBeta", "StrataMusicWords", "StrataMusicRemoved", "StrataMusicPicks", "StrataSoundVolume", "StrataPadSaved", "StrataPadDefault", "StrataMorePictures", "StrataWallpaperShuffle", "StrataOneGameIcon", "StrataOriginalPictures", "StrataPhoneApps", "StrataPlayerName", "StrataPlaytime", "StrataQuickSettings", "StrataRecentApps", "StrataReturnTouch", "StrataReturnHomeButton", "StrataReturnConfirm", "StrataReturnCombo", "StrataRotation", "StrataSeamlessSwitching",
        "StrataSelectedWallpaper", "StrataSoundStyle", "StrataSoundsRespectSilent", "StrataToolsLayout", "StrataToolStyles", "StrataToolWidths", "StrataUniversalCategories", "StrataWallpaperMovement", "StrataUpdateCheck", "StrataSavesAuto", "StrataSavesPull", "StrataSavesLatestOnly", "StrataNoGameMode", "StrataMetalHUDOn", "StrataMetalHUDApps", "StrataHostJITApps", "StrataWindowPlaces", "StrataKeepGuestAlive", "StrataQuietGames", "StrataAppleMusicCountry", "StrataAnisetteServer", "StrataNXLandingPresets", "StrataGuideStrength", "LCJITEnablerType", "LCAppSortType", "LCCustomSortOrder", "LCDockWidth", "LCHideCollapsedDock", "LCFrameShortcutIcons", "LCKeepSelectedWhenQuit", "LCMaxOneAppOnStage", "LCMultitaskMode", "LCLaunchMultitaskMaximized", "LCMultitaskBottomWindowBar", "LCRestartTerminatedApp", "LCAutoEndPiP", "LCRedirectURLToHost", "LCSelectedLanguage", "LCSelected32BitEmulator", "LCLoadTweaksToSelf", "LCSharePrivateDataWithLiveProcess", "LCOpenWebPageWithoutAsking", "LCSwitchAppWithoutAsking", "LCStrictHiding", "LCMultiAllowGameCategory", "LCMultiAllowGameMode", "LCMultiLaunchPriority", "LCAltStoreSourceURLs"]
    /// Kept in the app's standard defaults: whether games open in a window.
    static let standardKeys = ["LCLaunchInMultitaskMode"]
    /// Written only when something changed, so an unchanged file isn't uploaded again.
    /// What belongs to one of the `games` (their folder names by key) goes into lists of its own in `details`.
    static func save(_ defaults: UserDefaults, to file: URL, games: [String: String] = [:], found: URL? = nil, details: URL? = nil) throws {
        var values: [String: Any] = [:]
        for key in keys { values[key] = defaults.object(forKey: key) }
        // A few choices live in the app's own standard defaults, not in the shared group.
        for key in standardKeys { values[key] = UserDefaults.standard.object(forKey: key) }
        if let details { try StrataBackupDetails.write(StrataBackupDetails.split(&values, found: found.flatMap(StrataBackupDetails.read) ?? [:], games: games), to: details) }
        if let old = try? Data(contentsOf: file), let known = try? PropertyListSerialization.propertyList(from: old, options: [], format: nil) as? [String: Any], NSDictionary(dictionary: known).isEqual(to: values) { return }
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
    static func load(_ file: URL, into defaults: UserDefaults, details: [URL] = [], found: URL? = nil) throws {
        guard var values = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), options: [], format: nil) as? [String: Any] else { throw StrataSaveError("The settings in this backup can’t be read.") }
        let tracks = StrataBackupDetails.join(&values, details.compactMap(StrataBackupDetails.read))
        if let found, !tracks.isEmpty {
            let all = (StrataBackupDetails.read(found) ?? [:]).merging(tracks) { $1 }
            try FileManager.default.createDirectory(at: found.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: all).write(to: found, options: .atomic)
        }
        for key in keys { if let value = values[key] { defaults.set(value, forKey: key) } }
        for key in standardKeys { if let value = values[key] { UserDefaults.standard.set(value, forKey: key) } }
    }
}

/// Music.json and Pictures.json of each game: which tracks were found, chosen and removed, and which file is which picture.
enum StrataBackupDetails {
    static let part = "Game Details"
    private static let music = ["choice": "StrataMusicChoices", "search": "StrataMusicWords", "removed": "StrataMusicRemoved", "list": "StrataMusicPicks", "file": "StrataGamePreviews"]
    private static let artwork = "LiveBoardConsoleArtwork", icons = "StrataAppIcons", originals = "StrataOriginalPictures", shuffled = "StrataMorePictures", online = "online|"

    static func read(_ file: URL) -> [String: Any]? { (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] }
    private static func after(_ id: String) -> String? { id.firstIndex(of: ":").map { String(id[id.index(after: $0)...]) } }
    /// The uncropped pictures are remembered as text.
    private static func records(_ values: [String: Any]) -> [String: Any] {
        (values[originals] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any] ?? [:]
    }
    private static func keep(_ records: [String: Any], in values: inout [String: Any]) {
        values[originals] = records.isEmpty ? nil : (try? JSONSerialization.data(withJSONObject: records, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) }
    }
    /// Takes each game's part out of the settings. The result is by path: "Zelda/Music.json". Other games' stays where it was.
    static func split(_ values: inout [String: Any], found: [String: Any], games: [String: String]) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        func add(_ key: String, _ file: String, _ label: String, _ value: Any) {
            guard let name = games[key] else { return }
            let path = StrataSaveGame.safe(name) + "/" + file
            var entry = result[path]?[key] as? [String: Any] ?? [:]
            entry[label] = value; result[path, default: [:]][key] = entry
        }
        /// Hands out what has a game, and keeps the rest.
        func deal(_ map: [String: Any], _ game: (String) -> String?, _ give: (String, String, Any) -> Void) -> [String: Any] {
            map.filter { id, value in
                guard let key = game(id), games[key] != nil else { return true }
                give(key, id, value); return false
            }
        }
        func settle(_ store: String, _ rest: [String: Any]) { values[store] = rest.isEmpty ? nil : rest }
        for (label, store) in music {
            guard let map = values[store] as? [String: Any] else { continue }
            settle(store, deal(map, { $0 }) { add($0, "Music.json", label, $2) })
        }
        for (id, value) in found { if id.hasPrefix(online) { add(String(id.dropFirst(online.count)), "Music.json", "foundOnline", value) } else { add(id, "Music.json", "foundInGame", value) } }
        if let map = values[icons] as? [String: Any] { settle(icons, deal(map, { $0 }) { add($0, "Pictures.json", "icon", $2) }) }
        func group(_ map: [String: Any], _ label: String, _ game: (String) -> String?) -> [String: Any] {
            var groups: [String: [String: Any]] = [:]
            let rest = deal(map, game) { groups[$0, default: [:]][$1] = $2 }
            for (key, items) in groups { add(key, "Pictures.json", label, items) }
            return rest
        }
        if let map = values[artwork] as? [String: Any] { settle(artwork, group(map, "pictures", LiveBoardArtworkFiles.owner)) }
        let whole = records(values)
        if !whole.isEmpty { keep(group(whole, "originals", after), in: &values) }
        if let list = values[shuffled] as? [String] {
            let rest = group(Dictionary(list.map { ($0, true as Any) }, uniquingKeysWith: { $1 }), "shuffle", after).keys.sorted()
            values[shuffled] = rest.isEmpty ? nil : rest
        }
        // Lists read better than names set to true.
        for (path, games) in result {
            for (key, value) in games {
                guard var entry = value as? [String: Any], let on = entry["shuffle"] as? [String: Any] else { continue }
                entry["shuffle"] = on.keys.sorted(); result[path]?[key] = entry
            }
        }
        return result
    }
    /// Puts every game's part back into the settings. Returns the music that was found.
    static func join(_ values: inout [String: Any], _ files: [[String: Any]]) -> [String: Any] {
        var found: [String: Any] = [:], whole = records(values), changed = false
        func put(_ store: String, _ items: [String: Any]) { values[store] = (values[store] as? [String: Any] ?? [:]).merging(items) { $1 } }
        for file in files {
            for (key, value) in file {
                guard let entry = value as? [String: Any] else { continue }
                for (label, store) in music { if let own = entry[label] { put(store, [key: own]) } }
                if let own = entry["foundInGame"] { found[key] = own }
                if let own = entry["foundOnline"] { found[online + key] = own }
                if let own = entry["icon"] { put(icons, [key: own]) }
                if let own = entry["pictures"] as? [String: String] { put(artwork, own) }
                if let own = entry["originals"] as? [String: Any] { whole.merge(own) { $1 }; changed = true }
                if let own = entry["shuffle"] as? [String] { values[shuffled] = Set((values[shuffled] as? [String] ?? []) + own).sorted() }
            }
        }
        if changed { keep(whole, in: &values) }
        return found
    }
    /// Unchanged files aren't written again, and those of games that have nothing any more go.
    static func write(_ files: [String: [String: Any]], to folder: URL) throws {
        let fm = FileManager.default
        for (path, value) in files {
            let target = folder.appendingPathComponent(path), data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            if (try? Data(contentsOf: target)) == data { continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let game = folder.appendingPathComponent(name)
            for file in (try? fm.contentsOfDirectory(atPath: game.path)) ?? [] where files[name + "/" + file] == nil { try? fm.removeItem(at: game.appendingPathComponent(file)) }
            if (try? fm.contentsOfDirectory(atPath: game.path))?.isEmpty == true { try? fm.removeItem(at: game) }
        }
    }
}
