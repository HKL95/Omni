import Foundation

/// One version of Omni on GitHub.
struct StrataRelease: Equatable {
    static let feed = URL(string: "https://api.github.com/repos/HKL95/Omni/releases/latest")!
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
    /// `bundled` picks the app that has SideStore inside. Only files of Omni's own releases are accepted.
    init?(_ data: Data, bundled: Bool) {
        struct Asset: Decodable { let name: String; let size: Int64; let browser_download_url: URL }
        struct Release: Decodable { let name: String?; let html_url: URL; let draft: Bool; let prerelease: Bool; let assets: [Asset] }
        guard let found = try? JSONDecoder().decode(Release.self, from: data), !found.draft, !found.prerelease, let name = found.name,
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
