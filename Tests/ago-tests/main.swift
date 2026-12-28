import Foundation
let minute = 60.0, hour = 3600.0, day = 86_400.0
for (seconds, text) in [(0, "Now"), (59, "Now"), (minute, "1 min"), (59 * minute + 59, "59 min"), (hour, "1 h"), (23.9 * hour, "23 h"), (day, "1 d"), (13.9 * day, "13 d"), (14 * day, "2 wk"), (59 * day, "8 wk"), (60 * day, "2 mo"), (364 * day, "12 mo"), (800 * day, "2 yr"), (-5, "Now"), (Double.infinity, "Now"), (Double.greatestFiniteMagnitude, "101 yr")] {
    precondition(StrataAgo.short(seconds) == text, "\(seconds): \(StrataAgo.short(seconds))")
}
let now = Date(timeIntervalSince1970: 1_800_000_000)
precondition(StrataAgo.ago(now, now: now) == "just now")
precondition(StrataAgo.ago(now.addingTimeInterval(-3 * hour), now: now) == "3 h ago")
// A clock that was set back must not show a time from the future.
precondition(StrataAgo.ago(now.addingTimeInterval(hour), now: now) == "just now")
precondition(StrataAgo.left(now, now: now) == "Expired")
precondition(StrataAgo.left(now.addingTimeInterval(20), now: now) == "1 min")
precondition(StrataAgo.left(now.addingTimeInterval(6.5 * day), now: now) == "6 d")
print("Times read well.")
