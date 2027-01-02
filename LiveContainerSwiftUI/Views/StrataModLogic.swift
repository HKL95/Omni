import Foundation

/// Working out what a downloaded mod is and where its files go. Pure (no app types), so Tests/mod-tests compiles it alone.
///
/// NX2Apple games (nxnative) read game files from `Documents/games/<title ID>/mods/<mod>/romfs` and Atmosphere cheat files
/// from `Documents/games/<title ID>/cheats/<build ID>.txt`. Other games only have their own files, which a mod replaces.
enum StrataModLogic {
    struct Game: Equatable {
        var nx = false
        var titleID = ""
        var buildID = ""
        /// Paths of the game's own files, "app/…" in the app and "data/…" in its data folder. Only needed when `nx` is false.
        var files: [String] = []
    }
    struct Copy: Equatable { var source: String; var destination: String }
    /// One switchable part of a package.
    struct Part: Equatable {
        enum Kind: String, Codable { case gameFiles, cheats, replace }
        var kind: Kind
        var name: String
        var copies: [Copy]
    }
    struct Plan: Equatable {
        var parts: [Part] = []
        /// What was left out, and why, in plain words.
        var notes: [String] = []
        var isEmpty: Bool { parts.isEmpty }
    }

    static func safeName(_ text: String) -> String {
        let kept = String(text.map { $0.isLetter || $0.isNumber || " -_()".contains($0) ? $0 : "-" }).trimmingCharacters(in: .whitespaces)
        return kept.isEmpty ? "Mod" : String(kept.prefix(40))
    }
    static func isHex16(_ text: String) -> Bool { text.count == 16 && text.allSatisfy(\.isHexDigit) }
    static func cheatBuild(_ name: String) -> String? {
        let parts = name.split(separator: ".")
        guard parts.count == 2, parts[1].lowercased() == "txt", isHex16(String(parts[0])) else { return nil }
        return parts[0].uppercased()
    }
    /// Files that are part of a package but never of a mod.
    private static func junk(_ path: String) -> Bool {
        path.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" } || path.lowercased().hasSuffix("/thumbs.db")
    }
    /// A path that stays where it is put.
    static func inside(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    static func plan(_ package: [String], name: String, game: Game) -> Plan {
        let paths = package.filter { inside($0) && !junk($0) }.sorted()
        var plan = Plan()
        let tweaks = paths.filter { $0.lowercased().hasSuffix(".dylib") || $0.lowercased().hasSuffix(".deb") }
        if !tweaks.isEmpty { plan.notes.append("A tweak (.dylib or .deb) goes in Settings › Tweaks, not here.") }
        let rest = paths.filter { !tweaks.contains($0) }
        if game.nx { nx(rest, name: safeName(name), game: game, into: &plan) }
        else { replace(rest, name: safeName(name), game: game, into: &plan) }
        if !game.nx, paths.contains(where: { $0.lowercased().split(separator: "/").contains("romfs") }) {
            plan.notes.insert("This download is made for a Switch game. If this game was made with NX2Apple, tap “It is an NX2Apple game” on its Mods page and add the mod again.", at: 0)
        }
        if plan.isEmpty && !game.nx {
            plan.notes.append("This isn’t an NX2Apple game, so Omni can only swap files that have the same names as the game’s. Mods made for PC or Switch usually don’t.")
        }
        return plan
    }

    private static func nx(_ paths: [String], name: String, game: Game, into plan: inout Plan) {
        var cheats: [Copy] = [], roots: [String: [Copy]] = [:], loose: [String] = []
        var code = false, other = false
        var others: Set<String> = []
        // A game's update has its own ID, 0x800 above the game's.
        let mine = game.titleID.uppercased(), update = UInt64(mine, radix: 16).map { String(format: "%016llX", $0 | 0x800) }
        for path in paths {
            let parts = path.split(separator: "/").map(String.init), lower = parts.map { $0.lowercased() }
            if let at = lower.firstIndex(of: "contents"), at + 1 < parts.count, isHex16(parts[at + 1]), !game.titleID.isEmpty,
               parts[at + 1].uppercased() != mine, parts[at + 1].uppercased() != update { other = true; others.insert(parts[at + 1].uppercased()); continue }
            if let build = cheatBuild(parts[parts.count - 1]) {
                cheats.append(Copy(source: path, destination: build + ".txt"))
                if !game.buildID.isEmpty, build != game.buildID.uppercased() { plan.notes.append("The cheat file \(build) is for another version of the game.") }
            } else if let at = lower.firstIndex(of: "romfs"), at + 1 < parts.count {
                let root = parts[0..<at].joined(separator: "/")
                roots[root, default: []].append(Copy(source: path, destination: parts[(at + 1)...].joined(separator: "/")))
            } else if lower.contains("exefs") || lower.contains("exefs_patches") || lower.last?.hasSuffix(".ips") == true || lower.last?.hasSuffix(".pchtxt") == true {
                code = true
            } else {
                loose.append(path)
            }
        }
        // With no romfs folder anywhere, the folder itself holds the game files, as NX2Apple reads it.
        if roots.isEmpty && cheats.isEmpty && !code {
            var data = loose.filter { !["txt", "md", "url", "html", "pdf", "ini", "json"].contains(($0 as NSString).pathExtension.lowercased()) && !isPicture($0) }
            if data.contains(where: isSave) {
                data.removeAll(where: isSave)
                plan.notes.append("This holds a saved game, not a mod. Omni’s Backup & Saves handles saves; a mod can’t add one.")
            }
            if !data.isEmpty {
                if data.contains(where: { $0.lowercased().split(separator: "/").contains("content") }) {
                    plan.notes.append("This looks made for the Wii U version of the game, so it may do nothing or stop the game. Switch it off if so.")
                }
                let top = wrapper(data.filter { place($0) == nil })
                roots[""] = data.map { Copy(source: $0, destination: place($0) ?? String($0.dropFirst(top.count))) }
            }
        }
        for (root, copies) in roots.sorted(by: { $0.key < $1.key }) {
            // Choices inside one download each become their own mod, named after their folder.
            let folder = root.split(separator: "/").last.map(String.init) ?? ""
            let own = roots.count > 1 && !folder.isEmpty ? safeName(name + " - " + folder) : name
            plan.parts.append(Part(kind: .gameFiles, name: own, copies: copies))
        }
        if !cheats.isEmpty { plan.parts.append(Part(kind: .cheats, name: name, copies: cheats)) }
        if code { plan.notes.append("Code patches (exefs, .ips, .pchtxt) can’t run on iPhone, so they were left out.") }
        if other { plan.notes.append("Files made for another game (ID \(others.sorted().joined(separator: ", "))) were left out. Yours is \(game.titleID).") }
        if plan.isEmpty && !code && !other {
            plan.notes.append(paths.isEmpty ? "The download has no files Omni can read." : "It only has notes or pictures, no game files.")
        }
        if roots.count > 1 { plan.notes.append("This download holds \(roots.count) choices. Switch on only the ones you want.") }
    }

    /// Folder names games keep their files under, so they are part of the path and not just the download's own folder.
    private static let gameFolders: Set<String> = ["actor", "aoc", "audio", "camera", "course", "cubemaptexturedata", "data", "debugdata", "driver", "drivertex", "effect", "effectdata", "event", "font", "item", "kart",
        "layout", "layoutdata", "localizeddata", "mals", "map", "mapobj", "message", "model", "movie", "moviedata", "objectdata", "pack", "physics", "racecommon", "regioneu", "regionjp", "regionus", "region_common", "romfs",
        "shader", "sound", "sounddata", "stage", "stagedata", "stream", "streamingassets", "system", "systemdata", "terrain", "textogo", "texture", "textures", "ui", "voice"]
    /// A loose file's place from the first folder a game would know, or after "content", which is the Wii U's name for
    /// the same root. Nil when there is no such folder.
    static func place(_ path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        if let at = parts.firstIndex(where: { $0.lowercased() == "content" }), at + 1 < parts.count { return parts[(at + 1)...].joined(separator: "/") }
        guard let at = parts.dropLast().firstIndex(where: { gameFolders.contains($0.lowercased()) }) else { return nil }
        return parts[at...].joined(separator: "/")
    }
    /// The folders that files without a known one all share: the download's own.
    static func wrapper(_ paths: [String]) -> String { common(paths) }
    /// Saved games people share on mod sites. The game never reads them from its files.
    static func isSave(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return name.range(of: "^(file[0-9]+\\.bin|sg[0-9]+\\.dat|.*\\.sav|game_data\\.bin|userdata\\.dat|rp[0-9a-f]{10,}\\.dat|ghostlist\\.dat)$", options: .regularExpression) != nil
    }

    static func isPicture(_ path: String) -> Bool { ["jpg", "jpeg", "png", "gif", "webp"].contains((path as NSString).pathExtension.lowercased()) }

    /// The folders every path shares, with the closing slash.
    static func common(_ paths: [String]) -> String {
        var shared = paths.first.map { Array($0.split(separator: "/").dropLast()) } ?? []
        for path in paths {
            let folders = path.split(separator: "/").dropLast()
            var n = 0
            while n < shared.count, n < folders.count, shared[n] == folders[folders.startIndex + n] { n += 1 }
            shared = Array(shared.prefix(n))
        }
        return shared.isEmpty ? "" : shared.joined(separator: "/") + "/"
    }

    /// Files that a replacement never touches: changing them stops the game from opening.
    static func protected(_ path: String) -> Bool {
        let lower = path.lowercased(), parts = lower.split(separator: "/")
        return parts.contains("_codesignature") || parts.contains("sc_info") || parts.last == "info.plist" || parts.last == "embedded.mobileprovision" || parts.last == "lccontainerinfo.plist" || parts.last == "lcappinfo.plist"
    }

    private static func replace(_ paths: [String], name: String, game: Game, into plan: inout Plan) {
        var byName: [String: [String]] = [:]
        for file in game.files where !protected(file) { byName[(file as NSString).lastPathComponent.lowercased(), default: []].append(file) }
        var copies: [Copy] = [], unsure = 0, unknown = 0, taken = Set<String>()
        for path in paths {
            // A mod laid out as the iPhone or iPad keeps the game says exactly where each file goes, new ones too.
            if let place = device(path) {
                if !protected(place), taken.insert(place).inserted { copies.append(Copy(source: path, destination: place)) }
                continue
            }
            let parts = path.lowercased().split(separator: "/").map(String.init)
            var found = byName[parts.last ?? ""] ?? []
            if found.isEmpty { unknown += 1; continue }
            // The longest ending of the package's path that the game also has tells files of one name apart.
            var length = 2
            while found.count > 1, length <= parts.count {
                let ending = "/" + parts.suffix(length).joined(separator: "/")
                let closer = found.filter { ("/" + $0.lowercased()).hasSuffix(ending) }
                if closer.isEmpty { break }
                found = closer; length += 1
            }
            guard found.count == 1, taken.insert(found[0]).inserted else { unsure += 1; continue }
            copies.append(Copy(source: path, destination: found[0]))
        }
        if !copies.isEmpty { plan.parts.append(Part(kind: .replace, name: name, copies: copies)) }
        if unsure > 0 { plan.notes.append("\(unsure) file\(unsure == 1 ? "" : "s") could go in more than one place and \(unsure == 1 ? "was" : "were") left out.") }
        if unknown > 0 && !copies.isEmpty { plan.notes.append("\(unknown) file\(unknown == 1 ? "" : "s") with no match in the game \(unknown == 1 ? "was" : "were") left out.") }
    }

    /// "Payload/Game.app/…" or "Game.app/…" lies in the app; "Documents/…" and "Library/…" in its data folder.
    static func device(_ path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        if let at = parts.firstIndex(where: { $0.lowercased().hasSuffix(".app") }), at + 1 < parts.count { return "app/" + parts[(at + 1)...].joined(separator: "/") }
        if let at = parts.firstIndex(where: { ["documents", "library"].contains($0.lowercased()) }), at + 1 < parts.count {
            return "data/" + parts[at].capitalized + "/" + parts[(at + 1)...].joined(separator: "/")
        }
        return nil
    }

    // MARK: Cheats

    struct Cheat: Equatable, Identifiable {
        /// The name the game's `.enabled` file uses: `Name`, or `Name #2` for the second of that name.
        var id: String
        var name: String
    }

    /// The cheats of an Atmosphere cheat file that can be switched: `[Name]` with code under it. `{Name}` is always on.
    static func cheats(_ text: String) -> [Cheat] {
        var result: [Cheat] = [], seen: [String: Int] = [:], name: String?, hasCode = false
        func close() {
            if let name, hasCode {
                seen[name, default: 0] += 1
                let count = seen[name] ?? 1
                result.append(Cheat(id: count == 1 ? name : "\(name) #\(count)", name: name))
            }
            name = nil; hasCode = false
        }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") { close(); name = String(line.dropFirst().dropLast()) }
            else if line.hasPrefix("{") { close() }
            else if line.split(separator: " ").first.map({ $0.count == 8 && $0.allSatisfy(\.isHexDigit) }) == true { hasCode = true }
        }
        close()
        return result
    }

    // MARK: env.txt

    static let overlayKey = "DM_ROMFS_OVERLAY"
    /// A single-game NX2Apple build finds its mods through its env.txt. Every other line is kept. nil: no file is needed.
    static func env(_ old: String?, overlay: String?) -> String? {
        var lines = (old ?? "").components(separatedBy: "\n").filter { !$0.hasPrefix(overlayKey + "=") }
        while lines.last == "" { lines.removeLast() }
        if let overlay { lines.append(overlayKey + "=" + overlay) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n") + "\n"
    }
}
