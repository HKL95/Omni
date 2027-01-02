import Foundation

/// Reading GameBanana's public answers and deciding what is safe to fetch. Pure, so Tests/mod-web-tests compiles it alone.
/// Field names are GameBanana's API v11.
enum StrataModWebLogic {
    static let api = "https://gamebanana.com/apiv11"
    static let hosts: Set<String> = ["gamebanana.com", "files.gamebanana.com"]
    static let mostBytes: Int64 = 500_000_000

    struct Game: Equatable, Identifiable { let id: Int; let name: String }
    struct Mod: Equatable, Identifiable {
        let id: Int
        let name: String
        let author: String
        let likes: Int
        let picture: URL?
    }
    struct File: Equatable, Identifiable {
        var id: String { url.absoluteString }
        let name: String
        let size: Int64
        let url: URL
        let md5: String
        let note: String
    }

    private static func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? "" }
    static func gameSearch(_ name: String) -> URL? { URL(string: "\(api)/Util/Search/Results?_sModelName=Game&_sSearchString=\(encoded(String(name.prefix(60))))") }
    static func mods(game: Int, search: String, page: Int) -> URL? {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.utf8.count >= 2 { return URL(string: "\(api)/Util/Search/Results?_sModelName=Mod&_sOrder=best_match&_idGameRow=\(game)&_sSearchString=\(encoded(String(text.prefix(60))))&_nPage=\(page)") }
        return URL(string: "\(api)/Mod/Index?_nPage=\(page)&_nPerpage=30&_aFilters%5BGeneric_Game%5D=\(game)&_sSort=Generic_MostDownloaded")
    }
    /// Everything about one mod: its files, pictures and description.
    static func files(mod: Int) -> URL? { URL(string: "\(api)/Mod/\(mod)/ProfilePage") }
    /// Only the files, asked for when the whole page can't be had.
    static func filesOnly(mod: Int) -> URL? { URL(string: "\(api)/Mod/\(mod)?_csvProperties=_sName,_aFiles,_bIsWithheld,_bIsTrashed,_bIsPrivate") }

    /// What a mod's page says about it, to look at before downloading.
    struct Details: Equatable {
        var name = "", author = "", version = "", summary = "", text = ""
        var likes = 0, downloads = 0
        var pictures: [URL] = []
        var files: [File] = []
    }
    static func details(_ data: Data) -> Details {
        var details = Details()
        details.files = cleanFiles(data)
        guard let item = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return details }
        details.name = item["_sName"] as? String ?? ""
        details.author = (item["_aSubmitter"] as? [String: Any])?["_sName"] as? String ?? ""
        details.version = item["_sVersion"] as? String ?? ""
        details.summary = plain(item["_sDescription"] as? String ?? "")
        details.text = plain(item["_sText"] as? String ?? "")
        details.likes = item["_nLikeCount"] as? Int ?? 0
        details.downloads = item["_nDownloadCount"] as? Int ?? 0
        // Pictures of anything rated for adults are left out.
        let rated = (item["_aContentRatings"] as? [String: Any])?.isEmpty == false || (item["_aContentRatings"] as? [Any])?.isEmpty == false
        if !rated {
            for image in ((item["_aPreviewMedia"] as? [String: Any])?["_aImages"] as? [[String: Any]] ?? []).prefix(10) {
                if let base = image["_sBaseUrl"] as? String, let file = (image["_sFile800"] ?? image["_sFile530"] ?? image["_sFile"]) as? String,
                   let url = URL(string: base + "/" + file), url.scheme == "https", url.host == "images.gamebanana.com" { details.pictures.append(url) }
            }
        }
        return details
    }
    /// A description's HTML as plain lines. Nothing in it is loaded or run.
    static func plain(_ html: String) -> String {
        var text = String(html.prefix(20_000))
        for (pattern, new) in [("(?is)<(script|style)[^>]*>.*?</\\1>", ""), ("(?i)<br\\s*/?>|</p>|</div>|</h[1-6]>|</ul>", "\n"), ("(?i)<li[^>]*>", "\n• "), ("<[^>]*>", "")] {
            text = text.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        for (entity, sign) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "’"), ("&amp;", "&")] { text = text.replacingOccurrences(of: entity, with: sign) }
        return text.replacingOccurrences(of: "[ \t]*\n\\s*\n\\s*", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A game's name as people search for it: without version tags and brackets.
    static func searchName(_ name: String) -> String {
        var text = name.replacingOccurrences(of: "[\\(\\[].*?[\\)\\]]", with: " ", options: .regularExpression)
        for mark in ["™", "®", "©", ":", "–", "—", "_"] { text = text.replacingOccurrences(of: mark, with: " ") }
        return text.split(separator: " ").joined(separator: " ")
    }

    private static func records(_ data: Data) -> [[String: Any]] {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["_aRecords"] as? [[String: Any]] ?? []
    }
    static func games(_ data: Data) -> [Game] {
        records(data).compactMap { item in
            guard item["_sModelName"] as? String == "Game", let id = item["_idRow"] as? Int, let name = item["_sName"] as? String else { return nil }
            return Game(id: id, name: name)
        }
    }
    static func mods(_ data: Data) -> [Mod] {
        records(data).compactMap { item in
            // Anything rated for adults or held back is left out.
            guard item["_sModelName"] as? String == "Mod", let id = item["_idRow"] as? Int, let name = item["_sName"] as? String,
                  item["_bHasContentRatings"] as? Bool != true, (item["_sInitialVisibility"] as? String ?? "show") == "show", item["_bHasFiles"] as? Bool != false else { return nil }
            let image = ((item["_aPreviewMedia"] as? [String: Any])?["_aImages"] as? [[String: Any]])?.first
            var picture: URL?
            if let base = image?["_sBaseUrl"] as? String, let file = (image?["_sFile220"] ?? image?["_sFile"]) as? String,
               let url = URL(string: base + "/" + file), url.scheme == "https", url.host == "images.gamebanana.com" { picture = url }
            return Mod(id: id, name: name, author: (item["_aSubmitter"] as? [String: Any])?["_sName"] as? String ?? "", likes: item["_nLikeCount"] as? Int ?? 0, picture: picture)
        }
    }
    /// Only files GameBanana's virus scan finished and passed.
    static func cleanFiles(_ data: Data) -> [File] {
        guard let item = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              item["_bIsWithheld"] as? Bool != true, item["_bIsTrashed"] as? Bool != true, item["_bIsPrivate"] as? Bool != true else { return [] }
        return (item["_aFiles"] as? [[String: Any]] ?? []).compactMap { file in
            guard file["_sAvResult"] as? String == "clean", (file["_sAvState"] as? String ?? "done") == "done",
                  let name = file["_sFile"] as? String, let text = file["_sDownloadUrl"] as? String, let url = URL(string: text), allowed(url),
                  let size = (file["_nFilesize"] as? NSNumber)?.int64Value, size > 0, size <= mostBytes else { return nil }
            return File(name: name, size: size, url: url, md5: (file["_sMd5Checksum"] as? String ?? "").lowercased(), note: file["_sDescription"] as? String ?? "")
        }
    }
    // MARK: Cheats

    /// HamletDuFromage/switch-cheats-db on GitHub: one file per game, codes by the game's exact version.
    static func cheats(title: String) -> URL? {
        guard StrataModLogic.isHex16(title) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/HamletDuFromage/switch-cheats-db/HEAD/cheats/\(title.uppercased()).json")
    }
    /// The codes for this version that aren't in `have` yet, as cheat file text. Only names and code words get through.
    static func cheatText(_ data: Data, build: String, have: String) -> (text: String, count: Int) {
        guard data.count < 3_000_000, let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entry = (all[build.uppercased()] ?? all[build.lowercased()]) as? [String: String] else { return ("", 0) }
        let known = Set(StrataModLogic.cheats(have).map(\.name))
        var text = "", count = 0
        for key in entry.keys.sorted() {
            let lines = (entry[key] ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let fine = lines.allSatisfy { line in
                (line.hasPrefix("[") && line.hasSuffix("]")) || (line.hasPrefix("{") && line.hasSuffix("}")) ||
                    line.split(separator: " ").allSatisfy { $0.count == 8 && $0.allSatisfy(\.isHexDigit) }
            }
            guard fine else { continue }
            let found = StrataModLogic.cheats(lines.joined(separator: "\n"))
            guard !found.isEmpty, found.allSatisfy({ !known.contains($0.name) }) else { continue }
            text += lines.joined(separator: "\n") + "\n\n"; count += found.count
        }
        return (text, count)
    }

    static func allowed(_ url: URL) -> Bool { url.scheme == "https" && isGameBanana(url.host?.lowercased() ?? "") && url.user == nil }
    /// GameBanana passes downloads on to its numbered mirrors, filecache1.gamebanana.com and so on.
    static func isGameBanana(_ host: String) -> Bool {
        if hosts.contains(host) { return true }
        guard host.hasPrefix("filecache"), host.hasSuffix(".gamebanana.com") else { return false }
        let number = host.dropFirst("filecache".count).dropLast(".gamebanana.com".count)
        return (1...3).contains(number.count) && number.allSatisfy(\.isNumber)
    }

    enum Link: Equatable { case mod(Int), direct(URL), refused }
    /// What a pasted address is.
    static func link(_ text: String) -> Link {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased(), host.contains("."), url.user == nil else { return .refused }
        let parts = url.path.split(separator: "/")
        if host == "gamebanana.com" || host == "www.gamebanana.com", parts.count >= 2, parts[0] == "mods", let id = Int(parts[1]) { return .mod(id) }
        return ["zip", "7z", "rar", "txt"].contains(url.pathExtension.lowercased()) ? .direct(url) : .refused
    }
    /// A file name that stays in its folder, with its ending.
    static func safeFile(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent
        let kept = String(last.map { $0.isLetter || $0.isNumber || " -_.".contains($0) ? $0 : "-" }.suffix(60))
        return kept.hasPrefix(".") || kept.isEmpty ? "mod" + kept : kept
    }
}
