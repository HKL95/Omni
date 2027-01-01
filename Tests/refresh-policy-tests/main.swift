import Foundation

typealias Policy = StrataRefreshPolicy
func check(_ value: Bool, _ name: String) { if !value { print("failed: " + name); exit(1) } }
let now = Date(timeIntervalSince1970: 1_798_000_000), day = Policy.day
check(Policy.daysLeft(saved: nil, interval: nil) == 3 && Policy.daysLeft(saved: nil, interval: 5) == 2 && Policy.daysLeft(saved: 9, interval: 1) == 6, "days left")
for left in Policy.choices { check((1...5).contains(Policy.interval(daysLeft: left)), "interval") }
// The time left follows a refresh, which doesn't change the file in the app.
let made = now.addingTimeInterval(-5 * day), until = made.addingTimeInterval(7 * day)
check(Policy.expiry(made: made, until: until, lastSuccess: nil) == until, "never refreshed")
check(Policy.expiry(made: made, until: until, lastSuccess: made.addingTimeInterval(-day)) == until, "refreshed before this one was installed")
check(Policy.expiry(made: made, until: until, lastSuccess: now) == now.addingTimeInterval(7 * day), "refreshed today")
check(Policy.expiry(made: nil, until: until, lastSuccess: now) == until && Policy.expiry(made: made, until: nil, lastSuccess: now) == nil, "unknown")
func wants(_ left: Double, _ days: Int, tried hours: Double? = nil) -> Bool {
    Policy.wants(now: now, expiry: now.addingTimeInterval(left * day), lastSuccess: nil, lastAttempt: hours.map { now.addingTimeInterval(-$0 * 3600) }, daysLeft: days)
}
for days in Policy.choices { check(!wants(Double(days) + 0.01, days) && wants(Double(days), days), "due at \(days)") }
check(!wants(2, 3, tried: 5.9) && wants(2, 3, tried: 6), "tries again after six hours")
check(!wants(0.5, 3, tried: 0.9) && wants(0.5, 3, tried: 1), "sooner in the last day")
check(wants(2, 3, tried: -5), "a clock that was set back")
check(Policy.wants(now: now, expiry: nil, lastSuccess: nil, lastAttempt: nil, daysLeft: 3), "nothing known")
check(!Policy.wants(now: now, expiry: nil, lastSuccess: now.addingTimeInterval(-3 * day), lastAttempt: nil, daysLeft: 3), "no expiry, refreshed lately")
check(Policy.background(now: now, expiry: now.addingTimeInterval(5 * day), lastSuccess: nil, lastAttempt: nil, daysLeft: 3) == now.addingTimeInterval(2 * day), "background waits")
check(Policy.background(now: now, expiry: now, lastSuccess: nil, lastAttempt: nil, daysLeft: 3) == now.addingTimeInterval(60), "background soon")
check(Policy.left(now.addingTimeInterval(1.5 * day), now: now) == "1 day left" && Policy.left(now.addingTimeInterval(7200), now: now) == "2 hours left" && Policy.left(now, now: now) == "Expired", "words")
print("PASS refresh policy")

// Who refreshes: a choice in Settings wins; Automatic takes the SideStore that is there.
precondition(StrataRefresher.resolve(chosen: nil, bundled: true, sideStoreApp: false) == .sideStore)
precondition(StrataRefresher.resolve(chosen: "automatic", bundled: false, sideStoreApp: true) == .sideStore)
precondition(StrataRefresher.resolve(chosen: nil, bundled: false, sideStoreApp: false) == .bariStore)
precondition(StrataRefresher.resolve(chosen: "bariStore", bundled: true, sideStoreApp: true) == .bariStore)
precondition(StrataRefresher.resolve(chosen: "sideStore", bundled: false, sideStoreApp: false) == .sideStore)
precondition(StrataRefresher.resolve(chosen: nil, bundled: true, sideStoreApp: false, signedIn: true) == .omni)
precondition(StrataRefresher.resolve(chosen: "sideStore", bundled: false, sideStoreApp: false, signedIn: true) == .sideStore)
precondition(StrataRefreshPolicy.installStep(mobileOnly: false, tunnelAnswers: false) == .needsVPN)
print("PASS: the refresher is chosen.")
