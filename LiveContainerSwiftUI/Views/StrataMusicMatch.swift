import Foundation

/// Finds a game's soundtrack among the results of Apple's music search, by name alone.
enum StrataMusicMatch {
    struct Song: Codable, Equatable { var trackName: String?; var collectionName: String?; var artistName: String?; var primaryGenreName: String?; var previewUrl: String?; var trackId: Int?; var isStreamable: Bool?; var trackViewUrl: String? }
    struct Answer: Codable { var results: [Song] }
    /// `song` is its number in Apple Music, when it can be played there.
    /// `maker` and `page` give credit; `via` is who listed it, when that isn't the source itself.
    struct Hit: Equatable { var url: URL; var title: String; var song: String?; var page: String? = nil; var maker: String? = nil; var via: String? = nil }
    private static let filler: Set<String> = ["the", "a", "an", "of", "and", "for", "in", "to", "edition", "deluxe", "definitive", "complete", "ultimate", "remastered", "remaster", "remake", "hd", "goty", "port", "ios", "mobile", "switch", "nx", "pc", "demo", "beta", "s"]
    private static let numerals = ["ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9", "x": "10", "xi": "11", "xii": "12", "xiii": "13", "xv": "15", "xvi": "16"]
    private static let album = ["soundtrack", "ost", "score", "sound"]
    private static let copies = ["karaoke", "remix", "lofi", "lo fi", "tribute", "cover", "piano", "8 bit", "8bit", "music box", "acapella", "workout", "sleep", "trap", "metal", "guitar", "made famous"]

    private static let sung = ["vocal", "feat", "lyrics", "sung", "with lyrics"]

    static func words(_ text: String) -> [String] {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).replacingOccurrences(of: "['’`]", with: "", options: .regularExpression)
        return plain.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { numerals[$0] ?? $0 }
    }
    static func key(_ text: String) -> [String] { words(text).filter { !filler.contains($0) } }
    /// The name without what people add to it: "(USA) [v1.0.3]", "™".
    static func tidy(_ name: String) -> String {
        var text = name.replacingOccurrences(of: "[\\(\\[][^\\)\\]]*[\\)\\]]", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "[™®©]", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\bv?\\d+\\.\\d+(\\.\\d+)*\\b", with: " ", options: .regularExpression)
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    /// The name alone: no "-", "~", ":" and the like.
    static func plain(_ name: String) -> String {
        let kept = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'’&+"))
        return name.components(separatedBy: kept.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    private static let extras: Set<String> = ["edition", "version", "cut", "collection", "bundle", "game", "year", "goty", "definitive", "complete", "deluxe", "ultimate", "special", "enhanced", "anniversary", "collectors", "gold", "premium", "standard", "digital", "legendary", "remastered", "remaster", "remake", "hd", "directors", "director's", "mobile", "ios", "port", "switch", "nx", "demo", "beta", "for", "of", "the", "a"]
    /// "NieR Automata The End of YoRHa Edition" is about "NieR Automata".
    static func core(_ name: String) -> String {
        var parts = plain(name).components(separatedBy: " ")
        let low = { (text: String) -> String in text.lowercased().replacingOccurrences(of: "’", with: "'") }
        func strip() { while parts.count > 1, let last = parts.last, extras.contains(low(last)) || last.range(of: "^[0-9]+(st|nd|rd|th)$", options: [.regularExpression, .caseInsensitive]) != nil { parts.removeLast() } }
        let marked = parts.last.map { ["edition", "version", "cut", "collection", "bundle"].contains(low($0)) } ?? false
        let before = parts.count
        strip()
        // An edition with a name of its own: "… The End of YoRHa Edition".
        if marked, before - parts.count == 1, parts.count > 2 {
            if let start = parts.indices.last(where: { $0 > 0 && low(parts[$0]) == "the" }) { parts = Array(parts[..<start]) } else { parts.removeLast() }
            strip()
        }
        return parts.joined(separator: " ")
    }
    /// "The Witcher 3 Wild Hunt" is also "The Witcher 3".
    private static func numbered(_ name: String) -> String? {
        let parts = name.components(separatedBy: " ")
        guard let place = parts.indices.first(where: { $0 > 0 && (Int(parts[$0]) != nil || numerals[parts[$0].lowercased()] != nil) }), place + 1 < parts.count else { return nil }
        return parts[...place].joined(separator: " ")
    }
    /// The order to play tracks in: a random one, the one after `last`, or simply the best first.
    static func order(_ tracks: [String], after last: String?, shuffled: Bool) -> [String] {
        var seen = Set<String>()
        let all = tracks.filter { seen.insert($0).inserted }
        if shuffled { return all.filter { $0 != last }.shuffled() }
        guard let last, let place = all.firstIndex(of: last) else { return all }
        return Array(all[(place + 1)...] + all[..<place])
    }
    /// The name to look for, then the name without its edition or subtitle, and at last its series.
    static func queries(_ name: String) -> [(term: String, series: Bool)] {
        let full = tidy(name)
        guard !key(full).isEmpty else { return [] }
        var result: [(term: String, series: Bool)] = [], seen = Set<[String]>()
        func add(_ term: String, series: Bool) {
            let plain = plain(term), words = key(plain)
            guard !words.isEmpty, seen.insert(words).inserted else { return }
            result.append((term: plain, series: series))
        }
        add(full, series: false)
        let core = core(full)
        add(core, series: false)
        if let short = numbered(core) { add(short, series: false) }
        if let cut = full.range(of: "\\s*[:：–—~～|]\\s*|\\s+-+\\s+", options: .regularExpression) { add(String(full[..<cut.lowerBound]), series: true) }
        return result
    }
    static func address(_ term: String, country: String, loose: Bool = false) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")
        parts?.queryItems = [URLQueryItem(name: "term", value: term + (loose ? " theme" : " soundtrack")), URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: "song"), URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "country", value: country)]
        return parts?.url
    }
    static func address(typed words: String, country: String) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")
        parts?.queryItems = [URLQueryItem(name: "term", value: words), URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: "song"), URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "country", value: country)]
        return parts?.url
    }
    /// Everything that can be heard, in the order it came.
    static func playable(_ songs: [Song]) -> [Hit] {
        var seen = Set<String>()
        return songs.compactMap { song in hit(song).flatMap { seen.insert($0.title.lowercased()).inserted ? $0 : nil } }
    }
    private static func hit(_ song: Song) -> Hit? {
        guard let text = song.previewUrl, let url = URL(string: text), url.scheme == "https", (url.host ?? "").hasSuffix(".apple.com") else { return nil }
        let title = [song.trackName ?? "", song.collectionName ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Hit(url: url, title: title, song: song.isStreamable == false ? nil : song.trackId.map { String($0) }, page: song.trackViewUrl, maker: song.artistName)
    }
    // MARK: Removed tracks
    /// The same song again, even when its address changed or another shop lists it: by number, else by name.
    static func same(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        guard one.hasPrefix("o/"), other.hasPrefix("o/") else { return false }
        let first = one.components(separatedBy: "\n"), second = other.components(separatedBy: "\n")
        if first.count > 2, second.count > 2, !first[2].isEmpty, first[2] == second[2] { return true }
        return first[0].lowercased() == second[0].lowercased()
    }
    static func kept(_ tracks: [String], without removed: [String]) -> [String] {
        removed.isEmpty ? tracks : tracks.filter { track in !removed.contains { same($0, track) } }
    }
    /// `loose` also takes covers of the game's theme.
    static func score(_ song: Song, term: String, series: Bool, loose: Bool = false) -> Double? {
        let wanted = key(term), track = key(song.trackName ?? ""), from = key(song.collectionName ?? "")
        guard !wanted.isEmpty else { return nil }
        let inAlbum = Set(wanted).isSubset(of: from), inTrack = Set(wanted).isSubset(of: track)
        guard inAlbum || inTrack else { return nil }
        let genre = (song.primaryGenreName ?? "").lowercased()
        let official = album.contains { words(song.collectionName ?? "").contains($0) } || genre.contains("soundtrack") || genre.contains("video game")
        let theme = track.contains("theme") || track.contains("title") || track.contains("opening")
        guard official || (inTrack && theme) else { return nil }
        // The series alone says little, so only its theme will do, or the soundtrack with just that name.
        if series && !theme {
            let rest = from.filter { !wanted.contains($0) && !["original", "game", "video", "music", "official", "volume", "vol", "disc"].contains($0) && !album.contains($0) }
            guard inAlbum, rest.isEmpty else { return nil }
        }
        // "Hades 2" is not "Hades".
        let holder = inAlbum ? from : track, numbers = Set(holder.filter { Int($0) != nil && $0.count < 3 }).subtracting(wanted)
        if !numbers.isEmpty && !series { return nil }
        var points = (inAlbum ? 40.0 : 25.0) + (official ? 30 : 0)
        let title = (song.trackName ?? "").lowercased()
        for (word, value) in [("main theme", 45.0), ("title", 35), ("theme", 25), ("main menu", 30), ("menu", 15), ("opening", 15), ("overture", 12), ("prologue", 6)] where title.contains(word) { points += value; break }
        let all = title + " " + (song.collectionName ?? "").lowercased() + " " + (song.artistName ?? "").lowercased()
        if copies.contains(where: { all.contains($0) }) { points -= loose && theme ? 15 : 45 }
        // Music without singing suits a menu best.
        if title.contains("instrumental") { points += 12 } else if sung.contains(where: { title.contains($0) }) { points -= 20 }
        // The shorter the rest of the name, the surer the match.
        points -= Double(min(12, max(0, holder.count - wanted.count))) * 2
        return points
    }
    static func best(_ songs: [Song], term: String, series: Bool, loose: Bool = false, limit: Int = 8) -> [Hit] {
        ranked(songs.compactMap { song in hit(song).map { (song, $0) } }, term: term, series: series, loose: loose, limit: limit)
    }
    static func ranked(_ songs: [(Song, Hit)], term: String, series: Bool, loose: Bool, limit: Int) -> [Hit] {
        var rows: [(hit: Hit, points: Double, place: Int)] = [], seen = Set<String>()
        for (place, (song, hit)) in songs.enumerated() {
            guard let points = score(song, term: term, series: series, loose: loose), points > 20, seen.insert(hit.title.lowercased()).inserted else { continue }
            rows.append((hit, points, place))
        }
        return rows.sorted { $0.points != $1.points ? $0.points > $1.points : $0.place < $1.place }.prefix(limit).map { $0.hit }
    }

    // MARK: Freely licensed music
    /// Openverse lists music under Creative Commons licences, which may be downloaded and kept with its maker's name.
    struct Free: Codable, Equatable { var id: String?; var foreign_landing_url: String?; var source: String?; var title: String?; var creator: String?; var url: String?; var filetype: String?; var filesize: Int?; var duration: Int?; var license: String?; var license_version: String?; var mature: Bool? }
    struct FreeAnswer: Codable { var results: [Free] }
    static func freeAddress(_ term: String) -> URL? {
        var parts = URLComponents(string: "https://api.openverse.org/v1/audio/")
        parts?.queryItems = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "category", value: "music"), URLQueryItem(name: "page_size", value: "20")]
        return parts?.url
    }
    private static func hit(_ song: Free) -> Hit? {
        guard song.mature != true, let title = song.title, !title.isEmpty, let text = song.url, let url = URL(string: text), url.scheme == "https" else { return nil }
        guard (song.duration ?? 60_000) >= 12_000, (song.filesize ?? 0) <= 20 << 20 else { return nil }
        // iOS plays no Ogg.
        guard ["mp3", "mp32", "m4a", "wav", "flac", "aac"].contains((song.filetype ?? url.pathExtension).lowercased()) else { return nil }
        let licence = [(song.license ?? "").uppercased(), song.license_version ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        let name = [title, song.creator ?? "", licence.isEmpty ? "" : ["CC0", "PDM"].contains(song.license?.uppercased() ?? "") ? licence : "CC " + licence].filter { !$0.isEmpty }.joined(separator: " · ")
        let from = (song.source ?? "").replacingOccurrences(of: "_", with: " ").capitalized
        return Hit(url: url, title: name, song: song.id.map { "openverse:" + $0 }, page: song.foreign_landing_url, maker: song.creator, via: from.isEmpty ? nil : "Openverse, " + from)
    }
    static func playable(free songs: [Free]) -> [Hit] { once(songs.compactMap(hit)) }
    static func best(free songs: [Free], term: String, limit: Int = 5) -> [Hit] {
        let wanted = Set(key(term))
        guard !wanted.isEmpty else { return [] }
        var rows: [(hit: Hit, points: Double, place: Int)] = []
        for (place, song) in songs.enumerated() {
            let title = song.title ?? "", track = key(title), about = words(title)
            guard wanted.isSubset(of: track), let hit = hit(song) else { continue }
            // A single common word needs more to go by.
            let game = ["theme", "soundtrack", "ost", "game", "remix", "cover", "medley"].contains { about.contains($0) }
            guard game || wanted.count > 1 else { continue }
            rows.append((hit: hit, points: (game ? 20 : 0) - Double(min(12, track.count - wanted.count)) * 2, place: place))
        }
        return rows.sorted { $0.points != $1.points ? $0.points > $1.points : $0.place < $1.place }.prefix(limit).map { $0.hit }
    }
}
