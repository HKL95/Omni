import Foundation

/// Storage and resumable migration for user-visible artwork, shared by every interface.
struct LiveBoardArtworkFiles {
    let directory: URL
    let legacyDirectory: URL
    private let fm = FileManager.default

    func prepare() throws {
        for mode in ["All Interfaces"] {
            for kind in ["Covers", "Portraits", "Backgrounds", "Portrait Backgrounds"] {
                try fm.createDirectory(at: directory.appendingPathComponent(mode).appendingPathComponent(kind), withIntermediateDirectories: true)
            }
        }
        let help = "Imported artwork is stored here. All Interfaces holds what every interface uses: Backgrounds (landscape), Portrait Backgrounds, and Covers (animated game icons). Other folders hold artwork from earlier versions. Artwork Index.json lists the app assignments managed by Omni. Keep filenames and folders unchanged to retain those assignments. Replacing an assigned image with the same filename is picked up when you return to Omni. New files must be assigned through the app's artwork picker."
        try help.write(to: directory.appendingPathComponent("About Artwork.txt"), atomically: true, encoding: .utf8)
    }
    func visibleURL(_ filename: String) -> URL? {
        let pieces = filename.split(separator: "/", omittingEmptySubsequences: false)
        guard !pieces.isEmpty, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }) else { return nil }
        return directory.appendingPathComponent(filename)
    }
    func existingURL(_ filename: String) -> URL? {
        if let url = visibleURL(filename), fm.fileExists(atPath: url.path) { return url }
        guard !filename.contains("/"), !filename.contains("\\"), filename != ".", filename != ".." else { return nil }
        let old = legacyDirectory.appendingPathComponent(filename)
        return fm.fileExists(atPath: old.path) ? old : nil
    }
    static func folder(mode: String, kind: String) -> String? {
        guard ["shared", "cinematic", "bigPicture", "switchboard"].contains(mode), ["cover", "portrait", "background", "backgroundPortrait"].contains(kind) else { return nil }
        let interface = mode == "shared" ? "All Interfaces" : mode == "cinematic" ? "Cinematic" : mode == "switchboard" ? "Switchboard" : "Big Picture"
        let type = kind == "cover" ? "Covers" : kind == "portrait" ? "Portraits" : kind == "background" ? "Backgrounds" : "Portrait Backgrounds"
        return interface + "/" + type
    }
    static func sharedID(kind: String, key: String) -> String { "shared:" + kind + ":" + key }
    /// Where a picture may be recorded: the shared one, then what earlier versions kept per interface.
    static func ids(kind: String, key: String) -> [String] {
        [sharedID(kind: kind, key: key), "cinematic:" + kind + ":" + key, "bigPicture:" + kind + ":" + key, kind + ":" + key, "switchboard:" + kind + ":" + key]
    }
    static func assigned(_ map: [String: String], kind: String, key: String) -> String? {
        for id in ids(kind: kind, key: key) { if let file = map[id] { return file } }
        return nil
    }
    /// Games that have a landscape or portrait icon from an earlier version, and which kind to use: landscape first.
    static func oldIcons(_ map: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for id in map.keys {
            let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
            let named = parts.count == 3 && ["shared", "cinematic", "bigPicture", "switchboard"].contains(parts[0])
            guard let kind = named ? parts[1] : parts.first, ["cover", "portrait"].contains(kind) else { continue }
            let key = named ? parts[2] : String(id.dropFirst(kind.count + 1))
            if result[key] != "cover" { result[key] = kind }
        }
        return result
    }
    // MARK: Further pictures of the same kind, to shuffle
    static func moreID(kind: String, key: String) -> String { "more:" + kind + ":" + UUID().uuidString + ":" + key }
    static func more(_ map: [String: String], kind: String, key: String) -> [(id: String, file: String)] {
        let start = "more:" + kind + ":", end = ":" + key
        // The mark between them is always 36 characters, so one key is never taken for the end of another.
        return map.filter { $0.key.hasPrefix(start) && $0.key.hasSuffix(end) && $0.key.count == start.count + 36 + end.count }.map { (id: $0.key, file: $0.value) }.sorted { $0.id < $1.id }
    }
    /// The game a picture is recorded for.
    static func owner(_ id: String) -> String? {
        let parts = id.split(separator: ":", maxSplits: 3).map(String.init)
        if parts.first == "more" { return parts.count == 4 ? parts[3] : nil }
        if parts.count > 2, ["shared", "cinematic", "bigPicture", "switchboard"].contains(parts[0]) { return parts[2...].joined(separator: ":") }
        return id.firstIndex(of: ":").map { String(id[id.index(after: $0)...]) }
    }
    static let videoExtensions = ["mp4", "mov", "m4v"]
    static let motionExtensions = ["gif"] + videoExtensions
    static func filename(key: String, ext: String = "jpg") -> String {
        let clean = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }
        return String(String(clean).prefix(72)) + "-" + UUID().uuidString + "." + ext
    }
    func migrate(_ mappings: [String: String]) throws -> [String: String] {
        try prepare()
        var updated = mappings
        for (id, filename) in mappings {
            // Entries already migrated remain assigned even if the user removes a file in Files.
            guard !filename.contains("/"), let source = existingURL(filename) else { continue }
            let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
            let modern = parts.count == 3 && ["cinematic", "bigPicture", "switchboard"].contains(parts[0])
            guard parts.first != "shared", parts.first != "more" else { continue }
            let mode = modern ? parts[0] : "bigPicture"
            let kind = modern ? parts[1] : parts.first ?? ""
            let key = modern ? parts[2] : String(id.dropFirst(kind.count + 1))
            guard let folder = Self.folder(mode: mode, kind: kind) else { continue }
            try fm.createDirectory(at: directory.appendingPathComponent(folder), withIntermediateDirectories: true)
            let relative = folder + "/" + Self.filename(key: key)
            guard let target = visibleURL(relative) else { continue }
            // Keep the private original as a recovery copy; commit a mapping only after copy succeeds.
            do { try fm.copyItem(at: source, to: target); updated[id] = relative }
            catch { continue } // A failed entry keeps its existing mapping and private source.
        }
        return updated
    }
}
