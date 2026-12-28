import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

struct StrataSaveError: LocalizedError, Equatable {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

/// One game's data folder on this device.
struct StrataSaveGame: Identifiable, Equatable, Sendable {
    var bundle: String
    /// The app's own name, tidied for a folder.
    var name: String
    /// The data folder's name in LiveContainer.
    var rawName: String
    var folder: String
    var url: URL
    var id: String { folder }

    static func safe(_ value: String) -> String {
        var text = value
        for mark in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"] { text = text.replacingOccurrences(of: mark, with: "_") }
        text = text.replacingOccurrences(of: "..", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Unknown" : text
    }
    /// The same tidying as the Scriptable save manager, so both use one folder.
    static func clean(_ value: String) -> String {
        func swap(_ text: String, _ pattern: String, _ with: String) -> String { text.replacingOccurrences(of: pattern, with: with, options: .regularExpression) }
        var text = value.precomposedStringWithCanonicalMapping
        text = swap(text, "[\\u0000-\\u001F\\u007F\\u200B-\\u200F\\u202A-\\u202E\\u2060\\uFEFF]", "")
        text = swap(text, "[™®©℠]", "")
        text = swap(text, "(?i)\\.app$", "")
        text = swap(text, "\\s*[:：]\\s*", " - ")
        text = swap(text, "\\s*[/\\\\|]\\s*", " - ")
        text = swap(text, "[*?\"“”<>]", "")
        text = swap(text, "\\s+", " ")
        text = swap(text, "(\\s-){2,}", " -")
        text = swap(text, "^[\\s.\\-–—]+|[\\s.\\-–—]+$", "")
        guard text.count > 60 else { return text }
        text = String(text.prefix(60))
        if let space = text.range(of: " ", options: .backwards), text.distance(from: text.startIndex, to: space.lowerBound) > 30 { text = String(text[..<space.lowerBound]) }
        return swap(text, "[\\s.\\-–—]+$", "")
    }
    /// Data folders that end up with the same name are told apart, as in the script.
    static func named(_ games: [StrataSaveGame]) -> [StrataSaveGame] {
        var result = games, counts: [String: Int] = [:], seen: Set<String> = []
        for game in games { counts[safe(game.name), default: 0] += 1 }
        for index in result.indices {
            let game = result[index]
            if counts[safe(game.name), default: 0] > 1 {
                let own = clean(game.rawName)
                result[index].name = game.name + " - " + (own.isEmpty ? game.folder : own)
            }
            if seen.contains(safe(result[index].name)) { result[index].name += " " + String(game.folder.prefix(6)) }
            seen.insert(safe(result[index].name))
        }
        return result
    }
}

/// The files that make up a save, and nothing else of the game's data.
enum StrataSaveFiles {
    struct File: Equatable { var path: String; var size: Int64; var modified: Int64; var created: Int64 }
    static let standard = ["documents/save", "data/documents/save"]
    private static let excludedPaths: Set<String> = ["documents/env.txt", "data/documents/env.txt"]
    private static let info = "lccontainerinfo.plist"
    private static var fm: FileManager { .default }

    static func plain(_ path: String) -> String {
        path.replacingOccurrences(of: "\\", with: "/").split(separator: "/").joined(separator: "/").lowercased()
    }
    /// Paths from a backup are only used when they stay inside the game's folder.
    static func usable(_ paths: [String]) -> [String]? {
        let all = paths.map(plain)
        guard !all.isEmpty, all.count <= 20 else { return nil }
        for path in all {
            let parts = path.split(separator: "/")
            guard !parts.isEmpty, !parts.contains(".."), !parts.contains("."), path != info, !parts[0].hasPrefix(".omni") else { return nil }
        }
        // One inside another would be moved twice.
        return all.filter { path in !all.contains { $0 != path && path.hasPrefix($0 + "/") } }
    }
    static func excluded(_ path: String, folder: Bool) -> Bool {
        let path = plain(path)
        return excludedPaths.contains(path) || (folder && path.split(separator: "/").last == "tmp")
    }
    private static func type(_ url: URL) throws -> FileAttributeType? { try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType }

    /// Where the save paths really are, whatever their letter case.
    static func roots(_ base: URL, _ include: [String]) throws -> [String] {
        var found: [String] = []
        for path in include {
            var here = [""]
            for part in path.split(separator: "/") {
                var next: [String] = []
                for folder in here {
                    let url = folder.isEmpty ? base : base.appendingPathComponent(folder)
                    guard fm.fileExists(atPath: url.path), try type(url) == .typeDirectory else { continue }
                    for name in try fm.contentsOfDirectory(atPath: url.path) where name.lowercased() == part { next.append(folder.isEmpty ? name : folder + "/" + name) }
                }
                here = next
            }
            for root in here where !root.isEmpty && !found.contains(root) { found.append(root) }
        }
        return found.sorted()
    }
    /// Every file below the save paths. A file that can't be read is an error, never a gap.
    static func list(_ base: URL, _ roots: [String], skipped: ((String) -> Void)? = nil) throws -> [File] {
        var files: [File] = [], count = 0
        func visit(_ path: String, _ depth: Int) throws {
            count += 1
            guard depth < 40, count < 50_000 else { throw StrataSaveError("This save has too many files.") }
            let url = base.appendingPathComponent(path)
            let values = try fm.attributesOfItem(atPath: url.path)
            let kind = values[.type] as? FileAttributeType
            if excluded(path, folder: kind == .typeDirectory) { skipped?(path); return }
            if kind == .typeDirectory {
                for name in try fm.contentsOfDirectory(atPath: url.path) { try visit(path + "/" + name, depth + 1) }
            } else if kind == .typeRegular {
                func time(_ key: FileAttributeKey) -> Int64 { Int64((((values[key] as? Date) ?? Date(timeIntervalSince1970: 0)).timeIntervalSince1970 * 1000).rounded()) }
                let modified = time(.modificationDate), created = time(.creationDate)
                files.append(File(path: path, size: (values[.size] as? NSNumber)?.int64Value ?? 0, modified: modified, created: created > 0 ? created : modified))
            } else { throw StrataSaveError("This save contains a link, which can’t be backed up.") }
        }
        for root in roots { try visit(root, 0) }
        return files.sorted { $0.path < $1.path }
    }
    static func digest(_ data: Data) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        var value: UInt64 = 0xcbf29ce484222325
        for byte in data { value = (value ^ UInt64(byte)) &* 0x100000001b3 }
        return String(value, radix: 16)
        #endif
    }
    static func digest(file: URL) throws -> String {
        #if canImport(CryptoKit)
        let input = try FileHandle(forReadingFrom: file); defer { try? input.close() }
        var hash = SHA256()
        while let data = try input.read(upToCount: 1_048_576), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        return digest(try Data(contentsOf: file))
        #endif
    }
    /// Changes when any file was written, even with the same content.
    static func quick(_ files: [File]) -> String {
        digest(Data(files.map { $0.path + "|" + String($0.size) + "|" + String($0.modified) }.joined(separator: "\n").utf8))
    }
    static func hashes(_ base: URL, _ files: [File]) throws -> [String: String] {
        var result: [String: String] = [:]
        for file in files { result[file.path.precomposedStringWithCanonicalMapping] = try digest(file: base.appendingPathComponent(file.path)) }
        return result
    }
    /// The same on every device that holds the same save.
    static func content(_ hashes: [String: String]) -> String {
        digest(Data(hashes.keys.sorted().map { $0 + "|" + (hashes[$0] ?? "") }.joined(separator: "\n").utf8))
    }
}

struct StrataSaveManifest: Equatable {
    var bundle = "", kind = "", device = "", status = "", source = "", raw = ""
    var created = Date(timeIntervalSince1970: 0)
    /// When the save itself last changed.
    var played: Date?
    var revision: Int?, parent: Int?
    var files = 0
    var bytes: Int64?
    var include: [String]?
    var app = ""
    var content: String?
    var hashes: [String: String] = [:]

    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return formatter
    }()
    static func date(_ text: String?) -> Date? { text.flatMap { formatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } }
    static func text(_ date: Date) -> String { formatter.string(from: date) }
    init?(_ data: Data) {
        guard let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let bundle = value["bundleId"] as? String, let created = Self.date(value["createdAt"] as? String) else { return nil }
        self.bundle = bundle; self.created = created
        kind = value["backupType"] as? String ?? ""; device = value["device"] as? String ?? ""; status = value["status"] as? String ?? ""
        source = value["sourceFolder"] as? String ?? ""; raw = value["rawContainerName"] as? String ?? value["containerName"] as? String ?? ""
        played = Self.date(value["sourceSaveDataTimestamp"] as? String)
        revision = (value["revision"] as? NSNumber)?.intValue; parent = (value["parentRevision"] as? NSNumber)?.intValue
        files = (value["fileCount"] as? NSNumber)?.intValue ?? 0
        bytes = (value["totalSizeKB"] as? NSNumber).map { Int64($0.doubleValue * 1024) }
        include = value["includedRelativePaths"] as? [String]
        app = value["app"] as? String ?? ""; content = value["contentHash"] as? String; hashes = value["fileHashes"] as? [String: String] ?? [:]
    }
    var usable: Bool { status == "SUCCESS" && files > 0 }
    /// Safety copies and exports are history, not the save devices sync.
    var synced: Bool { usable && kind != "pre-restore" && kind != "export" }
}

/// Backs up, compares and restores saves in Games/<game>/Saves/<time>_<device>/Data and Manifest.json. Each backup looks like those of the
/// Scriptable "LiveContainer Save Manager"; its folder, Saves/<game>, is moved over when found. Not thread-safe: used from one queue.
final class StrataSaveStore {
    typealias Files = StrataSaveFiles
    typealias Manifest = StrataSaveManifest
    typealias Game = StrataSaveGame
    struct Backup: Identifiable, Equatable { var url: URL; var manifest: Manifest; var id: String { url.path }; var name: String { url.lastPathComponent } }
    struct Shelf { var url: URL; var backups: [Backup]; var unread: Int; var name: String { url.deletingLastPathComponent().lastPathComponent } }
    /// What this device last had in common with iCloud.
    struct Baseline: Codable, Equatable { var bundle: String; var revision: Int; var backup: String; var quick: String; var content: String; var include: [String]? }
    struct Snapshot { var files: [Files.File]; var hashes: [String: String]; var stage: URL; var roots: [String]; var include: [String] }
    enum State: String { case none, first, same, newer, older, both, choose, missing, waiting }
    struct Local: Equatable {
        var files: Int; var bytes: Int64; var changed: Date; var quick: String
        var born: Date
        var span: TimeInterval
    }
    struct Report { var state: State; var local: Local?; var latest: Backup?; var backups: [Backup]; var hint = "" }

    static let folder = "Saves"
    /// The folder of all games, and where saves were before.
    let root: URL, old: URL?, state: URL, device: String
    var now: () -> Date = { Date() }
    private var fm: FileManager { .default }
    private var read: [String: Manifest] = [:]

    init(root: URL, state: URL, device: String, old: URL? = nil) throws {
        self.root = root; self.old = old; self.state = state; self.device = StrataSaveGame.safe(device)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
    }

    // MARK: Files in iCloud

    private func coordinated<T>(reading url: URL, _ work: (URL) throws -> T) throws -> T {
        #if canImport(Darwin)
        // Asks iCloud for the file if it isn't on this device.
        try? fm.startDownloadingUbiquitousItem(at: url)
        var problem: NSError?, result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { real in result = Result { try work(real) } }
        if let problem { throw problem }
        guard let result else { throw StrataSaveError("iCloud didn’t hand over the file.") }
        return try result.get()
        #else
        return try work(url)
        #endif
    }
    private func coordinated(writing url: URL, deleting: Bool = false, _ work: (URL) throws -> Void) throws {
        #if canImport(Darwin)
        var problem: NSError?, result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: deleting ? .forDeleting : [], error: &problem) { real in result = Result { try work(real) } }
        if let problem { throw problem }
        guard let result else { throw StrataSaveError("iCloud didn’t accept the file.") }
        try result.get()
        #else
        try work(url)
        #endif
    }
    /// Files not on this device can be listed as ".name.icloud".
    static func realName(_ name: String) -> String {
        name.hasPrefix(".") && name.hasSuffix(".icloud") && name.count > 8 ? String(name.dropFirst().dropLast(7)) : name
    }
    private func names(_ url: URL) throws -> [String] { Array(Set(try fm.contentsOfDirectory(atPath: url.path).map(Self.realName))).sorted() }
    private func isFolder(_ url: URL) -> Bool { var folder: ObjCBool = false; return fm.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue }

    /// Every game folder in iCloud with its backups, newest first.
    func shelves() throws -> [Shelf] {
        adopt()
        var found: [String: Shelf] = [:]
        // What couldn't be moved yet still counts, under the same game.
        for (base, inner) in [(root, Self.folder), (old, "")] {
            guard let base, isFolder(base) else { continue }
            for name in try names(base) {
                let url = inner.isEmpty ? base.appendingPathComponent(name) : base.appendingPathComponent(name).appendingPathComponent(inner)
                guard isFolder(url) else { continue }
                let more = try shelf(url), known = found[name]
                found[name] = Shelf(url: place(name), backups: Self.sorted((known?.backups ?? []) + more.backups), unread: (known?.unread ?? 0) + more.unread)
            }
        }
        return found.keys.sorted().compactMap { found[$0] }
    }
    private func place(_ name: String) -> URL { root.appendingPathComponent(name).appendingPathComponent(Self.folder) }
    /// Moves finished backups from Saves/<game> to Games/<game>/Saves. Nothing is copied, replaced or deleted; what fails is tried again next time.
    private func adopt() {
        guard let old, isFolder(old), let games = try? names(old) else { return }
        for game in games {
            let from = old.appendingPathComponent(game)
            guard isFolder(from), let backups = try? names(from) else { continue }
            for name in backups {
                let folder = from.appendingPathComponent(name), target = place(game).appendingPathComponent(name)
                guard isFolder(folder), (try? names(folder))?.contains("Manifest.json") == true, !fm.fileExists(atPath: target.path) else { continue }
                guard (try? fm.createDirectory(at: place(game), withIntermediateDirectories: true)) != nil else { continue }
                try? coordinated(writing: folder) { try fm.moveItem(at: $0, to: target) }
                read[folder.path] = nil
            }
            removeEmpty(from)
        }
        removeEmpty(old)
    }
    private func removeEmpty(_ url: URL) {
        guard let left = try? names(url), left.isEmpty else { return }
        try? coordinated(writing: url, deleting: true) { try fm.removeItem(at: $0) }
    }
    private func shelf(_ url: URL) throws -> Shelf {
        var backups: [Backup] = [], unread = 0
        for name in try names(url) {
            let folder = url.appendingPathComponent(name)
            guard isFolder(folder) else { continue }
            if let known = read[folder.path] { backups.append(Backup(url: folder, manifest: known)); continue }
            guard let inside = try? names(folder), inside.contains("Manifest.json") else { continue }
            guard let data = try? coordinated(reading: folder.appendingPathComponent("Manifest.json"), { try Data(contentsOf: $0) }) else { unread += 1; continue }
            guard let manifest = Manifest(data) else { continue }
            read[folder.path] = manifest
            backups.append(Backup(url: folder, manifest: manifest))
        }
        return Shelf(url: url, backups: Self.sorted(backups), unread: unread)
    }
    private static func sorted(_ backups: [Backup]) -> [Backup] { backups.sorted { $0.manifest.created > $1.manifest.created } }
    /// The folder that holds this game's backups, also when it was made under another name or on another device.
    func shelf(for game: Game, in shelves: [Shelf], games: [Game]) -> Shelf? {
        func mine(_ shelf: Shelf) -> Bool { shelf.backups.contains { $0.manifest.bundle == game.bundle } }
        func only(_ shelf: Shelf) -> Shelf { var shelf = shelf; shelf.backups = shelf.backups.filter { $0.manifest.bundle == game.bundle }; return shelf }
        if let exact = shelves.first(where: { $0.name == Game.safe(game.name) }), mine(exact) || (exact.backups.isEmpty && exact.unread > 0) { return only(exact) }
        let others = shelves.filter(mine)
        if let same = others.first(where: { $0.backups.contains { $0.manifest.source == game.folder } }) { return only(same) }
        let twins = games.filter { $0.bundle == game.bundle }
        if twins.count == 1, others.count == 1 { return only(others[0]) }
        let named = others.filter { shelf in shelf.backups.contains { $0.manifest.raw == game.rawName } }
        return named.count == 1 && twins.filter({ $0.rawName == game.rawName }).count == 1 ? only(named[0]) : nil
    }

    // MARK: This device

    private func baselineFile(_ game: Game) -> URL { state.appendingPathComponent(Game.safe(game.folder) + ".json") }
    func baseline(_ game: Game) -> Baseline? {
        guard let data = try? Data(contentsOf: baselineFile(game)), let value = try? JSONDecoder().decode(Baseline.self, from: data), value.bundle == game.bundle else { return nil }
        return value
    }
    private func remember(_ game: Game, _ backup: Backup, quick: String, content: String) throws {
        let value = Baseline(bundle: game.bundle, revision: backup.manifest.revision ?? 0, backup: backup.name, quick: quick, content: content, include: Self.include(backup))
        try JSONEncoder().encode(value).write(to: baselineFile(game), options: .atomic)
    }
    /// The save paths used by this game's newest backup, or the usual ones.
    static func include(_ latest: Backup?) -> [String] { latest?.manifest.include.flatMap(Files.usable) ?? Files.standard }
    func files(_ game: Game, _ include: [String]) throws -> [Files.File] { try Files.list(game.url, try Files.roots(game.url, include)) }
    static func local(_ files: [Files.File]) -> Local? {
        guard let last = files.map({ $0.modified }).max(), let first = files.map({ $0.modified }).min(), let born = files.map({ $0.created }).min() else { return nil }
        func date(_ value: Int64) -> Date { Date(timeIntervalSince1970: Double(value) / 1000) }
        return Local(files: files.count, bytes: files.reduce(0) { $0 + $1.size }, changed: date(last), quick: Files.quick(files), born: date(min(born, first)), span: Double(last - first) / 1000)
    }
    /// Whether the save changed since the last backup or restore, without looking in iCloud.
    func changed(_ game: Game) throws -> Bool {
        guard let baseline = baseline(game) else { return false }
        let files = try files(game, baseline.include ?? Files.standard)
        return !files.isEmpty && Files.quick(files) != baseline.quick
    }

    // MARK: Which save is newer

    func report(_ game: Game, shelves: [Shelf], games: [Game]) throws -> Report {
        let shelf = shelf(for: game, in: shelves, games: games)
        let backups = shelf?.backups ?? []
        let latest = backups.filter { $0.manifest.synced }.max {
            ($0.manifest.revision ?? 0, $0.manifest.created) < ($1.manifest.revision ?? 0, $1.manifest.created)
        }
        let files = try files(game, Self.include(latest))
        let local = Self.local(files)
        func result(_ state: State, _ hint: String = "") -> Report { Report(state: state, local: local, latest: latest, backups: backups, hint: hint) }
        if let shelf, shelf.unread > 0 { return result(.waiting) }
        let baseline = baseline(game)
        guard let latest else { return result(local == nil ? .none : baseline == nil ? .first : .missing) }
        guard let local else { return result(.older) }
        let theirs = latest.manifest
        // Backups made by the script carry no content hash: there the time, the number of files and the size tell.
        let sameTime = theirs.content == nil && Self.matches(local, theirs)

        if let baseline, let revision = theirs.revision {
            if revision < baseline.revision { return result(.missing) }
            var mine = local.quick != baseline.quick
            // Written again with the same content is not a change.
            if mine, Files.content(try Files.hashes(game.url, files)) == baseline.content { mine = false }
            let moved = latest.name != baseline.backup
            // Two devices went on from the same save: neither simply follows the other.
            let apart = moved && theirs.parent.map({ $0 < baseline.revision }) ?? true
            if !moved { return result(mine ? .newer : .same) }
            if theirs.content != nil, theirs.content == Files.content(try Files.hashes(game.url, files)) { try? remember(game, latest, quick: local.quick, content: theirs.content ?? ""); return result(.same) }
            if sameTime { try? remember(game, latest, quick: local.quick, content: Files.content(try Files.hashes(game.url, files))); return result(.same) }
            return result(mine || apart ? .both : .older)
        }
        // Never synced here: the same save is recognised by its content, or by its time for backups made by the script.
        let content = Files.content(try Files.hashes(game.url, files))
        if theirs.revision != nil, theirs.content == content || sameTime {
            try? remember(game, latest, quick: local.quick, content: content)
            return result(.same)
        }
        return result(.choose, Self.advice(local, theirs, now: now()))
    }
    private static func matches(_ local: Local, _ theirs: Manifest) -> Bool {
        guard theirs.files == local.files, let played = theirs.played, abs(played.timeIntervalSince(local.changed)) <= 2 else { return false }
        // Sizes are written in whole kilobytes.
        guard let bytes = theirs.bytes else { return true }
        return abs(bytes - local.bytes) <= Int64(local.files + 1) * 1024
    }
    /// A brand-new save next to a long one in iCloud is easy to tell; anything else is left to the person.
    static func advice(_ local: Local, _ theirs: Manifest, now: Date) -> String {
        var score = 0
        let hours = now.timeIntervalSince(local.born) / 3600
        if hours < 24 { score += 2 } else if hours < 168 { score += 1 } else if hours > 720 { score -= 2 }
        if local.files >= 2 { if local.span < 600 { score += 1 } else if local.span > 86_400 { score -= 2 } }
        if let bytes = theirs.bytes, bytes > 0 {
            let ratio = Double(local.bytes) / Double(bytes)
            if ratio < 0.5 { score += 2 } else if ratio < 0.9 { score += 1 } else if ratio > 1.5 { score -= 2 } else if ratio > 1.1 { score -= 1 }
        }
        if local.files < theirs.files { score += 1 } else if local.files > theirs.files { score -= 1 }
        return score >= 3 ? "The save on this device looks new." : score <= -3 ? "The save on this device looks like real progress." : ""
    }

    // MARK: Backing up

    /// Copies the save aside. Quick, so the game is locked only for a moment.
    func snapshot(_ game: Game, include: [String]) throws -> Snapshot {
        let roots = try Files.roots(game.url, include), files = try Files.list(game.url, roots)
        let stage = state.appendingPathComponent("work-" + UUID().uuidString)
        do {
            for file in files { try copy(game.url.appendingPathComponent(file.path), stage.appendingPathComponent(file.path)) }
            let after = try Files.list(game.url, roots)
            guard after == files else { throw StrataSaveError("The save changed while it was copied. Close the game and try again.") }
            return Snapshot(files: files, hashes: try Files.hashes(stage, files), stage: stage, roots: roots, include: include)
        } catch { try? fm.removeItem(at: stage); throw error }
    }
    private func copy(_ from: URL, _ to: URL) throws {
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: from, to: to)
    }
    func discard(_ snapshot: Snapshot) { try? fm.removeItem(at: snapshot.stage) }
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"; return formatter
    }()
    private var pending: URL { state.appendingPathComponent("unfinished.txt") }

    /// Puts a copied save in iCloud. The manifest goes last, so a cut-off backup is never offered.
    @discardableResult func store(_ snapshot: Snapshot, of game: Game, kind: String, shelves: [Shelf], games: [Game]) throws -> Backup {
        guard !snapshot.files.isEmpty else { throw StrataSaveError("This game has no save yet.") }
        var known = shelf(for: game, in: shelves, games: games)
        if known == nil {
            var name = Game.safe(game.name)
            if let taken = shelves.first(where: { $0.name.lowercased() == name.lowercased() }), !taken.backups.isEmpty || taken.unread > 0 { name += " (" + Game.safe(game.bundle) + ")" }
            known = Shelf(url: place(name), backups: [], unread: 0)
        }
        guard let shelf = known else { throw StrataSaveError("No folder for this game.") }
        let syncs = kind != "pre-restore", before = baseline(game), date = now()
        let highest = shelf.backups.filter { $0.manifest.kind != "pre-restore" && $0.manifest.kind != "export" }.compactMap { $0.manifest.revision }.max() ?? 0
        let revision = max(highest, before?.revision ?? 0) + 1
        try fm.createDirectory(at: shelf.url, withIntermediateDirectories: true)
        let base = Self.stamp.string(from: date) + "_SGT_" + device
        var name = base, number = 2
        while fm.fileExists(atPath: shelf.url.appendingPathComponent(name).path) { name = base + "_\(number)"; number += 1 }
        let folder = shelf.url.appendingPathComponent(name)
        let last = snapshot.files.map { $0.modified }.max() ?? 0
        let values: [String: Any] = [
            "app": "Omni", "version": "Omni", "bundleId": game.bundle, "containerName": game.name, "rawContainerName": game.rawName, "sourceFolder": game.folder,
            "backupType": kind, "device": device, "createdAt": Manifest.text(date), "createdAtSGT": Self.stamp.string(from: date).replacingOccurrences(of: "_", with: " ") + " SGT",
            "sourceSaveDataTimestamp": Manifest.text(Date(timeIntervalSince1970: Double(last) / 1000)),
            "revision": syncs ? revision : NSNull(), "parentRevision": syncs ? before.map { $0.revision as Any } ?? NSNull() : NSNull(),
            "contentSignature": Files.quick(snapshot.files), "contentHash": Files.content(snapshot.hashes), "fileHashes": snapshot.hashes,
            "totalSizeKB": Int((Double(snapshot.files.reduce(0) { $0 + $1.size }) / 1024).rounded()),
            "files": snapshot.files.prefix(300).map { ["p": $0.path, "kb": (Double($0.size) / 1024 * 100).rounded() / 100] as [String: Any] },
            "fileCount": snapshot.files.count, "includedRelativePaths": snapshot.include, "excludedRelativePaths": ["documents/env.txt", "data/documents/env.txt"],
            "excludedFolders": ["tmp"], "warningCount": 0, "warnings": [String](), "status": "SUCCESS"]
        let text = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])
        guard let manifest = Manifest(text) else { throw StrataSaveError("The backup’s description couldn’t be written.") }
        try? Data(folder.path.utf8).write(to: pending, options: .atomic)
        do {
            try coordinated(writing: folder) { folder in
                let data = folder.appendingPathComponent("Data")
                for file in snapshot.files { try copy(snapshot.stage.appendingPathComponent(file.path), data.appendingPathComponent(file.path)) }
                for file in snapshot.files {
                    let size = (try fm.attributesOfItem(atPath: data.appendingPathComponent(file.path).path)[.size] as? NSNumber)?.int64Value
                    guard size == file.size else { throw StrataSaveError("A file wasn’t copied completely. Check your iCloud storage.") }
                }
                try text.write(to: folder.appendingPathComponent("Manifest.json"), options: .atomic)
            }
        } catch {
            try? fm.removeItem(at: folder); try? fm.removeItem(at: pending)
            throw error
        }
        try? fm.removeItem(at: pending)
        read[folder.path] = manifest
        let backup = Backup(url: folder, manifest: manifest)
        if syncs { try remember(game, backup, quick: Files.quick(snapshot.files), content: Files.content(snapshot.hashes)) }
        return backup
    }
    /// Removes only what an interrupted backup or restore of this device left behind.
    func tidy(_ games: [Game]) {
        if let data = try? Data(contentsOf: pending) {
            let folder = URL(fileURLWithPath: String(decoding: data, as: UTF8.self))
            if inside(folder), isFolder(folder), let left = try? names(folder), !left.contains("Manifest.json") { try? fm.removeItem(at: folder) }
            try? fm.removeItem(at: pending)
        }
        for name in (try? fm.contentsOfDirectory(atPath: state.path)) ?? [] where name.hasPrefix("work-") { try? fm.removeItem(at: state.appendingPathComponent(name)) }
    }
    private func inside(_ folder: URL) -> Bool {
        let shelf = folder.deletingLastPathComponent(), game = shelf.deletingLastPathComponent()
        if let old, game.standardizedFileURL.path == old.standardizedFileURL.path { return true }
        return shelf.lastPathComponent == Self.folder && game.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path
    }
    /// All its backups, and the folder when nothing else is in it.
    func delete(_ shelf: Shelf) throws {
        for backup in shelf.backups { try delete(backup) }
        guard inside(shelf.url.appendingPathComponent("x")) else { return }
        removeEmpty(shelf.url); removeEmpty(shelf.url.deletingLastPathComponent())
    }
    func delete(_ backup: Backup) throws {
        guard inside(backup.url) else { throw StrataSaveError("This isn’t a backup.") }
        try coordinated(writing: backup.url, deleting: true) { try fm.removeItem(at: $0) }
        read[backup.url.path] = nil
    }
    /// Keeps the newest automatic and safety copies made by Omni. Backups made by hand or by the script are never touched.
    func prune(_ backups: [Backup], keep: Int = 10) {
        for kind in ["auto", "pre-restore"] {
            let own = Self.sorted(backups.filter { $0.manifest.app == "Omni" && $0.manifest.kind == kind })
            for old in own.dropFirst(keep) { try? delete(old) }
        }
    }

    /// The older backups that can go once the newest one is proven good, or none when it isn't clear which one that is.
    func outdated(_ report: Report) -> [Backup] {
        guard let latest = report.latest, [.same, .newer, .older].contains(report.state) else { return [] }
        // A later backup with a lower number comes from a device that went its own way.
        guard !report.backups.contains(where: { $0.manifest.synced && $0.manifest.created > latest.manifest.created }) else { return [] }
        return report.backups.filter { backup in
            // The save replaced by a restore can still be brought back for a day.
            backup.id != latest.id && !(backup.manifest.kind == "pre-restore" && backup.manifest.usable && now().timeIntervalSince(backup.manifest.created) < 86_400)
        }
    }
    /// Keeps only the newest backup. It is read back from iCloud and checked file by file first; if anything is off, nothing is deleted.
    @discardableResult func keepLatest(_ game: Game, _ report: Report) throws -> Int {
        let old = outdated(report)
        guard !old.isEmpty, let latest = report.latest else { return 0 }
        discard(try fetch(latest, for: game))
        guard try uploaded(latest.url) else { return 0 }
        for backup in old { try delete(backup) }
        return old.count
    }
    /// Until iCloud has it, the newest backup exists only on this device, so the older ones stay.
    private func uploaded(_ folder: URL) throws -> Bool {
        #if canImport(Darwin)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey]
        guard let files = fm.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return false }
        for case let file as URL in files {
            let values = try file.resourceValues(forKeys: keys)
            if values.isRegularFile == true, values.isUbiquitousItem == true, values.ubiquitousItemIsUploaded != true { return false }
        }
        #endif
        return true
    }

    // MARK: Restoring

    /// Brings a backup onto this device and checks every file. Nothing of the game is touched yet.
    func fetch(_ backup: Backup, for game: Game) throws -> Snapshot {
        let manifest = backup.manifest
        guard manifest.bundle == game.bundle else { throw StrataSaveError("This backup belongs to another game.") }
        guard manifest.usable else { throw StrataSaveError("This backup is incomplete.") }
        guard let include = manifest.include == nil ? Files.standard : manifest.include.flatMap(Files.usable) else { throw StrataSaveError("This backup covers more than the save. Restore it with the script.") }
        let data = backup.url.appendingPathComponent("Data"), stage = state.appendingPathComponent("work-" + UUID().uuidString)
        func visit(_ path: String) throws {
            for name in try names(path.isEmpty ? data : data.appendingPathComponent(path)) {
                guard name != "..", !name.contains("/") else { throw StrataSaveError("This backup is damaged.") }
                let next = path.isEmpty ? name : path + "/" + name, url = data.appendingPathComponent(next), folder = isFolder(url)
                if Files.excluded(next, folder: folder) { continue }
                if folder { try visit(next); continue }
                let plain = Files.plain(next)
                guard include.contains(where: { plain == $0 || plain.hasPrefix($0 + "/") }) else { continue }
                try coordinated(reading: url) { try copy($0, stage.appendingPathComponent(next)) }
            }
        }
        do {
            guard isFolder(data) else { throw StrataSaveError("This backup is still downloading from iCloud. Try again soon.") }
            try fm.createDirectory(at: stage, withIntermediateDirectories: true)
            try visit("")
            let roots = try Files.roots(stage, include), files = try Files.list(stage, roots)
            guard files.count == manifest.files else { throw StrataSaveError("Only \(files.count) of \(manifest.files) files arrived from iCloud. Nothing was changed; try again soon.") }
            let hashes = try Files.hashes(stage, files)
            guard manifest.hashes.isEmpty || manifest.hashes == hashes else { throw StrataSaveError("This backup is damaged or still downloading. Nothing was changed.") }
            return Snapshot(files: files, hashes: hashes, stage: stage, roots: roots, include: include)
        } catch { try? fm.removeItem(at: stage); throw error }
    }
    private struct Plan: Codable { var old: [String]; var new: [String] }
    private func journal(_ game: Game) -> URL { game.url.appendingPathComponent(".omni-restore") }

    /// Swaps the save for a fetched one by renaming, and undoes everything if any step fails.
    func replace(_ game: Game, with fetched: Snapshot, from backup: Backup) throws {
        try recover(game)
        let journal = journal(game), old = journal.appendingPathComponent("old"), new = journal.appendingPathComponent("new")
        let current = try Files.roots(game.url, fetched.include)
        do {
            try fm.createDirectory(at: old, withIntermediateDirectories: true)
            for file in fetched.files { try copy(fetched.stage.appendingPathComponent(file.path), new.appendingPathComponent(file.path)) }
            // What backups leave out stays with the game.
            var kept: [String] = []
            _ = try Files.list(game.url, current) { kept.append($0) }
            for path in kept where !fm.fileExists(atPath: new.appendingPathComponent(path).path) { try copy(game.url.appendingPathComponent(path), new.appendingPathComponent(path)) }
            let roots = try Files.roots(new, fetched.include)
            try JSONEncoder().encode(Plan(old: current, new: roots)).write(to: journal.appendingPathComponent("plan.json"), options: .atomic)
            for root in current { try move(game.url.appendingPathComponent(root), old.appendingPathComponent(root)) }
            for root in roots { try move(new.appendingPathComponent(root), game.url.appendingPathComponent(root)) }
            let now = try files(game, fetched.include)
            guard now.map({ $0.path }) == fetched.files.map({ $0.path }), try Files.hashes(game.url, now) == fetched.hashes else { throw StrataSaveError("The restored save didn’t match the backup.") }
        } catch {
            try recover(game)
            throw error
        }
        // From here on the new save counts.
        let done = game.url.appendingPathComponent(".omni-done-" + UUID().uuidString)
        do { try fm.moveItem(at: journal, to: done) } catch { try recover(game); throw error }
        try? fm.removeItem(at: done)
        let files = try files(game, fetched.include)
        if backup.manifest.synced, backup.manifest.revision != nil { try remember(game, backup, quick: Files.quick(files), content: Files.content(fetched.hashes)) }
    }
    private func move(_ from: URL, _ to: URL) throws {
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: from, to: to)
    }
    func interrupted(_ game: Game) -> Bool { fm.fileExists(atPath: journal(game).path) }
    /// Puts the previous save back if a restore was cut off, for example by a crash.
    func recover(_ game: Game) throws {
        for name in (try? fm.contentsOfDirectory(atPath: game.url.path)) ?? [] where name.hasPrefix(".omni-done-") { try? fm.removeItem(at: game.url.appendingPathComponent(name)) }
        let journal = journal(game)
        guard fm.fileExists(atPath: journal.path) else { return }
        if let data = try? Data(contentsOf: journal.appendingPathComponent("plan.json")) {
            let plan = try JSONDecoder().decode(Plan.self, from: data)
            for root in plan.new where !plan.old.contains(root) {
                let place = game.url.appendingPathComponent(root)
                if !fm.fileExists(atPath: journal.appendingPathComponent("new/" + root).path), fm.fileExists(atPath: place.path) { try fm.removeItem(at: place) }
            }
            for root in plan.old {
                let saved = journal.appendingPathComponent("old/" + root), place = game.url.appendingPathComponent(root)
                guard fm.fileExists(atPath: saved.path) else { continue }
                if fm.fileExists(atPath: place.path) { try fm.removeItem(at: place) }
                try move(saved, place)
            }
        }
        try fm.removeItem(at: journal)
    }
}
