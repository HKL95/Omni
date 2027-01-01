import Foundation

/// When Omni refreshes by itself.
enum StrataRefreshPolicy {
    static let day: TimeInterval = 86_400
    static let choices = Array(1...6)
    /// Older versions counted the days since the last refresh; Shortcuts still do.
    static func daysLeft(saved: Int?, interval: Int?) -> Int { min(6, max(1, saved ?? interval.map { 7 - $0 } ?? 3)) }
    static func interval(daysLeft: Int) -> Int { max(1, min(5, 7 - daysLeft)) }

    /// SideStore refreshes by giving iOS a new permission file; the one inside the app stays the old one.
    /// So the time left counts from the last refresh when that came after it.
    static func expiry(made: Date?, until: Date?, lastSuccess: Date?) -> Date? {
        guard let until else { return nil }
        guard let made, let lastSuccess, lastSuccess > made, until > made else { return until }
        return max(until, lastSuccess.addingTimeInterval(until.timeIntervalSince(made)))
    }
    /// The moment from which a refresh is wanted.
    static func due(expiry: Date?, lastSuccess: Date?, daysLeft: Int) -> Date {
        if let expiry { return expiry.addingTimeInterval(-Double(daysLeft) * day) }
        return lastSuccess?.addingTimeInterval(Double(7 - daysLeft) * day) ?? .distantPast
    }
    /// After a try, it waits six hours; one in the last day.
    static func pause(now: Date, expiry: Date?) -> TimeInterval {
        if let expiry, expiry.timeIntervalSince(now) < day { return 3_600 }
        return 6 * 3_600
    }
    static func wants(now: Date, expiry: Date?, lastSuccess: Date?, lastAttempt: Date?, daysLeft: Int) -> Bool {
        guard now >= due(expiry: expiry, lastSuccess: lastSuccess, daysLeft: daysLeft) else { return false }
        guard let lastAttempt, lastAttempt <= now else { return true }
        return now.timeIntervalSince(lastAttempt) >= pause(now: now, expiry: expiry)
    }
    /// When iOS may next start Omni in the background for it.
    static func background(now: Date, expiry: Date?, lastSuccess: Date?, lastAttempt: Date?, daysLeft: Int) -> Date {
        let again = lastAttempt.map { $0.addingTimeInterval(pause(now: now, expiry: expiry)) } ?? now
        return max(due(expiry: expiry, lastSuccess: lastSuccess, daysLeft: daysLeft), again, now.addingTimeInterval(60))
    }
    /// Never at night, and always earlier rather than later.
    static func daytime(_ date: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        guard hour < 9 || hour >= 22 else { return date }
        let day = hour < 9 ? calendar.date(byAdding: .day, value: -1, to: date) ?? date : date
        return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day) ?? date
    }

    // MARK: Mobile data

    enum Step: Equatable { case install, needsMobileDataOff, needsVPN }
    /// iOS takes a new profile only from its own address, and over mobile data refuses that connection, or leaves it
    /// hanging, until mobile data is off for a moment. So it isn't even tried then.
    static func installStep(mobileOnly: Bool, tunnelAnswers: Bool) -> Step {
        mobileOnly ? .needsMobileDataOff : tunnelAnswers ? .install : .needsVPN
    }
    static let preparedLasts: TimeInterval = 12 * 3_600
    /// A prepared refresh is only for the installed copy of Strata it was made for, and only while it is recent.
    static func preparedIsUsable(made: Date, expires: Date, folder: String, installedFolder: String, installedExpiry: Date?, now: Date) -> Bool {
        let age = now.timeIntervalSince(made)
        return folder == installedFolder && age >= -300 && age < preparedLasts && expires > now && expires >= (installedExpiry ?? .distantPast).addingTimeInterval(-60)   // Apple gives the same one again for half a day
    }
    static func left(_ expiry: Date, now: Date) -> String {
        let left = expiry.timeIntervalSince(now), days = Int(left / day)
        if left <= 0 { return "Expired" }
        if days >= 1 { return days == 1 ? "1 day left" : "\(days) days left" }
        let hours = max(1, Int(left / 3_600))
        return hours == 1 ? "1 hour left" : "\(hours) hours left"
    }
}

/// Who refreshes and updates Omni. Automatic takes the SideStore that is there, else BariStore.
enum StrataRefresher: String, CaseIterable {
    case automatic, omni, sideStore, bariStore
    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .omni: return "Omni itself"
        case .sideStore: return "SideStore"
        case .bariStore: return "BariStore"
        }
    }
    static func resolve(chosen: String?, bundled: Bool, sideStoreApp: Bool, signedIn: Bool = false) -> StrataRefresher {
        if let own = chosen.flatMap({ StrataRefresher(rawValue: $0) }), own != .automatic { return own }
        // Signed in and paired in Omni: no other app is needed.
        return signedIn ? .omni : bundled || sideStoreApp ? .sideStore : .bariStore
    }
}
