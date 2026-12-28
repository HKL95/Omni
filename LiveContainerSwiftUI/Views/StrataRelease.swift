import Foundation

/// One version of Omni on GitHub.
struct StrataRelease: Equatable {
    /// GitHub never calls a beta its latest release, so with betas the whole list is read.
    static func feed(beta: Bool) -> URL { URL(string: "https://api.github.com/repos/HKL95/Omni/releases" + (beta ? "?per_page=30" : "/latest"))! }
    var title: String
    var page: URL
    var file: URL
    var bytes: Int64

    /// "Omni 1.1 (r03)" is 1.1, third revision.
    static func number(_ title: String) -> [Int]? {
        guard let start = title.firstIndex(where: { $0.isASCII && $0.isNumber }) else { return nil }
        let words = title[start...].split(separator: " ")
        let version = words[0].split(separator: ".").map { Int($0) }
        guard !version.isEmpty, version.count < 4, !version.contains(nil) else { return nil }
        let numbers = version.compactMap { $0 }
        let revision = words.dropFirst().first.flatMap { $0.hasPrefix("(r") && $0.hasSuffix(")") ? Int($0.dropFirst(2).dropLast()) : nil } ?? 0
        return numbers + Array(repeating: 0, count: 3 - numbers.count) + [revision]
    }
    static func isNewer(_ title: String, than own: String) -> Bool {
        guard let next = number(title), let now = number(own) else { return false }
        return now.lexicographicallyPrecedes(next)
    }
    private struct Asset: Decodable { let name: String; let size: Int64; let browser_download_url: URL }
    private struct Found: Decodable { let name: String?; let html_url: URL; let draft: Bool; let prerelease: Bool; let assets: [Asset] }
    /// The highest version in an answer of either kind.
    static func newest(_ data: Data, bundled: Bool, beta: Bool) -> StrataRelease? {
        let decoder = JSONDecoder()
        let all = (try? decoder.decode([Found].self, from: data)) ?? (try? decoder.decode(Found.self, from: data)).map { [$0] } ?? []
        var best: StrataRelease?
        for found in all where beta || !found.prerelease {
            guard let next = StrataRelease(found, bundled: bundled), number(next.title) != nil else { continue }
            if best.map({ isNewer(next.title, than: $0.title) }) ?? true { best = next }
        }
        return best
    }
    /// `bundled` picks the app that has SideStore inside. Only files of Omni's own releases are accepted.
    private init?(_ found: Found, bundled: Bool) {
        guard !found.draft, let name = found.name,
              let asset = found.assets.first(where: { $0.name == (bundled ? "Omni+SideStore.ipa" : "Omni.ipa") }) else { return nil }
        let own = { (url: URL) in url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/HKL95/Omni/releases/") }
        guard own(asset.browser_download_url), own(found.html_url) else { return nil }
        title = name; page = found.html_url; file = asset.browser_download_url; bytes = asset.size
    }
    /// SideStore and AltStore open this and ask before they install.
    func link(_ scheme: String) -> URL? {
        guard let address = file.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: scheme + "://install?url=" + address)
    }
}
