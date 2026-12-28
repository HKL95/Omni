import Foundation

/// Where a track comes from. Its name is always shown beside the track, with the artist.
enum StrataMusicSource: String, CaseIterable {
    case apple, deezer, archive, openverse
    var title: String {
        switch self {
        case .apple: return "Apple preview"
        case .deezer: return "Deezer preview"
        case .archive: return "Internet Archive"
        case .openverse: return "Openverse"
        }
    }
    var symbol: String {
        switch self {
        case .apple: return "music.note"
        case .deezer: return "waveform"
        case .archive: return "building.columns.fill"
        case .openverse: return "c.circle"
        }
    }
}

/// A track found online, kept as lines of text: "o/title · album", the address of its sound, its number, its page, its maker, and who lists it.
/// Tracks of earlier versions only have the first two or three.
struct StrataOnlineTrack {
    static let mark = "o/"
    let title: String, address: URL?, id: String, page: URL?, maker: String, via: String
    init?(_ text: String) {
        guard text.hasPrefix(Self.mark) else { return nil }
        let lines = text.components(separatedBy: "\n")
        func line(_ index: Int) -> String { lines.indices.contains(index) ? lines[index] : "" }
        func web(_ text: String) -> URL? { URL(string: text).flatMap { $0.scheme == "https" ? $0 : nil } }
        title = String(lines[0].dropFirst(2)); address = web(line(1)); id = line(2); page = web(line(3)); maker = line(4); via = line(5)
    }
    static func text(_ hit: StrataMusicMatch.Hit) -> String {
        var lines = [mark + hit.title, hit.url.absoluteString, hit.song ?? "", hit.page ?? "", hit.maker ?? "", hit.via ?? ""].map { $0.components(separatedBy: .newlines).joined(separator: " ") }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
    var source: StrataMusicSource {
        for source in [StrataMusicSource.deezer, .archive] where id.hasPrefix(source.rawValue + ":") { return source }
        return address?.host?.hasSuffix(".apple.com") == true ? .apple : .openverse
    }
    /// "Album · Artist · Deezer preview"
    var credit: String {
        let rest = title.components(separatedBy: " · ").dropFirst()
        return (rest + (maker.isEmpty || rest.contains(maker) ? [] : [maker]) + [via.isEmpty ? source.title : via]).filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Its number in Apple Music, for the mix on iOS Home.
    var appleSong: String? { source == .apple && !id.isEmpty ? id : nil }
    /// Deezer's addresses only work for a while, so a new one is asked for by number.
    var deezerSong: String? { source == .deezer ? String(id.dropFirst(7)) : nil }
    /// The very same track of the same source.
    static func same(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        guard let one = StrataOnlineTrack(one), let other = StrataOnlineTrack(other), one.source == other.source else { return false }
        return one.id.isEmpty || other.id.isEmpty ? one.title == other.title && one.address == other.address : one.id == other.id
    }
}

// MARK: Deezer
extension StrataMusicMatch {
    struct DeezerTrack: Decodable {
        struct Artist: Decodable { var name: String? }
        struct Album: Decodable { var title: String? }
        var id: Int?; var title: String?; var link: String?; var preview: String?; var artist: Artist?; var album: Album?
    }
    struct DeezerAnswer: Decodable { var data: [DeezerTrack] }
    static func deezerAddress(_ words: String) -> URL? {
        var parts = URLComponents(string: "https://api.deezer.com/search")
        parts?.queryItems = [URLQueryItem(name: "q", value: words), URLQueryItem(name: "limit", value: "40")]
        return parts?.url
    }
    static func deezerTrack(_ number: String) -> URL? { Int(number).flatMap { URL(string: "https://api.deezer.com/track/\($0)") } }
    static func deezerPreview(_ track: DeezerTrack) -> URL? {
        guard let text = track.preview, let url = URL(string: text), url.scheme == "https", (url.host ?? "").hasSuffix(".dzcdn.net") else { return nil }
        return url
    }
    static func hit(_ track: DeezerTrack) -> Hit? {
        guard let url = deezerPreview(track), let id = track.id, let title = track.title, !title.isEmpty else { return nil }
        let name = [title, track.album?.title ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Hit(url: url, title: name, song: "deezer:\(id)", page: track.link ?? "https://www.deezer.com/track/\(id)", maker: track.artist?.name)
    }
    static func playable(_ tracks: [DeezerTrack]) -> [Hit] { once(tracks.compactMap(hit)) }
    /// By the same rules as Apple's.
    static func best(_ tracks: [DeezerTrack], term: String, series: Bool, limit: Int = 8) -> [Hit] {
        ranked(tracks.compactMap { track in hit(track).map { (Song(trackName: track.title, collectionName: track.album?.title, artistName: track.artist?.name), $0) } }, term: term, series: series, loose: false, limit: limit)
    }
    static func once(_ hits: [Hit]) -> [Hit] { var seen = Set<String>(); return hits.filter { seen.insert($0.title.lowercased()).inserted } }
}

// MARK: Internet Archive
extension StrataMusicMatch {
    /// Only what its maker put under a Creative Commons licence. There, the whole track may be played.
    struct ArchiveItem: Decodable {
        var identifier: String, title: String, creator: String, licenseurl: String
        enum Key: String, CodingKey { case identifier, title, creator, licenseurl }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            /// One value or a list of them.
            func text(_ key: Key) -> String {
                if let one = try? box.decode(String.self, forKey: key) { return one }
                return ((try? box.decode([String].self, forKey: key)) ?? []).joined(separator: ", ")
            }
            identifier = text(.identifier); title = text(.title); creator = text(.creator); licenseurl = text(.licenseurl)
        }
    }
    struct ArchiveAnswer: Decodable { struct Response: Decodable { var docs: [ArchiveItem] }; var response: Response }
    struct ArchiveFile: Decodable { var name: String?; var title: String?; var size: String?; var format: String? }
    struct ArchiveFiles: Decodable { var files: [ArchiveFile] }
    static func archiveAddress(_ words: String) -> URL? {
        let plain = plain(words).replacingOccurrences(of: "[&+’']", with: " ", options: .regularExpression)
        guard !key(plain).isEmpty else { return nil }
        var parts = URLComponents(string: "https://archive.org/advancedsearch.php")
        parts?.queryItems = [URLQueryItem(name: "q", value: "(\(plain.lowercased())) AND mediatype:audio AND licenseurl:(*creativecommons.org*)")]
            + ["identifier", "title", "creator", "licenseurl"].map { URLQueryItem(name: "fl[]", value: $0) }
            + [URLQueryItem(name: "rows", value: "8"), URLQueryItem(name: "output", value: "json")]
        return parts?.url
    }
    static func archiveFiles(_ item: ArchiveItem) -> URL? { URL(string: "https://archive.org/metadata")?.appendingPathComponent(item.identifier) }
    static func licence(_ address: String) -> String {
        if address.contains("publicdomain") { return "Public domain" }
        let parts = address.components(separatedBy: "/licenses/").dropFirst().first?.split(separator: "/") ?? []
        return parts.isEmpty ? "" : "CC " + ([parts[0].uppercased()] + parts.dropFirst().prefix(1).map(String.init)).joined(separator: " ")
    }
    static func hits(_ item: ArchiveItem, _ files: [ArchiveFile], limit: Int = 5) -> [Hit] {
        var seen = Set<String>(), result: [Hit] = []
        for file in files {
            guard result.count < limit, let name = file.name, name.lowercased().hasSuffix(".mp3"), let size = file.size.flatMap({ Int($0) }), size > 200_000, size <= 20 << 20 else { continue }
            // The same track is often there in several qualities.
            let base = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_(64kb|vbr)$", with: "", options: [.regularExpression, .caseInsensitive])
            let title = file.title.flatMap { $0.isEmpty ? nil : $0 } ?? base.replacingOccurrences(of: "_", with: " ")
            guard seen.insert(title.lowercased()).inserted, let url = URL(string: "https://archive.org/download")?.appendingPathComponent(item.identifier).appendingPathComponent(name) else { continue }
            result.append(Hit(url: url, title: title == item.title || item.title.isEmpty ? title : title + " · " + item.title, song: "archive:" + item.identifier + "/" + name, page: "https://archive.org/details/" + item.identifier,
                              maker: [item.creator, licence(item.licenseurl)].filter { !$0.isEmpty }.joined(separator: " · ")))
        }
        return result
    }
}
