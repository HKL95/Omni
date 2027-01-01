import Foundation

/// Where mods and cheats come from: two built in, and any the person adds. Pure apart from UserDefaults passed in,
/// so Tests/mod-web-tests compiles it alone.
struct StrataModSource: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case gameBanana, cheatDatabase
        /// The person's own: a JSON list of mods, a GitHub repository's releases, or cheat files by title ID.
        case list, github, cheats
    }
    var id = UUID().uuidString
    var name: String
    var kind: Kind
    var address = ""
    var on = true
    var builtIn: Bool { kind == .gameBanana || kind == .cheatDatabase }

    static let usual = [StrataModSource(id: "gamebanana", name: "GameBanana (virus-scanned)", kind: .gameBanana),
                        StrataModSource(id: "cheatdb", name: "Community cheat database", kind: .cheatDatabase, address: "https://raw.githubusercontent.com/HamletDuFromage/switch-cheats-db/HEAD/cheats/{TITLE_ID}.json")]
    static let mostOwn = 20

    /// What was saved, with the built-in ones always there.
    static func decode(_ text: String) -> [StrataModSource] {
        let saved = (try? JSONDecoder().decode([StrataModSource].self, from: Data(text.utf8))) ?? []
        let first = usual.map { one -> StrataModSource in var next = one; next.on = saved.first { $0.id == one.id }?.on ?? true; return next }
        return first + saved.filter { source in !source.builtIn && !usual.contains { $0.id == source.id } }.prefix(mostOwn)
    }
    static func encode(_ sources: [StrataModSource]) -> String { (try? JSONEncoder().encode(sources)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]" }

    /// What the typed address is. nil: not something Omni can read.
    static func make(_ typed: String) -> StrataModSource? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        let probe = text.replacingOccurrences(of: "{TITLE_ID}", with: "0100000000000000")
        guard let url = URL(string: probe), url.scheme == "https", let host = url.host?.lowercased(), host.contains("."), url.user == nil else { return nil }
        if text.contains("{TITLE_ID}") { return StrataModSource(name: "Cheats from " + host, kind: .cheats, address: text) }
        let parts = url.path.split(separator: "/")
        if host == "github.com", parts.count == 2 { return StrataModSource(name: parts.joined(separator: "/"), kind: .github, address: "https://api.github.com/repos/\(parts[0])/\(parts[1])/releases?per_page=10") }
        return url.pathExtension.lowercased() == "json" ? StrataModSource(name: "Mods from " + host, kind: .list, address: text) : nil
    }

    /// One mod offered by a person's own source.
    struct Offer: Equatable, Identifiable {
        var id: String { url.absoluteString }
        var name: String
        var note: String
        var url: URL
        var md5 = ""
    }
    private static func file(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text), url.scheme == "https", url.host != nil, url.user == nil,
              ["zip", "7z", "rar", "txt"].contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }
    /// {"mods":[{"name":…, "url":…, "game":"title ID or name", "md5":…, "note":…}]}; only those for this game.
    static func offers(list data: Data, game: String, title: String) -> [Offer] {
        guard data.count < 2_000_000, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let mods = root["mods"] as? [[String: Any]] else { return [] }
        let name = game.lowercased()
        return mods.compactMap { item in
            guard let label = item["name"] as? String, let url = file(item["url"] as? String) else { return nil }
            if let wanted = (item["game"] as? String)?.lowercased(), !wanted.isEmpty, wanted != title.lowercased(), !name.contains(wanted), !wanted.contains(name) { return nil }
            return Offer(name: String(label.prefix(80)), note: String((item["note"] as? String ?? "").prefix(120)), url: url, md5: (item["md5"] as? String ?? "").lowercased())
        }
    }
    static func offers(releases data: Data) -> [Offer] {
        guard data.count < 3_000_000, let releases = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return releases.flatMap { release -> [Offer] in
            let tag = release["tag_name"] as? String ?? ""
            return (release["assets"] as? [[String: Any]] ?? []).compactMap { asset in
                guard let name = asset["name"] as? String, let url = file(asset["browser_download_url"] as? String) else { return nil }
                return Offer(name: name, note: tag, url: url)
            }
        }
    }
    static func cheatAddress(_ template: String, title: String) -> URL? {
        guard title.count == 16, title.allSatisfy(\.isHexDigit) else { return nil }
        return URL(string: template.replacingOccurrences(of: "{TITLE_ID}", with: title.uppercased()))
    }
}
