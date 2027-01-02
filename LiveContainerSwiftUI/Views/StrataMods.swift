import Foundation

struct StrataModError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// One game that can take mods: an app in Omni, or one of the games inside NX2Apple's multi-game app.
struct StrataModTarget: Identifiable, Sendable {
    var id: String
    var name: String
    var bundleID: String
    var bundle: URL
    var container: URL?
    var folder: String?
    var nx = false
    var titleID = ""
    var buildID = ""
    /// The multi-game app reads its mods folder itself; a single game is told where they are by env.txt.
    var shell = false

    var documents: URL? { container?.appendingPathComponent("Documents", isDirectory: true) }
    // Without a known ID a single game still finds its mods: env.txt names the folders.
    var gameFolder: URL? { documents?.appendingPathComponent("games/" + (titleID.isEmpty ? "omni" : titleID), isDirectory: true) }
    var mods: URL? { gameFolder?.appendingPathComponent("mods", isDirectory: true) }
    var cheats: URL? { gameFolder?.appendingPathComponent("cheats", isDirectory: true) }
}

/// A mod as the list shows it.
struct StrataMod: Identifiable, Equatable {
    var id: String
    var name: String
    var on: Bool
    var files: Int
    var replaces: Bool
}

enum StrataMods {
    private static var fm: FileManager { .default }
    static let mostBytes: Int64 = 6_000_000_000

    // MARK: Games

    private static func buildID(_ folder: URL) -> String {
        guard let text = try? String(contentsOf: folder.appendingPathComponent("dm/main.fixups.tsv"), encoding: .utf8) else { return "" }
        for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("#") {
            let words = line.dropFirst().split(whereSeparator: { $0 == " " || $0 == "\t" })
            if words.count >= 2, words[0] == "BUILD_ID", words[1].count >= 16 { return words[1].prefix(16).uppercased() }
        }
        return ""
    }

    @MainActor static func targets(_ apps: [LCAppModel]) -> [StrataModTarget] {
        var result: [StrataModTarget] = []
        for app in apps where !(app.appInfo is StrataPhoneAppInfo) && !(app.appInfo is BuiltInSideStoreAppInfo) && !(app.appInfo is StrataSettingsAppInfo) {
            let path: String? = app.appInfo.bundlePath()
            guard let path else { continue }
            let bundle = URL(fileURLWithPath: path, isDirectory: true)
            let container = app.uiSelectedContainer ?? app.uiContainers.first
            var target = StrataModTarget(id: app.bundleIdentifier, name: app.appInfo.displayName(), bundleID: app.bundleIdentifier, bundle: bundle, container: container?.containerURL, folder: container?.folderName)
            // NX2Apple keeps games inside the app, and ones sent from a Mac in Documents/Frameworks or Documents/Games.
            var inside: [StrataModTarget] = []
            var places = [bundle.appendingPathComponent("Frameworks", isDirectory: true), bundle.appendingPathComponent("Games", isDirectory: true)]
            if let documents = target.documents { places += [documents.appendingPathComponent("Frameworks", isDirectory: true), documents.appendingPathComponent("Games", isDirectory: true)] }
            for place in places {
                for name in ((try? fm.contentsOfDirectory(atPath: place.path)) ?? []).sorted() where !name.hasPrefix(".") {
                    let folder = place.appendingPathComponent(name)
                    guard let data = fm.contents(atPath: folder.appendingPathComponent("game.manifest.json").path),
                          let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let title = manifest["title_id"] as? String, StrataModLogic.isHex16(title),
                          !inside.contains(where: { $0.titleID == title.uppercased() }) else { continue }
                    var one = target
                    one.id = app.bundleIdentifier + "/" + title.uppercased()
                    one.name = (manifest["title"] as? String) ?? (manifest["name"] as? String) ?? app.appInfo.displayName()
                    one.nx = true; one.shell = true; one.titleID = title.uppercased()
                    let code = folder.appendingPathComponent((manifest["framework"] as? String) ?? "")
                    one.buildID = buildID(folder).isEmpty ? buildID(code) : buildID(folder)
                    inside.append(one)
                }
            }
            if !inside.isEmpty { result += inside; continue }
            detect(&target)
            result.append(target)
        }
        return result.sorted { ($0.nx ? 0 : 1, $0.name.lowercased()) < ($1.nx ? 0 : 1, $1.name.lowercased()) }
    }

    /// The IDs of the folders NX2Apple made for its games in Documents/games.
    private static func titleFolders(_ documents: URL?) -> [String] {
        guard let games = documents?.appendingPathComponent("games", isDirectory: true) else { return [] }
        return ((try? fm.contentsOfDirectory(atPath: games.path)) ?? []).filter(StrataModLogic.isHex16).sorted()
    }
    /// A single game: by its ID, its engine's files, its bundle ID, its folders, or because the person says so.
    private static func detect(_ target: inout StrataModTarget) {
        let info = NSDictionary(contentsOf: target.bundle.appendingPathComponent("Info.plist")) as? [String: Any]
        let titles = titleFolders(target.documents)
        let launcher = (fm.contents(atPath: target.bundle.appendingPathComponent("dm/launcher.json").path))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let known = [info?["DMTitleID"] as? String, launcher?["game"] as? String].compactMap { $0 }.first(where: StrataModLogic.isHex16)
        let engine = fm.fileExists(atPath: target.bundle.appendingPathComponent("dm").path) || target.bundleID.hasPrefix("org.nxnative.")
        let said = told[target.bundleID]
        guard known != nil || engine || !titles.isEmpty || said != nil else { return }
        target.nx = true
        target.titleID = (said.flatMap { StrataModLogic.isHex16($0) ? $0 : nil } ?? known ?? (titles.count == 1 ? titles[0] : "")).uppercased()
        target.buildID = buildID(target.bundle)
    }
    /// Games the person marked as made with NX2Apple: bundle ID to title ID, which may be empty.
    static var told: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: "StrataNXGames") as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: "StrataNXGames") }
    }

    /// Whether the game's program knows how to read replacement files from a mods folder.
    static func readsMods(_ target: StrataModTarget) -> Bool {
        let mark = Data("DM_ROMFS_OVERLAY".utf8)
        var places = [target.bundle, target.bundle.appendingPathComponent("Frameworks", isDirectory: true)]
        for name in (try? fm.contentsOfDirectory(atPath: places[1].path)) ?? [] where name.hasSuffix(".framework") { places.append(places[1].appendingPathComponent(name)) }
        for place in places {
            for name in (try? fm.contentsOfDirectory(atPath: place.path)) ?? [] {
                let file = place.appendingPathComponent(name)
                guard isProgram(file), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
                if data.range(of: mark) != nil { return true }
            }
        }
        return false
    }
    static func isProgram(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &folder), !folder.boolValue, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = [UInt8](handle.readData(ofLength: 4))
        return head == [0xcf, 0xfa, 0xed, 0xfe] || head == [0xfe, 0xed, 0xfa, 0xcf] || head == [0xca, 0xfe, 0xba, 0xbe] || head == [0xce, 0xfa, 0xed, 0xfe]
    }

    /// Every file below a folder, as paths from it.
    static func walk(_ root: URL, limit: Int = 200_000) -> [String] {
        guard let all = fm.enumerator(atPath: root.path) else { return [] }
        var files: [String] = []
        while let path = all.nextObject() as? String, files.count < limit {
            if all.fileAttributes?[.type] as? FileAttributeType == .typeRegular { files.append(path) }
        }
        return files
    }

    // MARK: Adding

    /// A package unpacked in a temporary folder, with what Omni would do with it.
    struct Incoming: Identifiable, Sendable {
        let id = UUID()
        var folder: URL
        var name: String
        var plan: StrataModLogic.Plan
        var checks: [StrataModScan.Check] = []
        /// What was in the download, to show when little or nothing can be added.
        var inside: [String] = []
        var blocked: Bool { StrataModScan.level(checks) == .blocked }
    }
    /// What the scan reads: every file's name, size and first bytes.
    private static func scan(_ folder: URL, packed: Int64) -> [StrataModScan.Check] {
        let items = walk(folder).map { path -> StrataModScan.Item in
            let url = folder.appendingPathComponent(path)
            let handle = try? FileHandle(forReadingFrom: url)
            defer { try? handle?.close() }
            let head = [UInt8](handle?.readData(ofLength: 4) ?? Data())
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return StrataModScan.Item(path: path, size: Int64(size), head: head)
        }
        return StrataModScan.scan(items, packed: packed)
    }

    /// `file` is an archive, a folder or a single file the person picked.
    static func open(_ file: URL, for target: StrataModTarget) throws -> Incoming {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let work = fm.temporaryDirectory.appendingPathComponent("mod-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        // Nothing stays behind when it can't be read.
        var kept = false
        defer { if !kept { try? fm.removeItem(at: work) } }
        var folder: ObjCBool = false
        guard fm.fileExists(atPath: file.path, isDirectory: &folder) else { throw StrataModError("Omni can’t read that file.") }
        let unpacked = work.appendingPathComponent("files", isDirectory: true)
        let archive = ["zip", "7z", "rar", "tar", "gz", "xz", "bz2"].contains(file.pathExtension.lowercased())
        if folder.boolValue {
            try fm.copyItem(at: file, to: unpacked)
        } else {
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            if archive {
                guard extractSafely(file.path, unpacked.path, mostBytes) == 0 else { throw StrataModError("That archive couldn’t be opened. It may be damaged, password protected or too large.") }
            } else {
                try fm.copyItem(at: file, to: unpacked.appendingPathComponent(file.lastPathComponent))
            }
        }
        // Many downloads hold another archive, sometimes one per choice.
        unpackWithin(unpacked)
        var game = StrataModLogic.Game()
        game.nx = target.nx; game.titleID = target.titleID; game.buildID = target.buildID
        if !target.nx {
            game.files = walk(target.bundle).map { "app/" + $0 }
            if let container = target.container {
                for part in ["Documents", "Library"] { game.files += walk(container.appendingPathComponent(part)).map { "data/" + part + "/" + $0 } }
            }
        }
        let name = file.deletingPathExtension().lastPathComponent
        var plan = StrataModLogic.plan(walk(unpacked), name: name, game: game)
        if target.nx, plan.parts.contains(where: { $0.kind == .gameFiles }), !readsMods(target) {
            plan.notes.insert("Omni couldn’t find mod support in this build of the game. If the mod changes nothing, build the game again with a newer NX2Apple.", at: 0)
        }
        let packed = archive ? Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) : 0
        kept = true
        let all = walk(unpacked)
        return Incoming(folder: work, name: name, plan: plan, checks: scan(unpacked, packed: packed), inside: all.count > 12 ? Array(all.sorted().prefix(12)) + ["… and \(all.count - 12) more"] : all.sorted())
    }

    private static func unpackWithin(_ root: URL, depth: Int = 0) {
        guard depth < 2 else { return }
        var opened = false
        for path in walk(root) where ["zip", "7z", "rar"].contains((path as NSString).pathExtension.lowercased()) {
            let file = root.appendingPathComponent(path), folder = file.deletingPathExtension()
            guard !fm.fileExists(atPath: folder.path), (try? fm.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { continue }
            // One that won't open stays as it is, and the safety check says so.
            if extractSafely(file.path, folder.path, mostBytes) == 0 { try? fm.removeItem(at: file); opened = true }
            else { try? fm.removeItem(at: folder) }
        }
        if opened { unpackWithin(root, depth: depth + 1) }
    }

    /// Downloads and unpacked copies that were never added. Only call while none is being looked at.
    static func cleanUp() {
        let temporary = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix("mod-") || name.hasPrefix("web-") {
            try? fm.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    private static func free(_ folder: URL, _ name: String) -> String {
        var next = name, number = 2
        while fm.fileExists(atPath: folder.appendingPathComponent(next).path) || fm.fileExists(atPath: folder.appendingPathComponent("." + next).path) {
            next = "\(name) \(number)"; number += 1
        }
        return next
    }
    private static func copy(_ source: URL, to destination: URL) throws {
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.copyItem(at: source, to: destination)
    }

    static func install(_ incoming: Incoming, into target: StrataModTarget) throws {
        defer { try? fm.removeItem(at: incoming.folder) }
        guard !incoming.blocked else { throw StrataModError("The safety check didn’t pass, so nothing was added.") }
        guard target.container != nil else { throw StrataModError("Open the game once first, so it has its own folder.") }
        guard !running(target) else { throw StrataModError("Close " + target.name + " first.") }
        let files = incoming.folder.appendingPathComponent("files", isDirectory: true)
        let choices = incoming.plan.parts.filter { $0.kind == .gameFiles }.count > 1
        for part in incoming.plan.parts {
            switch part.kind {
            case .gameFiles:
                guard let mods = target.mods else { continue }
                let name = free(mods, part.name)
                // Choices arrive switched off (a dot hides a folder from the game).
                let folder = mods.appendingPathComponent((choices ? "." : "") + name).appendingPathComponent("romfs", isDirectory: true)
                for item in part.copies where StrataModLogic.inside(item.destination) { try copy(files.appendingPathComponent(item.source), to: folder.appendingPathComponent(item.destination)) }
            case .cheats:
                guard let cheats = target.cheats else { continue }
                for item in part.copies where StrataModLogic.inside(item.destination) {
                    let place = cheats.appendingPathComponent(item.destination), old = place.appendingPathExtension("old")
                    if fm.fileExists(atPath: place.path), !fm.fileExists(atPath: old.path) { try fm.copyItem(at: place, to: old) }
                    try copy(files.appendingPathComponent(item.source), to: place)
                }
            case .replace:
                let home = store(target).appendingPathComponent(UUID().uuidString, isDirectory: true)
                var entries: [String] = []
                for item in part.copies where StrataModLogic.inside(item.destination) && !StrataModLogic.protected(item.destination) {
                    let source = files.appendingPathComponent(item.source)
                    guard !isProgram(source), let real = real(item.destination, target), !isProgram(real), target.container != nil else { continue }
                    try copy(source, to: home.appendingPathComponent("files/" + item.destination))
                    entries.append(item.destination)
                }
                guard !entries.isEmpty else { throw StrataModError("Nothing in this package can be replaced safely.") }
                try save(Record(name: free(store(target), part.name), on: false, entries: entries), home)
                try set(home.lastPathComponent, on: true, for: target)
            }
        }
    }

    // MARK: Replacement mods

    private struct Record: Codable { var name: String; var on: Bool; var entries: [String] }
    static func store(_ target: StrataModTarget) -> URL {
        LCPath.docPath.appendingPathComponent("Mods/" + StrataPadPackage.safeName(target.bundleID), isDirectory: true)
    }
    private static func record(_ home: URL) -> Record? {
        (try? Data(contentsOf: home.appendingPathComponent("mod.json"))).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }
    private static func save(_ record: Record, _ home: URL) throws {
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: home.appendingPathComponent("mod.json"), options: .atomic)
    }
    private static func real(_ entry: String, _ target: StrataModTarget) -> URL? {
        guard StrataModLogic.inside(entry) else { return nil }
        if entry.hasPrefix("app/") { return target.bundle.appendingPathComponent(String(entry.dropFirst(4))) }
        if entry.hasPrefix("data/") { return target.container?.appendingPathComponent(String(entry.dropFirst(5))) }
        return nil
    }

    // MARK: The list

    static func list(_ target: StrataModTarget) -> [StrataMod] {
        if target.nx {
            guard let mods = target.mods else { return [] }
            return ((try? fm.contentsOfDirectory(atPath: mods.path)) ?? []).compactMap { name in
                var folder: ObjCBool = false
                let url = mods.appendingPathComponent(name)
                guard fm.fileExists(atPath: url.path, isDirectory: &folder), folder.boolValue else { return nil }
                return StrataMod(id: name, name: name.hasPrefix(".") ? String(name.dropFirst()) : name, on: !name.hasPrefix("."), files: walk(url).count, replaces: false)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return ((try? fm.contentsOfDirectory(atPath: store(target).path)) ?? []).compactMap { id in
            record(store(target).appendingPathComponent(id)).map { StrataMod(id: id, name: $0.name, on: $0.on, files: $0.entries.count, replaces: true) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func set(_ id: String, on: Bool, for target: StrataModTarget) throws {
        guard !running(target) else { throw StrataModError("Close " + target.name + " first.") }
        if target.nx {
            guard let mods = target.mods else { return }
            let next = on ? String(id.drop(while: { $0 == "." })) : (id.hasPrefix(".") ? id : "." + id)
            if next != id { try fm.moveItem(at: mods.appendingPathComponent(id), to: mods.appendingPathComponent(next)) }
            return
        }
        let home = store(target).appendingPathComponent(id)
        guard var record = record(home), record.on != on else { return }
        if on {
            for other in (try? fm.contentsOfDirectory(atPath: store(target).path)) ?? [] where other != id {
                if let active = self.record(store(target).appendingPathComponent(other)), active.on, !Set(active.entries).isDisjoint(with: record.entries) {
                    throw StrataModError("“\(active.name)” changes the same files. Switch it off first.")
                }
            }
            // Marked on first, so a switch that fails half way can still be switched off. A kept original is never
            // written over.
            record.on = true
            try save(record, home)
            for entry in record.entries {
                guard let real = real(entry, target) else { continue }
                let original = home.appendingPathComponent("originals/" + entry)
                // A file the game didn't have is simply added, and taken away again later.
                if fm.fileExists(atPath: real.path), !fm.fileExists(atPath: original.path) { try copy(real, to: original) }
                try copy(home.appendingPathComponent("files/" + entry), to: real)
            }
        } else {
            for entry in record.entries {
                guard let real = real(entry, target) else { continue }
                let original = home.appendingPathComponent("originals/" + entry), mine = home.appendingPathComponent("files/" + entry)
                // A file the game has since updated is newer than the original kept here, so it stays.
                guard fm.contentsEqual(atPath: real.path, andPath: mine.path) else { continue }
                if fm.fileExists(atPath: original.path) { try copy(original, to: real) } else { try fm.removeItem(at: real) }
            }
            try? fm.removeItem(at: home.appendingPathComponent("originals"))
        }
        record.on = on
        try save(record, home)
    }

    static func remove(_ mod: StrataMod, from target: StrataModTarget) throws {
        if mod.replaces {
            try set(mod.id, on: false, for: target)
            try fm.removeItem(at: store(target).appendingPathComponent(mod.id))
        } else if let mods = target.mods {
            guard !running(target) else { throw StrataModError("Close " + target.name + " first.") }
            try fm.removeItem(at: mods.appendingPathComponent(mod.id))
        }
    }

    static func running(_ target: StrataModTarget) -> Bool {
        guard let folder = target.folder else { return false }
        return LCSharedUtils.getContainerUsingLCScheme(withFolderName: folder) != nil
    }

    // MARK: Cheats

    struct CheatFile: Identifiable {
        var id: String
        var url: URL
        var cheats: [StrataModLogic.Cheat]
        var on: Set<String>
        var fits: Bool
    }
    static func cheatFiles(_ target: StrataModTarget) -> [CheatFile] {
        guard let folder = target.cheats else { return [] }
        return ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().compactMap { name in
            guard let build = StrataModLogic.cheatBuild(name), let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { return nil }
            let on = (try? String(contentsOf: folder.appendingPathComponent(build + ".enabled"), encoding: .utf8)) ?? ""
            return CheatFile(id: build, url: folder.appendingPathComponent(name), cheats: StrataModLogic.cheats(text),
                             on: Set(on.split(whereSeparator: \.isNewline).map(String.init)), fits: target.buildID.isEmpty || target.buildID == build)
        }
    }
    static func switchCheat(_ cheat: String, on: Bool, in file: CheatFile, of target: StrataModTarget) throws {
        guard let folder = target.cheats else { return }
        var set = file.on
        if on { set.insert(cheat) } else { set.remove(cheat) }
        let text = file.cheats.filter { set.contains($0.id) }.map { $0.id + "\n" }.joined()
        try text.write(to: folder.appendingPathComponent(file.id + ".enabled"), atomically: true, encoding: .utf8)
    }
    /// Codes the person typed or pasted, as the cheat file of this version of the game.
    static func addCheats(_ text: String, to target: StrataModTarget) throws {
        guard let folder = target.cheats, !target.buildID.isEmpty else { throw StrataModError("Omni can’t tell which version of the game this is.") }
        guard !StrataModLogic.cheats(text).isEmpty else { throw StrataModError("No codes found. Each one needs a name in [brackets] with its code lines under it.") }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(target.buildID + ".txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (old.isEmpty ? text : old + "\n" + text).write(to: file, atomically: true, encoding: .utf8)
    }

    // MARK: Before the game starts

    /// A single NX2Apple game learns where its switched-on mods are from env.txt. Nothing happens without a mods folder.
    static func prepare(_ target: StrataModTarget) {
        guard target.nx, !target.shell, let documents = target.documents, let mods = target.mods, fm.fileExists(atPath: mods.path) else { return }
        let names = ((try? fm.contentsOfDirectory(atPath: mods.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let folders = names.map { mods.appendingPathComponent($0 + "/romfs").path }.filter { fm.fileExists(atPath: $0) && !$0.contains(":") }
        let file = documents.appendingPathComponent("env.txt")
        let old = try? String(contentsOf: file, encoding: .utf8)
        let next = StrataModLogic.env(old, overlay: folders.isEmpty ? nil : folders.joined(separator: ":"))
        guard next != old else { return }
        if let next { try? next.write(to: file, atomically: true, encoding: .utf8) } else { try? fm.removeItem(at: file) }
    }
}
