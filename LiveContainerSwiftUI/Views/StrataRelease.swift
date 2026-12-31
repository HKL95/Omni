import Foundation

/// One version of Omni on GitHub.
struct StrataRelease: Equatable {
    /// GitHub never calls a beta its latest release, so with betas the whole list is read.
    static func feed(beta: Bool) -> URL { URL(string: "https://api.github.com/repos/HKL95/Omni/releases" + (beta ? "?per_page=30" : "/latest"))! }
    /// The two apps of every version.
    enum Edition: String, CaseIterable {
        case full, plain
        var title: String { self == .full ? "Omni + SideStore" : "Omni" }
        var fileName: String { self == .full ? "Omni+SideStore.ipa" : "Omni.ipa" }
    }
    struct File: Equatable { var address: URL; var bytes: Int64 }
    var title: String
    var page: URL
    var files: [Edition: File]
    /// What the release page says about it.
    var notes = ""

    /// The notes line by line, ready to show: list marks become dots, empty lines and headings' marks go.
    static func lines(_ notes: String) -> [String] {
        notes.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") { line = "• " + line.dropFirst(2) }
            return line.isEmpty ? nil : line
        }
    }

    /// "Omni 1.4.0.3" has four numbers. Releases before 1.4.0.0 were named "Omni 1.1 (r03)": each of those counts as
    /// older than a four-number version that starts with the same numbers.
    static func number(_ title: String) -> [Int]? {
        guard let start = title.firstIndex(where: { $0.isASCII && $0.isNumber }) else { return nil }
        let words = title[start...].split(separator: " ")
        let version = words[0].split(separator: ".").map { Int($0) }
        guard !version.isEmpty, version.count <= 4, !version.contains(nil) else { return nil }
        let numbers = version.compactMap { $0 }
        if numbers.count == 4 { return numbers }
        let revision = words.dropFirst().first.flatMap { $0.hasPrefix("(r") && $0.hasSuffix(")") ? Int($0.dropFirst(2).dropLast()) : nil } ?? 0
        return numbers + Array(repeating: 0, count: 3 - numbers.count) + [revision - 1000]
    }
    static func isNewer(_ title: String, than own: String) -> Bool {
        guard let next = number(title), let now = number(own) else { return false }
        return now.lexicographicallyPrecedes(next)
    }
    private struct Asset: Decodable { let name: String; let size: Int64; let browser_download_url: URL }
    private struct Found: Decodable { let name: String?; let html_url: URL; let draft: Bool; let prerelease: Bool; let assets: [Asset]; let body: String? }
    /// Numbering started again at 1.0.0.0. These two came before that and are never offered.
    static let retired: [[Int]] = [[1, 4, 0, 0], [1, 4, 0, 1]]
    /// The highest version in an answer of either kind.
    static func newest(_ data: Data, beta: Bool) -> StrataRelease? {
        let decoder = JSONDecoder()
        let all = (try? decoder.decode([Found].self, from: data)) ?? (try? decoder.decode(Found.self, from: data)).map { [$0] } ?? []
        var best: StrataRelease?
        for found in all where beta || !found.prerelease {
            guard let next = StrataRelease(found), let numbers = number(next.title), !retired.contains(numbers) else { continue }
            if best.map({ isNewer(next.title, than: $0.title) }) ?? true { best = next }
        }
        return best
    }
    /// Only files of Omni's own releases are accepted.
    private init?(_ found: Found) {
        let own = { (url: URL) in url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/HKL95/Omni/releases/") }
        guard !found.draft, let name = found.name, own(found.html_url) else { return nil }
        var files: [Edition: File] = [:]
        for edition in Edition.allCases {
            if let asset = found.assets.first(where: { $0.name == edition.fileName }), own(asset.browser_download_url) { files[edition] = File(address: asset.browser_download_url, bytes: asset.size) }
        }
        guard !files.isEmpty else { return nil }
        title = name; page = found.html_url; self.files = files; notes = found.body ?? ""
    }
    /// SideStore and AltStore open this and ask before they install.
    func link(_ edition: Edition, _ scheme: String) -> URL? {
        guard let address = files[edition]?.address.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: scheme + "://install?url=" + address)
    }
}

/// BariStore is a command in the a-Shell app, and a-Shell runs what follows "ashell://".
enum StrataBariStore {
    static func link(_ command: String) -> URL? {
        command.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap { URL(string: "ashell://" + $0) }
    }
    static var refresh: URL? { link("baristore refresh") }
    /// BariStore shows the file and asks before it installs.
    static func install(_ address: URL) -> URL? { link("baristore open ipa '" + address.absoluteString + "'") }
}

/// Who installs the update.
enum StrataInstaller: String, CaseIterable {
    case builtIn, sideStore, altStore, bariStore, file
    var title: String {
        switch self {
        case .builtIn: return "Built-in SideStore"
        case .sideStore: return "SideStore app"
        case .altStore: return "AltStore"
        case .bariStore: return "BariStore"
        case .file: return "Download the file"
        }
    }
    enum Store { case sideStore, altStore, unknown }
    /// With SideStore inside, Omni itself answers SideStore's links, so a separate SideStore can't be reached by one.
    static func choices(bundled: Bool) -> [StrataInstaller] { bundled ? [.builtIn, .bariStore, .file] : [.sideStore, .altStore, .bariStore, .file] }
    /// Nil when it can't be told, so the person is asked. `reachable` is whether a SideStore app is on this iPhone.
    static func known(bundled: Bool, store: Store, reachable: Bool, chosen: String?) -> StrataInstaller? {
        if let own = chosen.flatMap({ StrataInstaller(rawValue: $0) }), choices(bundled: bundled).contains(own) { return own }
        if bundled { return .builtIn }
        if store == .altStore { return .altStore }
        return store == .sideStore && reachable ? .sideStore : nil
    }
}

/// How this copy's app extensions were signed. SideStore asks about them at every install, and the same answer keeps things as they are.
enum StrataExtensions: Equatable {
    case mainProfile, ownIDs, missing, unknown
    /// `main` and `part` are the signing files of Omni and of its LiveProcess extension.
    static func read(main: Data?, part: Data?, installed: Bool) -> StrataExtensions {
        guard installed else { return .missing }
        guard let one = main.flatMap(name), let two = part.flatMap(name) else { return .unknown }
        return one == two ? .mainProfile : .ownIDs
    }
    private static func name(_ data: Data) -> String? {
        guard data.count < 4_000_000, let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let values = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil) as? [String: Any]
        return values?["UUID"] as? String
    }
    /// The words to look for in SideStore's question.
    var answer: String { self == .ownIDs ? "Register App ID for Each Extension" : "Use Main Profile" }
    var note: String {
        switch self {
        case .mainProfile, .ownIDs: return "Same as your installed Omni"
        case .missing: return "Your Omni has no extensions. Keeping games open needs them"
        case .unknown: return "Couldn’t read your installed Omni. This is LiveContainer’s advice"
        }
    }
}
