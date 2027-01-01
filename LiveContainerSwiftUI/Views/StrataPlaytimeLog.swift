import Foundation

/// Hours played per game. Each stretch of play is one small file, written while playing; finished ones are added up here.
struct StrataPlaytimeLog: Codable, Equatable {
    struct Stretch: Codable, Equatable {
        var id: String
        var key: String
        /// Seconds since 1970.
        var start: Double
        var updated: Double
        var seconds: Double
        var done: Bool
        /// Percent of the battery used while not charging, and the seconds that was measured over. Older files have neither.
        var battery: Double? = nil
        var drained: Double? = nil
        /// A game that closed unexpectedly never says it is done.
        func finished(_ now: Double) -> Bool { done || now - updated > 180 }
    }
    var totals: [String: Double] = [:]
    /// Per game: battery percent used, and the seconds off the charger. Optional so that an older log still reads.
    var battery: [String: Double]?
    var drained: [String: Double]?
    var last: [String: Double] = [:]
    /// Seconds per day ("2026-12-27") and game.
    var days: [String: [String: Double]] = [:]
    /// Added already, in case a file could not be removed.
    var counted: [String] = []

    static func day(_ date: Date, _ calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    mutating func add(_ stretch: Stretch, calendar: Calendar = .current) {
        guard !counted.contains(stretch.id) else { return }
        counted = Array((counted + [stretch.id]).suffix(60))
        // Never more than the time that really passed.
        let seconds = min(stretch.seconds, stretch.updated - stretch.start + 5)
        guard seconds >= 10, !stretch.key.isEmpty else { return }
        totals[stretch.key, default: 0] += seconds
        if let percent = stretch.battery, let time = stretch.drained, time > 0, percent >= 0, percent <= 100 {
            battery = battery ?? [:]; drained = drained ?? [:]
            battery?[stretch.key, default: 0] += percent
            drained?[stretch.key, default: 0] += min(time, seconds)
        }
        last[stretch.key] = max(last[stretch.key] ?? 0, stretch.updated)
        // Play past midnight belongs to both days.
        var from = Date(timeIntervalSince1970: stretch.start), left = seconds
        while left > 0 {
            let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: from)) ?? from.addingTimeInterval(86_400)
            let part = min(left, max(1, next.timeIntervalSince(from)))
            days[Self.day(from, calendar), default: [:]][stretch.key, default: 0] += part
            left -= part; from = next
        }
        for old in days.keys.sorted().dropLast(90) { days[old] = nil }
    }
    mutating func forget(_ key: String) {
        totals[key] = nil; last[key] = nil; battery?[key] = nil; drained?[key] = nil
        for day in days.keys { days[day]?[key] = nil }
    }
    /// Seconds played on each of the last seven days, today last.
    func week(_ key: String? = nil, today: Date = Date(), calendar: Calendar = .current) -> [(date: Date, seconds: Double)] {
        (0..<7).reversed().map { back in
            let date = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            let played = days[Self.day(date, calendar)] ?? [:]
            let seconds = key.map { played[$0] ?? 0 } ?? played.values.reduce(0, +)
            return (date: date, seconds: seconds)
        }
    }
    /// Days played in a row. Today only counts once something was played, so a streak lasts until the day is over.
    func streak(today: Date = Date(), calendar: Calendar = .current) -> Int {
        func played(_ back: Int) -> Bool {
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return false }
            return (days[Self.day(date, calendar)] ?? [:]).values.reduce(0, +) >= 60
        }
        var count = played(0) ? 1 : 0, back = 1
        while played(back) { count += 1; back += 1 }
        return count
    }
    /// Percent an hour, once there is enough to go by. iOS reports the battery in steps of 5%.
    func drain(_ key: String) -> Double? {
        guard let percent = battery?[key], let time = drained?[key], time >= 1800, percent > 0 else { return nil }
        return percent / time * 3600
    }
    static func text(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return seconds > 0 ? "< 1 min" : "0 min" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 || minutes >= 6000 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
