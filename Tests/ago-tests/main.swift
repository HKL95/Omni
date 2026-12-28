import Foundation
let now = Date(timeIntervalSince1970: 1_800_000_000)
func ago(_ seconds: Double) -> Date { now.addingTimeInterval(-seconds) }
let hour = 3600.0, day = 86_400.0
for (seconds, text, short) in [(0, "just now", "Now"), (59, "just now", "Now"), (60, "1 min ago", "1m"), (59 * 60 + 59, "59 min ago", "59m"), (hour, "1 h ago", "1h"), (23.9 * hour, "23 h ago", "23h"),
                               (day, "1 d ago", "1d"), (59 * day, "59 d ago", "59d"), (60 * day, "2 mo ago", "2mo"), (-500, "just now", "Now")] as [(Double, String, String)] {
    precondition(StrataAgo.text(ago(seconds), now: now) == text && StrataAgo.short(ago(seconds), now: now) == short, text)
}
precondition(StrataAgo.left(ago(-6.5 * day), now: now) == "6 d" && StrataAgo.left(ago(-5 * hour), now: now) == "5 h" && StrataAgo.left(ago(-20), now: now) == "1 min" && StrataAgo.left(ago(1), now: now) == "Expired")
print("PASS: Times are told in the unit that fits.")
