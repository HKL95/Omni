import Foundation

var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27))!.timeIntervalSince1970
func stretch(_ id: String, _ key: String, start: Double, seconds: Double, real: Double? = nil, done: Bool = true) -> StrataPlaytimeLog.Stretch {
    .init(id: id, key: key, start: start, updated: start + (real ?? seconds), seconds: seconds, done: done)
}
var log = StrataPlaytimeLog()
// Half an hour before and after midnight.
log.add(stretch("1", "zelda", start: midnight - 1800, seconds: 3600), calendar: calendar)
precondition(log.totals["zelda"] == 3600 && log.days["2026-12-26"]?["zelda"] == 1800 && log.days["2026-12-27"]?["zelda"] == 1800)
// The same file twice, a moment's play, and a clock that ran wild.
log.add(stretch("1", "zelda", start: midnight - 1800, seconds: 3600), calendar: calendar)
log.add(stretch("2", "zelda", start: midnight, seconds: 4), calendar: calendar)
log.add(stretch("3", "mario", start: midnight, seconds: 90_000, real: 60), calendar: calendar)
precondition(log.totals["zelda"] == 3600 && log.totals["mario"] == 65)
let week = log.week(today: Date(timeIntervalSince1970: midnight + 3600), calendar: calendar)
precondition(week.count == 7 && week[6].seconds == 1865 && week[5].seconds == 1800 && week[0].seconds == 0)
precondition(!stretch("4", "a", start: 0, seconds: 60, done: false).finished(100) && stretch("4", "a", start: 0, seconds: 60, done: false).finished(400))
let read = try JSONDecoder().decode(StrataPlaytimeLog.self, from: JSONEncoder().encode(log)); precondition(read == log)
log.forget("zelda"); precondition(log.totals["zelda"] == nil && log.days["2026-12-26"]?["zelda"] == nil && log.totals["mario"] == 65)
precondition(StrataPlaytimeLog.text(30) == "< 1 min" && StrataPlaytimeLog.text(3600) == "1 h" && StrataPlaytimeLog.text(3900) == "1 h 5 min")
// What the game's side writes.
let objc = #"{"id":"x","key":"local:a.app","start":1000,"updated":1030.5,"seconds":30.5,"done":false}"#
let written = try JSONDecoder().decode(StrataPlaytimeLog.Stretch.self, from: Data(objc.utf8)); precondition(written.seconds == 30.5)

// Messages arrive in pieces and together, and rubbish is skipped.
let game = StrataPlayMessage.Game(bundle: "a.b", name: "Mario Kart")
let hello = StrataPlayMessage(kind: .hello, id: "1", name: String(repeating: "n", count: 90), address: "10.0.0.2", games: [game])
let invite = StrataPlayMessage(kind: .invite, game: game)
let all = hello.line! + Data("rubbish\n".utf8) + invite.line!
var buffer = Data(), got: [StrataPlayMessage] = []
for byte in all { buffer.append(byte); got += StrataPlayMessage.take(from: &buffer) }
precondition(got.count == 2 && got[0].name.count == 24 && got[0].games == [game] && got[1] == invite && buffer.isEmpty)
buffer = all; precondition(StrataPlayMessage.take(from: &buffer).count == 2)
precondition(StrataPlayMessage.same(game, .init(bundle: "c.d", name: "mario-kart")) && !StrataPlayMessage.same(game, .init(bundle: "c.d", name: "Zelda")))
var streak = StrataPlaytimeLog()
let noon = Date(timeIntervalSince1970: midnight + 12 * 3600)
for back in [1, 2, 3, 5] { streak.days[StrataPlaytimeLog.day(noon.addingTimeInterval(Double(-back) * 86_400), calendar)] = ["zelda": 600] }
precondition(streak.streak(today: noon, calendar: calendar) == 3)
streak.days[StrataPlaytimeLog.day(noon, calendar)] = ["zelda": 30]
precondition(streak.streak(today: noon, calendar: calendar) == 3)
streak.days[StrataPlaytimeLog.day(noon, calendar)] = ["zelda": 90]
precondition(streak.streak(today: noon, calendar: calendar) == 4 && StrataPlaytimeLog().streak(today: noon, calendar: calendar) == 0)
var drain = StrataPlaytimeLog()
drain.add(.init(id: "b1", key: "zelda", start: midnight, updated: midnight + 3600, seconds: 3600, done: true, battery: 20, drained: 3600), calendar: calendar)
drain.add(.init(id: "b2", key: "zelda", start: midnight, updated: midnight + 600, seconds: 600, done: true), calendar: calendar)
precondition(drain.battery?["zelda"] == 20 && drain.drain("zelda") == 20)
let old = try! JSONDecoder().decode(StrataPlaytimeLog.self, from: Data(#"{"totals":{},"last":{},"days":{},"counted":[]}"#.utf8))
precondition(old.battery == nil && old.drain("zelda") == nil)
drain.forget("zelda")
precondition(drain.battery?["zelda"] == nil)
print("PASS: playtime and messages.")
