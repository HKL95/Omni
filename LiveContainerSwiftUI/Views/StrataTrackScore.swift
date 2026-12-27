import Foundation

/// Guesses which of a game's own sound files is its theme, from names and sizes alone.
enum StrataTrackScore {
    static let types: Set<String> = ["m4a", "mp3", "aac", "caf", "wav", "aif", "aiff", "flac", "ogg", "opus", "m4b", "bfstm", "bwav"]
    private static let good: [(String, Double)] = [
        ("maintheme", 110), ("titletheme", 110), ("titlescreen", 100), ("mainmenu", 90), ("title", 80), ("theme", 70), ("menu", 55),
        ("opening", 45), ("intro", 40), ("bgm", 35), ("music", 30), ("song", 20), ("soundtrack", 20), ("lobby", 25), ("home", 15)]
    private static let bad = ["sfx", "effect", "voice", "dialog", "speech", "click", "button", "footstep", "explosion", "hit", "jingle", "gameover", "ambien", "silence", "narrat"]
    /// Nintendo's own short forms, only at the start of a name.
    private static let badStart = ["se", "sfx", "vo", "amb"]
    /// nil when it can't be music.
    static func score(path: String, bytes: Int64) -> Double? {
        let url = URL(fileURLWithPath: path)
        guard types.contains(url.pathExtension.lowercased()), bytes >= 60_000, bytes <= 120_000_000 else { return nil }
        func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let name = plain(url.deletingPathExtension().lastPathComponent)
        let folder = plain(url.deletingLastPathComponent().path)
        var value = 0.0
        for (word, points) in good where name.contains(word) { value += points }
        if folder.hasSuffix("music") || folder.contains("bgm") || folder.contains("soundtrack") { value += 25 }
        for word in bad where name.contains(word) { value -= 60 }
        let first = url.lastPathComponent.lowercased().split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        if badStart.contains(first) { value -= 60 }
        if ["sfx", "voice", "sounds", "effects"].contains(where: { folder.hasSuffix($0) }) { value -= 30 }
        // Longer pieces are more likely to be music than effects.
        value += min(24, log2(Double(bytes) / 60_000) * 4)
        return value
    }
    /// The best candidates, best first.
    static func best(_ files: [(path: String, bytes: Int64)], limit: Int) -> [String] {
        var rows: [(path: String, points: Double)] = []
        for file in files {
            if let points = score(path: file.path, bytes: file.bytes), points > 0 { rows.append((path: file.path, points: points)) }
        }
        rows.sort { (a: (path: String, points: Double), b: (path: String, points: Double)) -> Bool in
            if a.points != b.points { return a.points > b.points }
            return a.path < b.path
        }
        return rows.prefix(limit).map { $0.path }
    }
}
