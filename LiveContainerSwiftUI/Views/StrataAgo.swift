import Foundation

/// How long ago something was, in the one unit that says it best: minutes, then hours, days, months.
enum StrataAgo {
    private static func parts(_ seconds: TimeInterval) -> (Int, String, String)? {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return nil }
        if minutes < 60 { return (minutes, "min", "m") }
        if minutes < 24 * 60 { return (minutes / 60, "h", "h") }
        let days = minutes / (24 * 60)
        if days < 60 { return (days, "d", "d") }
        return (days / 30, "mo", "mo")
    }
    /// "5 min ago"
    static func text(_ date: Date, now: Date = Date()) -> String {
        parts(now.timeIntervalSince(date)).map { "\($0.0) \($0.1) ago" } ?? "just now"
    }
    /// "5m", for a tile as big as an icon.
    static func short(_ date: Date, now: Date = Date()) -> String {
        parts(now.timeIntervalSince(date)).map { "\($0.0)\($0.2)" } ?? "Now"
    }
    /// "6 d", what is left until a date.
    static func left(_ date: Date, now: Date = Date()) -> String {
        let seconds = date.timeIntervalSince(now)
        return seconds <= 0 ? "Expired" : parts(seconds).map { "\($0.0) \($0.1)" } ?? "1 min"
    }
}
