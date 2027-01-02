import Foundation

/// A look through an unpacked mod before anything is added. It finds what a mod has no business holding; it is not
/// an antivirus and can't tell what game data does. Pure, so Tests/mod-tests compiles it alone.
enum StrataModScan {
    struct Item { var path: String; var size: Int64; var head: [UInt8] }
    enum Level: Int, Comparable {
        case passed, warning, blocked
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }
    struct Check: Identifiable, Equatable {
        var title: String
        var level: Level
        var detail: String
        var id: String { title }
    }
    static func level(_ checks: [Check]) -> Level { checks.map(\.level).max() ?? .passed }

    /// Mach-O (one or several chips), Windows, Linux and Android programs, and scripts, by their first bytes.
    static func isProgram(_ head: [UInt8]) -> Bool {
        let marks: [[UInt8]] = [[0xcf, 0xfa, 0xed, 0xfe], [0xfe, 0xed, 0xfa, 0xcf], [0xce, 0xfa, 0xed, 0xfe], [0xfe, 0xed, 0xfa, 0xce], [0xca, 0xfe, 0xba, 0xbe],
                                [0x4d, 0x5a], [0x7f, 0x45, 0x4c, 0x46], [0x64, 0x65, 0x78, 0x0a], [0x23, 0x21, 0x2f]]
        return marks.contains { head.starts(with: $0) }
    }
    private static let programEndings: Set<String> = ["dylib", "deb", "exe", "dll", "apk", "ipa", "app", "bat", "cmd", "sh", "ps1", "vbs", "jar", "msi", "scr", "so", "mobileconfig", "mobileprovision", "p12", "shortcut"]
    private static let archiveEndings: Set<String> = ["zip", "7z", "rar", "tar", "gz", "xz"]

    private static func names(_ items: [Item]) -> String {
        let shown = items.prefix(3).map { ($0.path as NSString).lastPathComponent }.joined(separator: ", ")
        return items.count > 3 ? shown + " and \(items.count - 3) more" : shown
    }
    /// `packed` is the size of the download before unpacking; 0 when it was not an archive.
    static func scan(_ items: [Item], packed: Int64) -> [Check] {
        var checks: [Check] = []
        func add(_ title: String, _ found: [Item], _ level: Level, _ clean: String, _ dirty: String) {
            checks.append(Check(title: title, level: found.isEmpty ? .passed : level, detail: found.isEmpty ? clean : dirty + ": " + names(found)))
        }
        add("Programs", items.filter { isProgram($0.head) }, .blocked, "None inside", "Holds programs, which a mod has no need for")
        add("Risky file types", items.filter { programEndings.contains(($0.path as NSString).pathExtension.lowercased()) && !isProgram($0.head) }, .warning, "None", "Left for you to judge, and not added")
        add("Hidden paths", items.filter { !StrataModLogic.inside($0.path) }, .blocked, "Everything stays in its folder", "Points outside its folder")
        add("Packed inside", items.filter { archiveEndings.contains(($0.path as NSString).pathExtension.lowercased()) }, .warning, "No archives within", "Archives within aren’t opened or checked")
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        let bomb = total > 6_000_000_000 || items.count > 100_000 || (packed > 0 && total > 200_000_000 && total / packed > 200)
        checks.append(Check(title: "Size", level: bomb ? .blocked : .passed, detail: bomb ? "Unpacks far larger than a mod should" : "\(items.count) file\(items.count == 1 ? "" : "s"), reasonable"))
        return checks
    }
}
