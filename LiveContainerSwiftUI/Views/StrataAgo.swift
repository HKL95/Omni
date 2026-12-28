import Foundation

/// Times in the one unit that says enough: 5 min, 3 h, 2 d, 4 wk.
enum StrataAgo {
    static func short(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 60 else { return "Now" }
        let minutes = Int(min(seconds, 3.2e9) / 60), hours = minutes / 60, days = hours / 24
        if minutes < 60 { return "\(minutes) min" }
        if hours < 24 { return "\(hours) h" }
        if days < 14 { return "\(days) d" }
        if days < 60 { return "\(days / 7) wk" }
        return days < 365 ? "\(days / 30) mo" : "\(days / 365) yr"
    }
    static func short(_ date: Date, now: Date = Date()) -> String { short(now.timeIntervalSince(date)) }
    /// "3 h ago", or "just now".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let text = short(date, now: now)
        return text == "Now" ? "just now" : text + " ago"
    }
    /// What is left until a date.
    static func left(_ date: Date, now: Date = Date()) -> String {
        let seconds = date.timeIntervalSince(now)
        return seconds <= 0 ? "Expired" : seconds < 60 ? "1 min" : short(seconds)
    }
}
