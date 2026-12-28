import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// How game music plays in the launcher.
enum StrataMusic {
    static let automaticKey = "StrataMusicAutomatic", volumeKey = "StrataMusicVolume", lengthKey = "StrataMusicLength", delayKey = "StrataMusicDelay", homeKey = "StrataMusicHome", onlineKey = "StrataMusicOnline"
    private static var store: UserDefaults { LCUtils.appGroupUserDefault }
    static var automatic: Bool { store.object(forKey: automaticKey) as? Bool ?? true }
    /// Asks Apple's music search for the soundtrack of games without music of their own.
    static var online: Bool { store.object(forKey: onlineKey) as? Bool ?? true }
    static var volume: Float { Float(store.object(forKey: volumeKey) as? Double ?? 0.5) }
    /// How much of a track repeats; 0 is all of it.
    static var length: Int { store.object(forKey: lengthKey) as? Int ?? 30 }
    static var delay: Double { store.object(forKey: delayKey) as? Double ?? 0.7 }
    /// What happens once that much has played.
    enum Ending: String, CaseIterable { case again, next, stop }
    static let endingKey = "StrataMusicEnding", shuffleKey = "StrataMusicShuffle", onlineFirstKey = "StrataMusicOnlineFirst"
    static var ending: Ending { Ending(rawValue: store.string(forKey: endingKey) ?? "") ?? .again }
    static var shuffle: Bool { store.bool(forKey: shuffleKey) }
    static var onlineFirst: Bool { store.bool(forKey: onlineFirstKey) }
}

/// The music of each game: the user's own file, a track the user picked from the game, or the one that looks like its theme.
/// A game without music iOS can play gets a preview of its soundtrack from Apple's music search,
/// or else freely licensed music from Openverse. What was found is remembered for good and reused.
@MainActor final class StrataGameSounds: ObservableObject {
    static let shared = StrataGameSounds()
    static let enabledKey = "StrataGamePreviewSounds"
    private static let mapKey = "StrataGamePreviews", choiceKey = "StrataMusicChoices", wordsKey = "StrataMusicWords", removedKey = "StrataMusicRemoved"
    /// Stands for iOS Home itself, which has no selected game.
    static let home = "home:"
    private static let off = "off", auto = "auto", mixed = "shuffle"
    enum Choice: Equatable { case automatic, shuffle, off, file, track(String) }
    private struct Found: Codable { var stamp: String; var tracks: [String]; var date: Double? }
    /// A track found online is kept as "o/title", then its preview's address and its Apple Music number on lines of their own.
    nonisolated private static let onlineMark = "o/"
    @Published private(set) var revision = 0
    private var waiting: Task<Void, Never>?
    private var pressing: Task<Void, Never>?
    private var playing: String?
    /// What the interface on screen wants to hear, and which interface that is.
    private var base: String?
    private var owner: UUID?
    private var hushes: Set<String> = []
    private var apple: StrataAppleMusic { .shared }
    private var found: [String: Found] = [:]
    private var searches: [String: Task<[String], Never>] = [:]
    private var asking: [String: Task<[String]?, Never>] = [:]
    private var map: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: Self.mapKey) as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: Self.mapKey) }
    }
    private var choices: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: Self.choiceKey) as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: Self.choiceKey) }
    }
    private var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds/Games", isDirectory: true)
    }
    /// Next to the music itself, so it is backed up with it.
    private var record: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds/Found Music.json")
    }
    private init() {
        // With Apple Music, songs found online came first; that stays so now that Omni plays them itself.
        let store = LCUtils.appGroupUserDefault
        if store.object(forKey: StrataMusic.onlineFirstKey) == nil, store.bool(forKey: StrataAppleMusic.key) { store.set(true, forKey: StrataMusic.onlineFirstKey) }
        try? FileManager.default.createDirectory(at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("StrataGameMusic.json")
        if !FileManager.default.fileExists(atPath: record.path) { try? FileManager.default.moveItem(at: old, to: record) }
        if let data = try? Data(contentsOf: record), let saved = try? JSONDecoder().decode([String: Found].self, from: data) { found = saved }
    }

    // MARK: The user's own file
    func url(_ key: String) -> URL? {
        guard let name = map[key] else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func set(_ source: URL, for key: String) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let size = (try source.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= 50 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        // Refuse a file that can't be played, instead of staying silent later.
        _ = try AVAudioPlayer(contentsOf: source)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = LiveBoardArtworkFiles.filename(key: key, ext: source.pathExtension.isEmpty ? "m4a" : source.pathExtension)
        try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
        remove(key)
        map[key] = name; choices[key] = nil; revision += 1
    }
    func remove(_ key: String) {
        if let old = map[key] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
        map[key] = nil; revision += 1
    }

    /// Everything about a game that is gone.
    func forget(_ key: String) {
        remove(key); choices[key] = nil
        for name in [Self.wordsKey, Self.removedKey] {
            guard var all = LCUtils.appGroupUserDefault.dictionary(forKey: name), all.removeValue(forKey: key) != nil else { continue }
            LCUtils.appGroupUserDefault.set(all, forKey: name)
        }
        guard found[key] != nil || found["online|" + key] != nil else { return }
        found[key] = nil; found["online|" + key] = nil; write()
    }

    // MARK: The user's own search words, and what they never want to hear again
    private var allRemoved: [String: [String]] { LCUtils.appGroupUserDefault.dictionary(forKey: Self.removedKey) as? [String: [String]] ?? [:] }
    func removed(_ key: String) -> [String] { allRemoved[key] ?? [] }
    /// Stays away from every later search, and is backed up with the settings.
    func discard(_ track: String, for key: String) {
        var all = allRemoved
        all[key] = StrataMusicMatch.kept(all[key] ?? [], without: [track]) + [track]
        LCUtils.appGroupUserDefault.set(all, forKey: Self.removedKey)
        if case .track(let chosen) = choice(key), StrataMusicMatch.same(chosen, track) { choices[key] = Self.auto }
        if playing == key { stop() }
        revision += 1
    }
    func bringBack(_ track: String, for key: String) {
        var all = allRemoved
        all[key] = (all[key] ?? []).filter { $0 != track }
        if all[key]?.isEmpty == true { all[key] = nil }
        LCUtils.appGroupUserDefault.set(all, forKey: Self.removedKey); revision += 1
    }
    /// Nil searches by the game's name.
    func words(_ key: String) -> String? { (LCUtils.appGroupUserDefault.dictionary(forKey: Self.wordsKey) as? [String: String])?[key] }
    func setWords(_ words: String, for key: String) {
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: Self.wordsKey) as? [String: String] ?? [:]
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        all[key] = text.isEmpty ? nil : String(text.prefix(120))
        LCUtils.appGroupUserDefault.set(all, forKey: Self.wordsKey)
        asking[key]?.cancel(); asking[key] = nil; found["online|" + key] = nil; revision += 1
    }
    /// The name the search uses when nothing was typed.
    func searchName(_ key: String) -> String { app(key).map { StrataMusicMatch.core(StrataMusicMatch.tidy(LiveBoardAppCustomization.shared.name($0))) } ?? "" }

    // MARK: What plays
    func choice(_ key: String) -> Choice {
        let saved = choices[key]
        if saved == Self.off { return .off }
        if saved == Self.auto { return .automatic }
        if saved == Self.mixed { return .shuffle }
        if let saved { return .track(saved) }
        return url(key) == nil ? .automatic : .file
    }
    /// The user's own file stays stored, so it can be chosen again.
    func choose(_ choice: Choice, for key: String) {
        switch choice {
        case .automatic: choices[key] = Self.auto
        case .shuffle: choices[key] = Self.mixed
        case .file: choices[key] = nil
        case .off: choices[key] = Self.off
        case .track(let track): choices[key] = track
        }
        revision += 1
    }
    func detail(_ key: String) -> String {
        switch choice(key) {
        case .off: return "Off"
        case .shuffle: return "Shuffle"
        case .file: return "Your file"
        case .track(let track): return Self.name(track)
        case .automatic: return StrataMusic.automatic ? "Automatic" : "None"
        }
    }
    static func name(_ track: String) -> String {
        if track.hasPrefix(onlineMark) { return String(track.dropFirst(2).prefix { $0 != "\n" }) }
        return URL(fileURLWithPath: track).deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
    }
    // MARK: The game's own tracks
    private func app(_ key: String) -> LCAppModel? {
        let model = DataManager.shared.model
        return (model.apps + model.hiddenApps).first { liveBoardAppKey($0) == key }
    }
    /// "b" is the app itself, "d" its documents; both can move when an app is updated.
    private func roots(_ key: String) -> [String: URL] {
        guard let app = app(key), !(app.appInfo is StrataPhoneAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo) else { return [:] }
        var result: [String: URL] = [:]
        if let path = app.appInfo.bundlePath() { result["b"] = URL(fileURLWithPath: path, isDirectory: true) }
        let container = app.uiSelectedContainer ?? app.uiContainers.first { $0.folderName == app.uiDefaultDataFolder } ?? app.uiContainers.first
        if let container, container.storageBookMark == nil { result["d"] = container.containerURL.appendingPathComponent("Documents", isDirectory: true) }
        return result
    }
    /// A file iOS can play: the track itself, or a copy made from packed or streamed music, or a downloaded preview.
    private func playable(_ track: String, key: String) async -> URL? {
        if track.hasPrefix(Self.onlineMark) {
            let lines = track.components(separatedBy: "\n")
            guard lines.count > 1, let address = URL(string: lines[1]), address.scheme == "https" else { return nil }
            return await Self.download(address)
        }
        guard let root = roots(key)[String(track.prefix(1))] else { return nil }
        let length = StrataMusic.length, limit = length == 0 ? 240 : max(120, Double(length) + 40)
        return await Task.detached(priority: .userInitiated) { Self.prepare(track, root: root, limit: limit) }.value
    }
    /// Copies live in Caches, the newest few only.
    nonisolated private static var copies: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("StrataMusic", isDirectory: true)
    }
    nonisolated private static func copy(_ name: String, ext: String) -> URL? {
        guard (try? FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)) != nil else { return nil }
        return copies.appendingPathComponent(StrataSaveFiles.digest(Data(name.utf8)) + "." + ext)
    }
    nonisolated private static func trim() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: Array(keys))) ?? []
        guard files.count > 48 else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast) }
        for file in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(40) { try? FileManager.default.removeItem(at: file.0) }
    }
    nonisolated private static func prepare(_ track: String, root: URL, limit: Double) -> URL? {
        let parts = String(track.dropFirst(2)).components(separatedBy: "!/")
        let file = root.appendingPathComponent(parts[0])
        guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
        let ext = URL(fileURLWithPath: parts[parts.count - 1]).pathExtension.lowercased(), streamed = StrataStreamedMusic.types.contains(ext)
        if parts.count == 1 && !streamed { return file }
        let mark = "\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(values.fileSize ?? 0)"
        guard let target = copy(file.path + "|" + track + "|" + mark + (streamed ? "|\(limit)" : ""), ext: streamed ? "wav" : ext) else { return nil }
        if FileManager.default.fileExists(atPath: target.path) { return target }
        var slice = StrataFileSlice(file)
        if parts.count > 1 {
            guard let entry = StrataRomFS.entries(file)?.first(where: { $0.path == parts[1] }) else { return nil }
            slice = StrataFileSlice(file, base: entry.offset, size: entry.size)
        }
        guard let slice else { return nil }
        // Written beside its place first, so a half-made copy is never played.
        let draft = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".part")
        defer { try? FileManager.default.removeItem(at: draft) }
        do {
            if streamed {
                guard let music = StrataStreamedMusic(slice) else { return nil }
                try music.write(draft, limit: limit)
            } else {
                guard slice.size <= 40 << 20, let bytes = slice.read(0, Int(slice.size)) else { return nil }
                try Data(bytes).write(to: draft)
            }
            try FileManager.default.moveItem(at: draft, to: target)
        } catch { return FileManager.default.fileExists(atPath: target.path) ? target : nil }
        trim()
        return target
    }
    nonisolated private static func download(_ address: URL) async -> URL? {
        let ext = address.pathExtension.lowercased()
        guard let target = copy(address.absoluteString, ext: ["mp3", "m4a", "wav", "flac", "aac"].contains(ext) ? ext : address.host?.hasSuffix(".apple.com") == true ? "m4a" : "mp3") else { return nil }
        if FileManager.default.fileExists(atPath: target.path) { return target }
        guard let (file, response) = try? await URLSession.shared.download(from: address), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? FileManager.default.moveItem(at: file, to: target)
        trim()
        return FileManager.default.fileExists(atPath: target.path) ? target : nil
    }

    // MARK: Looking
    /// Nothing found isn't final: files are often added after a game.
    private func fresh(_ known: Found, _ stamp: String) -> Bool {
        known.stamp == stamp && (!known.tracks.isEmpty || Date().timeIntervalSince1970 - (known.date ?? 0) < 86_400)
    }
    private func keep(_ tracks: [String], _ stamp: String, _ key: String) {
        found[key] = Found(stamp: stamp, tracks: tracks, date: Date().timeIntervalSince1970)
        write()
    }
    private func write() { if let data = try? JSONEncoder().encode(found) { try? data.write(to: record, options: .atomic) } }
    /// Without what the user removed.
    func tracks(_ key: String, again: Bool = false) async -> [String] { StrataMusicMatch.kept(await everyTrack(key, again: again), without: removed(key)) }
    /// Tracks inside the game, the likeliest theme first. Remembered until the app or its romfs.img changes.
    private func everyTrack(_ key: String, again: Bool) async -> [String] {
        let roots = roots(key)
        guard let bundle = roots["b"] else { return [] }
        func date(_ url: URL?) -> Double { url.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]) }?.contentModificationDate?.timeIntervalSince1970 ?? 0 }
        let stamp = "2:\(date(bundle)):\(date(roots["d"]?.appendingPathComponent(StrataGameStorage.romfsName))):\(roots["d"]?.path ?? "")"
        if !again, let known = found[key], fresh(known, stamp) { return known.tracks }
        if let running = searches[key] { return await running.value }
        let search = Task.detached(priority: .utility) { Self.search(roots) }
        searches[key] = search
        let result = await search.value
        searches[key] = nil
        keep(result, stamp, key)
        return result
    }
    /// The game's soundtrack in Apple's music search, else in Openverse. Only the game's name is sent.
    func online(_ key: String, again: Bool = false) async -> [String] {
        guard StrataMusic.online || apple.ready, let app = app(key), !(app.appInfo is StrataSettingsAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo) else { return [] }
        var names = [LiveBoardAppCustomization.shared.name(app)]
        if let own = app.appInfo.displayName(), !names.contains(own) { names.append(own) }
        let own = words(key), gone = removed(key)
        if let own { names = [own] }
        let place = "online|" + key, country = apple.country, rest = "\(country ?? ""):" + names.joined(separator: "|"), stamp = (own == nil ? "4:" : "w:") + rest
        // What the earlier search found is still good; only its misses are looked for again.
        if !again, let known = found[place], fresh(known, stamp) || (known.stamp == "3:" + rest && !known.tracks.isEmpty) {
            let left = StrataMusicMatch.kept(known.tracks, without: gone)
            // Once all of them are removed, others are looked for.
            if !left.isEmpty || known.tracks.isEmpty { return left }
        }
        if let running = asking[key] { return StrataMusicMatch.kept(await running.value ?? [], without: gone) }
        let wanted = names
        let ask = Task.detached(priority: .utility) { await Self.ask(wanted, typed: own != nil, country: country, without: gone) }
        asking[key] = ask
        let result = await ask.value
        // The words may have changed meanwhile.
        guard !ask.isCancelled else { return [] }
        asking[key] = nil
        // Without a connection there is no answer to remember.
        if let result { keep(result, stamp, place) }
        return StrataMusicMatch.kept(result ?? [], without: removed(key))
    }
    nonisolated private static func ask(_ names: [String], typed: Bool, country: String?, without gone: [String]) async -> [String]? {
        let own = country.map { String($0.prefix(2)) } ?? Locale.current.regionCode ?? "US"
        var stores = [own]
        // Many game soundtracks are only sold in some countries.
        for store in ["US", "JP", "GB"] where store != own { stores.append(store) }
        var asked = Set<String>(), complete = true
        func fetch(_ url: URL) async -> Data? {
            guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        func lines(_ hits: [StrataMusicMatch.Hit]) -> [String] {
            let all = hits.map { onlineMark + $0.title.replacingOccurrences(of: "\n", with: " ") + "\n" + $0.url.absoluteString + ($0.song.map { "\n" + $0 } ?? "") }
            return Array(StrataMusicMatch.kept(all, without: gone).prefix(typed ? 25 : 8))
        }
        // The user's own words are searched as they are, in Apple's order.
        if typed, let words = names.first {
            for store in stores {
                guard let url = StrataMusicMatch.address(typed: words, country: store) else { continue }
                guard let data = await fetch(url), let answer = try? JSONDecoder().decode(StrataMusicMatch.Answer.self, from: data) else { complete = false; continue }
                let found = lines(StrataMusicMatch.playable(answer.results))
                if !found.isEmpty { return found }
            }
        }
        // The soundtrack itself first, then someone else's version of it.
        if !typed { for loose in [false, true] {
            for name in names {
                for query in StrataMusicMatch.queries(name) {
                    for store in loose ? [own] : query.series ? Array(stores.prefix(2)) : stores {
                        guard asked.insert("\(loose)" + query.term.lowercased() + store).inserted, let url = StrataMusicMatch.address(query.term, country: store, loose: loose) else { continue }
                        guard let data = await fetch(url), let answer = try? JSONDecoder().decode(StrataMusicMatch.Answer.self, from: data) else { complete = false; continue }
                        let hits = StrataMusicMatch.best(answer.results, term: query.term, series: query.series, loose: loose, limit: 8 + gone.count)
                        let found = lines(hits)
                        if !found.isEmpty { return found }
                    }
                }
            }
        } }
        // Openverse answers only a few searches a day without an account, so it comes last and is asked once per name.
        for name in names {
            guard let query = StrataMusicMatch.queries(name).last(where: { !$0.series }), asked.insert("free" + query.term.lowercased()).inserted, let url = StrataMusicMatch.freeAddress(query.term) else { continue }
            guard let data = await fetch(url), let answer = try? JSONDecoder().decode(StrataMusicMatch.FreeAnswer.self, from: data) else { complete = false; continue }
            let hits = StrataMusicMatch.best(free: answer.results, term: query.term, limit: 5 + gone.count)
            let found = lines(hits)
            if !found.isEmpty { return found }
        }
        return complete ? [] : nil
    }
    nonisolated private static func search(_ roots: [String: URL]) -> [String] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        var files: [(path: String, bytes: Int64)] = []
        for (mark, root) in roots {
            let base = root.standardizedFileURL.path
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { continue }
            var seen = 0
            for case let file as URL in walk {
                seen += 1
                if seen > 80_000 { break }
                let packed = file.lastPathComponent.lowercased() == StrataGameStorage.romfsName
                guard packed || StrataTrackScore.types.contains(file.pathExtension.lowercased()), let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
                let path = file.standardizedFileURL.path
                guard path.hasPrefix(base + "/") else { continue }
                let track = mark + "/" + String(path.dropFirst(base.count + 1))
                if packed {
                    for entry in StrataRomFS.entries(file) ?? [] { files.append((path: track + "!/" + entry.path, bytes: Int64(entry.size))) }
                } else { files.append((path: track, bytes: Int64(values.fileSize ?? 0))) }
            }
        }
        var result: [String] = [], unpacked = 0
        for track in StrataTrackScore.best(files, limit: 60) {
            guard result.count < 25, let root = roots[String(track.prefix(1))] else { break }
            // Checking a track inside romfs.img means copying it out, so only a few are tried.
            if track.contains("!/") { unpacked += 1; if unpacked > 8 { continue } }
            // Only what iOS can really play, and long enough to be music.
            guard let url = prepare(track, root: root, limit: 13), let player = try? AVAudioPlayer(contentsOf: url), player.duration >= 12 else { continue }
            result.append(track)
        }
        return result
    }

    // MARK: Playing
    private func song(_ track: String) -> String? {
        let lines = track.components(separatedBy: "\n")
        return track.hasPrefix(Self.onlineMark) && lines.count > 2 ? lines[2] : nil
    }
    private var seconds: Double? { StrataMusic.length == 0 ? nil : Double(StrataMusic.length) }
    /// How long the present track plays before it repeats, ends or gives way.
    private var part = 30.0
    /// The best part of each track heard since Omni was opened.
    private var highlights: [String: (start: Double, length: Double)] = [:]
    /// Everything found for a game, best first.
    private func all(_ key: String) async -> [String] {
        let more = StrataMusic.online ? await online(key) : []
        let own = await tracks(key)
        return StrataMusic.onlineFirst ? more + own : own + more
    }
    /// Starts a game's music, or iOS Home's. False when there is none. `next` is what to play after `last`.
    private func start(_ key: String, after last: String? = nil) async -> String? {
        if key == Self.home { return await startHome() ? key : nil }
        let choice = choice(key)
        switch choice {
        case .off: return nil
        case .file:
            guard let url = url(key) else { return nil }
            await play(url, title: url.deletingPathExtension().lastPathComponent, named: false); return "file"
        case .track(let track) where last == nil: return await start(track, key) ? track : nil
        case .track, .automatic, .shuffle:
            if choice == .automatic, !StrataMusic.automatic { return nil }
            let mixing = choice == .shuffle || StrataMusic.shuffle
            // Without a need for the others, the online search is only asked when the game has nothing itself.
            if !mixing, last == nil, !StrataMusic.onlineFirst {
                for track in await tracks(key).prefix(3) where !Task.isCancelled { if await start(track, key) { return track } }
            }
            guard !Task.isCancelled else { return nil }
            let order = StrataMusicMatch.order(await all(key), after: last, shuffled: mixing)
            for track in order.prefix(4) where !Task.isCancelled { if await start(track, key) { return track } }
            return nil
        }
    }
    private func start(_ track: String, _ key: String) async -> Bool {
        guard !Task.isCancelled, let url = await playable(track, key: key), !Task.isCancelled else { return false }
        await play(url, title: Self.short(track)); return !Task.isCancelled
    }
    /// The song alone, without its album.
    static func short(_ track: String) -> String { name(track).components(separatedBy: " · ")[0] }
    private func startHome() async -> Bool {
        let source = StrataAppleMusic.homeSource
        // It plays through the iPhone's own player, which silent mode doesn't silence.
        guard !StrataAudio.syncs else { return false }
        guard source.hasPrefix("list:") || source == StrataAppleMusic.mix else { return false }
        StrataNowPlaying.shared.title = StrataAppleMusic.title(source)
        if source.hasPrefix("list:") { return await apple.play(playlist: source) }
        // The first game's songs start at once, the others join the queue.
        var started = false
        for key in (LCUtils.appGroupUserDefault.stringArray(forKey: "StrataRecentApps") ?? []).prefix(10) {
            let songs = Array(await online(key).compactMap { song($0) }.prefix(2))
            guard !Task.isCancelled else { return started }
            if started { apple.add(songs: songs) } else { started = await apple.play(songs: songs) }
        }
        return started
    }
    /// What the interface on screen shows. Waits until the selection settles, so quick browsing stays quiet.
    func highlight(_ key: String?, by who: UUID) {
        owner = who; base = key
        begin(key, after: StrataMusic.delay)
    }
    /// An interface is gone, or shows no game any more.
    func leave(_ who: UUID) {
        guard owner == nil || owner == who else { return }
        owner = nil; base = nil
        stop()
    }
    /// Silence while something else covers the interface.
    func hush(_ reason: String, _ on: Bool) {
        if on { hushes.insert(reason); stop() } else if hushes.remove(reason) != nil { resume() }
    }
    func resume() { if playing == nil, waiting == nil, base != nil { begin(base, after: StrataMusic.delay) } }
    /// `once` is a held icon's music: after it, the interface's own goes on, or nothing.
    private func begin(_ key: String?, after delay: Double, once: Bool = false, demo: Bool = false) {
        if let key, key == playing { return }
        stop()
        guard !StrataAudio.muted, LCUtils.appGroupUserDefault.object(forKey: Self.enabledKey) as? Bool ?? true, let key, demo || hushes.isEmpty else { return }
        waiting = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            // Music from another app goes first, and an open game always does.
            guard !Task.isCancelled else { return }
            let busy = StrataPlaytime.shared.web != nil || StrataPlaytime.shared.front?() != nil
            guard !busy, !LiveBoardOrientation.opening, !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint || apple.ownSound else { waiting = nil; return }
            playing = key
            var track = await start(key)
            guard !Task.isCancelled else { return }
            if track == nil { StrataNowPlaying.shared.title = nil }
            while let last = track, key != Self.home, once || StrataMusic.ending != .again {
                try? await Task.sleep(nanoseconds: UInt64(max(3, part) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                if once || StrataMusic.ending == .stop { silence(); break }
                // The last choice of a single file, or a game with one track, simply goes on.
                track = await start(key, after: last) ?? last
                guard !Task.isCancelled else { return }
            }
            guard once else { return }
            playing = nil; waiting = nil
            if let base { begin(base, after: 0) }
        }
    }
    /// Lets a change of the volume be heard: in what plays, else in the last game's music.
    func sample() {
        StrataAudio.shared.setPreviewVolume(StrataMusic.volume)
        if playing == nil, let key = StrataLastSelection.key { demo(key) }
    }
    /// Plays a choice at once, to hear it.
    func demo(_ key: String) { begin(key, after: 0, demo: true) }
    private func play(_ url: URL, title: String, named: Bool = true) async {
        apple.stop()
        let seconds = seconds, id = url.path + "|\(seconds ?? 0)"
        let chosen: (start: Double, length: Double)
        if let known = highlights[id] { chosen = known } else {
            chosen = await Task.detached(priority: .userInitiated) { StrataMusicHighlight.part(url, seconds: seconds) }.value
            guard !Task.isCancelled else { return }
            highlights[id] = chosen
        }
        part = chosen.length
        StrataAudio.shared.playPreview(url, volume: StrataMusic.volume, start: chosen.start, seconds: chosen.length)
        StrataNowPlaying.shared.title = named ? title : "Your file"
    }
    private func silence() {
        StrataAudio.shared.stopPreview(); apple.stop()
        if StrataNowPlaying.shared.title != nil { StrataNowPlaying.shared.title = nil }
    }
    func stop() { waiting?.cancel(); waiting = nil; pressing?.cancel(); pressing = nil; playing = nil; silence() }
    /// iOS Home has no selected game: holding an icon plays its music.
    func press(_ key: String, down: Bool) {
        pressing?.cancel(); pressing = nil
        guard down, key != playing else { return }
        // What plays now goes on until the finger has really stayed.
        pressing = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            pressing = nil
            begin(key, after: 0, once: true)
        }
    }
}

/// The name of the music playing now, on its own so that only what shows it is redrawn.
@MainActor final class StrataNowPlaying: ObservableObject {
    static let shared = StrataNowPlaying()
    @Published var title: String?
}

// MARK: Settings

struct StrataMusicSettings: View {
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @AppStorage(StrataMusic.automaticKey, store: LCUtils.appGroupUserDefault) private var automatic = true
    @AppStorage(StrataMusic.onlineKey, store: LCUtils.appGroupUserDefault) private var online = true
    @AppStorage(StrataMusic.lengthKey, store: LCUtils.appGroupUserDefault) private var length = 30
    @AppStorage(StrataMusic.delayKey, store: LCUtils.appGroupUserDefault) private var delay = 0.7
    @AppStorage(StrataMusic.shuffleKey, store: LCUtils.appGroupUserDefault) private var shuffle = false
    @AppStorage(StrataMusic.endingKey, store: LCUtils.appGroupUserDefault) private var ending = StrataMusic.Ending.again
    @AppStorage(StrataMusic.onlineFirstKey, store: LCUtils.appGroupUserDefault) private var onlineFirst = false
    @AppStorage(StrataMusic.homeKey, store: LCUtils.appGroupUserDefault) private var home = true
    @AppStorage(StrataAppleMusic.homeKey, store: LCUtils.appGroupUserDefault) private var source = StrataAppleMusic.quiet
    var body: some View {
        Form {
            Section { Toggle("Game music", isOn: $enabled) }
            if enabled {
                Section {
                    StrataNotedToggle(title: "Find it automatically", note: "From the game’s own files", isOn: $automatic)
                    if automatic {
                        StrataNotedToggle(title: "Search online", note: "If the game has none. Sends its name to Apple, then Openverse", isOn: $online)
                        if online { Toggle("Online music first", isOn: $onlineFirst) }
                    }
                }
                Section("Playing") {
                    StrataNotedToggle(title: "Shuffle", note: "A random one of the music found", isOn: $shuffle)
                    StrataPicker("Play the best", selection: $length, options: [15, 20, 30, 60, 120, 0]) { $0 == 0 ? "Whole track" : $0 < 60 ? "\($0) seconds" : "\($0 / 60) min" }
                    StrataPicker("Then", selection: $ending, options: StrataMusic.Ending.allCases) { $0 == .again ? "Repeat" : $0 == .next ? "Next track" : "Stop" }
                    StrataPicker("Start after", selection: $delay, options: [0.3, 0.7, 1.5, 3]) { $0 < 1 ? String(format: "%.1f s", $0) : String(format: "%g s", $0) }
                }
                if StrataInterfaceSplit.uses(.ios) {
                    Section {
                        StrataNotedToggle(title: "On iOS Home", note: "Hold an icon to hear that game", isOn: $home)
                        if home {
                            StrataPageLink { StrataHomeMusicPicker() } label: { HStack { Text("Plays"); Spacer(minLength: 8); Text(StrataAppleMusic.title(source)).foregroundStyle(.secondary).lineLimit(1) } }
                        }
                    }
                }
            }
        }.navigationTitle("Game music").navigationBarTitleDisplayMode(.inline)
    }
}

/// A switch with a few words under its name, in the same row.
struct StrataNotedToggle: View {
    let title: String
    let note: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 1) { Text(title); Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// A longer explanation kept to one small line; a tap shows the rest.
struct StrataHint: View {
    let text: String
    @State private var open = false
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).lineLimit(open ? nil : 1).truncationMode(.tail)
            .contentShape(Rectangle()).onTapGesture { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } }
    }
}

/// One game's music.
struct StrataGameMusicView: View {
    let app: LCAppModel
    @ObservedObject private var sounds = StrataGameSounds.shared
    @State private var tracks: [String]?
    @State private var online: [String] = []
    @State private var importing = false
    @State private var link = ""
    @State private var words = ""
    @State private var searching = false
    @State private var loading = false
    @State private var failure: String?
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let choice = sounds.choice(key)
        Form {
            Section {
                row("Automatic", detail: automaticDetail, on: choice == .automatic) { pick(.automatic) }
                if (tracks?.count ?? 0) + online.count > 1 || choice == .shuffle { row("Shuffle", detail: "\((tracks?.count ?? 0) + online.count) tracks", on: choice == .shuffle) { pick(.shuffle) } }
                if sounds.url(key) != nil { row("My file", detail: nil, on: choice == .file) { pick(.file) } }
                row("Off", detail: nil, on: choice == .off) { sounds.choose(.off, for: key); sounds.stop() }
            }
            Section {
                Button { importing = true } label: { Label("Choose from Files", systemImage: "folder") }
                HStack {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("Link to an audio file", text: $link).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true).submitLabel(.go).onSubmit(download)
                    if loading { ProgressView() } else if !link.isEmpty { Button("Use", action: download).buttonStyle(.strataPlain).foregroundStyle(.blue) }
                }
                Button { sounds.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                if sounds.url(key) != nil { Button(role: .destructive) { sounds.stop(); sounds.remove(key) } label: { Label("Remove my file", systemImage: "trash") } }
            }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            Section("In this game") { found(choice) }
            Section("Online") {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(sounds.searchName(key), text: $words).disableAutocorrection(true).submitLabel(.search).onSubmit(search)
                    if searching { ProgressView() } else if words != (sounds.words(key) ?? "") { Button("Search", action: search).buttonStyle(.strataPlain).foregroundStyle(.blue) }
                }
                if online.isEmpty, !searching { Text("Nothing found. Try other words").foregroundStyle(.secondary) }
                ForEach(online, id: \.self) { track in item(track, choice) }
            }
            let gone = sounds.removed(key)
            if !gone.isEmpty {
                Section("Removed") {
                    ForEach(gone, id: \.self) { track in
                        HStack {
                            Text(StrataGameSounds.name(track)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            Button("Restore") { sounds.bringBack(track, for: key); Task { await look(again: false) } }.buttonStyle(.strataPlain).foregroundStyle(.blue)
                        }
                    }
                }
            }
        }
        .navigationTitle("Music").navigationBarTitleDisplayMode(.inline)
        .task { words = sounds.words(key) ?? ""; searching = true; await look(again: false); searching = false }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            do { use(try result.get()) } catch { failure = error.localizedDescription }
        }
        .onDisappear { sounds.stop() }
    }
    /// A track with a way to be rid of it for good.
    private func item(_ track: String, _ choice: StrataGameSounds.Choice) -> some View {
        HStack(spacing: 14) {
            row(StrataGameSounds.name(track), detail: nil, on: choice == .track(track)) { pick(.track(track)) }
            Button { discard(track) } label: { Image(systemName: "trash").foregroundStyle(.red).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.strataPlain).accessibilityLabel("Remove \(StrataGameSounds.name(track))")
        }
    }
    private func discard(_ track: String) {
        sounds.discard(track, for: key)
        online.removeAll { $0 == track }; tracks?.removeAll { $0 == track }
        if online.isEmpty { Task { searching = true; await look(again: false); searching = false } }
    }
    /// Empty goes back to the game's name.
    private func search() {
        guard !searching else { return }
        sounds.setWords(words, for: key); words = sounds.words(key) ?? ""
        searching = true; online = []
        Task { online = await sounds.online(key, again: true); searching = false }
    }
    private var automaticDetail: String? {
        guard let tracks else { return "Looking…" }
        return (tracks.first ?? online.first).map(StrataGameSounds.name) ?? "Nothing found"
    }
    private func look(again: Bool) async {
        let more = await sounds.online(key, again: again), own = await sounds.tracks(key, again: again)
        online = more; tracks = own
    }
    @ViewBuilder private func found(_ choice: StrataGameSounds.Choice) -> some View {
        if let tracks {
            ForEach(tracks, id: \.self) { track in
                item(track, choice)
            }
            if tracks.isEmpty { Text("No playable music").foregroundStyle(.secondary) }
            Button("Look again") { self.tracks = nil; Task { await look(again: true) } }
        } else { HStack { ProgressView(); Text("Looking…").foregroundStyle(.secondary) } }
    }
    private func row(_ title: String, detail: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(.primary).lineLimit(1)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
    /// Chooses it and plays it at once.
    private func pick(_ choice: StrataGameSounds.Choice) {
        sounds.choose(choice, for: key)
        sounds.stop(); sounds.demo(key)
    }
    private func use(_ file: URL) {
        do {
            try sounds.set(file, for: key); failure = nil
            sounds.stop(); sounds.demo(key)
        } catch { failure = "That file can’t be played." }
    }
    private func download() {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" || url.scheme == "http" else { failure = "That isn’t a link."; return }
        loading = true; failure = nil
        Task {
            defer { loading = false }
            do {
                let (file, response) = try await URLSession.shared.download(from: url)
                let name = response.suggestedFilename ?? url.lastPathComponent
                let ext = URL(fileURLWithPath: name).pathExtension
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (ext.isEmpty ? "mp3" : ext))
                try FileManager.default.moveItem(at: file, to: copy)
                defer { try? FileManager.default.removeItem(at: copy) }
                use(copy)
                if failure == nil { link = "" }
            } catch { failure = error.localizedDescription }
        }
    }
}
