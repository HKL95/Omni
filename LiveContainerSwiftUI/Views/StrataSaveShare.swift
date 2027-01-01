import Foundation

/// One game's save as a folder that can be handed to someone: `manifest.json` and the files under `files/`.
/// Pure apart from StrataSaveStore's file rules, so Tests/save-share-tests compiles it with that alone.
enum StrataSaveShare {
    static let ending = "omnisave"
    static let mostBytes: Int64 = 500_000_000
    /// Game data, not saves: never put in a shared save.
    private static let big: Set<String> = ["romfs", "mods", "msl", "pso", "aoc", "temp", "tmp", "cheats", "caches"]

    struct Manifest: Codable, Equatable { var omnisave = 1; var bundle: String; var name: String; var roots: [String] }
    private static var fm: FileManager { .default }

    /// The folders of a game that hold its save.
    static func roots(_ base: URL) throws -> [String] {
        var wanted = StrataSaveFiles.standard
        for name in (try? fm.contentsOfDirectory(atPath: base.appendingPathComponent("Documents/games").path)) ?? [] where !name.hasPrefix(".") {
            wanted.append("documents/games/" + name.lowercased() + "/save")
        }
        let found = try StrataSaveFiles.roots(base, wanted)
        return found.isEmpty ? try StrataSaveFiles.roots(base, ["documents", "library/preferences"]) : found
    }

    private static func files(_ base: URL, _ path: String, into list: inout [String], bytes: inout Int64) throws {
        let url = base.appendingPathComponent(path), values = try fm.attributesOfItem(atPath: url.path)
        let kind = values[.type] as? FileAttributeType, name = url.lastPathComponent.lowercased()
        if kind == .typeDirectory {
            if big.contains(name) { return }
            for next in try fm.contentsOfDirectory(atPath: url.path).sorted() { try files(base, path + "/" + next, into: &list, bytes: &bytes) }
        } else if kind == .typeRegular, name != "romfs.img", name != "env.txt", name != "log.txt" {
            bytes += (values[.size] as? NSNumber)?.int64Value ?? 0
            list.append(path)
            if bytes > mostBytes || list.count > 20_000 { throw StrataSaveError("This save is too large to share.") }
        }
    }

    /// Writes the save of the game folder `base` into the empty folder `out`.
    static func write(_ base: URL, bundle: String, name: String, to out: URL) throws {
        let roots = try roots(base)
        var list: [String] = [], bytes: Int64 = 0
        for root in roots { try files(base, root, into: &list, bytes: &bytes) }
        guard !list.isEmpty else { throw StrataSaveError("This game has no save yet.") }
        for path in list {
            let destination = out.appendingPathComponent("files/" + path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: base.appendingPathComponent(path), to: destination)
        }
        try JSONEncoder().encode(Manifest(bundle: bundle, name: name, roots: roots)).write(to: out.appendingPathComponent("manifest.json"))
    }

    /// The folder holding manifest.json in an unpacked file: itself, or one folder down.
    static func read(_ folder: URL) -> (Manifest, URL)? {
        let inside = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).map { folder.appendingPathComponent($0) }
        for place in [folder] + inside {
            if let data = try? Data(contentsOf: place.appendingPathComponent("manifest.json")), let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.omnisave == 1 {
                return (manifest, place)
            }
        }
        return nil
    }

    /// Replaces the game's save with the received one. What was there is moved to `safety` first, and put back if anything fails.
    static func apply(_ folder: URL, _ manifest: Manifest, to base: URL, safety: URL) throws {
        guard let wanted = StrataSaveFiles.usable(manifest.roots) else { throw StrataSaveError("This file isn’t a usable save.") }
        let source = folder.appendingPathComponent("files")
        let incoming = try StrataSaveFiles.roots(source, wanted)
        var list: [String] = [], bytes: Int64 = 0
        for root in incoming { try files(source, root, into: &list, bytes: &bytes) }
        guard !list.isEmpty else { throw StrataSaveError("This file holds no save.") }
        var replaced: [(String, Bool)] = []
        do {
            for path in list {
                let destination = base.appendingPathComponent(path), existed = fm.fileExists(atPath: destination.path)
                if existed {
                    let kept = safety.appendingPathComponent(path)
                    try fm.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(at: destination, to: kept)
                }
                replaced.append((path, existed))
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source.appendingPathComponent(path), to: destination)
            }
        } catch {
            for (path, existed) in replaced.reversed() {
                try? fm.removeItem(at: base.appendingPathComponent(path))
                if existed { try? fm.moveItem(at: safety.appendingPathComponent(path), to: base.appendingPathComponent(path)) }
            }
            throw error
        }
    }
}
