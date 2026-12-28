import Foundation

let fm = FileManager.default
let work = fm.temporaryDirectory.appendingPathComponent("omni-saves-" + UUID().uuidString)
defer { try? fm.removeItem(at: work) }
func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); try? fm.removeItem(at: work); exit(1) } }
func fails(_ what: String, line: Int = #line, _ body: () throws -> Void) { do { try body(); check(false, what, line: line) } catch {} }
func write(_ url: URL, _ text: String, at time: Double = 1_760_000_000) throws {
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url); try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: url.path)
}
func text(_ url: URL) -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }
func files(_ url: URL) -> [String] { (fm.enumerator(atPath: url.path)?.allObjects as? [String] ?? []).sorted() }

let cloud = work.appendingPathComponent("Sync/Games"), earlier = work.appendingPathComponent("Sync/Saves")
var clock = Date(timeIntervalSince1970: 1_800_000_000)
final class Phone {
    let store: StrataSaveStore; var game: StrataSaveGame
    init(_ name: String, bundle: String = "com.zelda", title: String = "Zelda: Echoes™") throws {
        let url = work.appendingPathComponent(name + "/Data/" + name + "-container")
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        game = StrataSaveGame(bundle: bundle, name: StrataSaveGame.clean(title), rawName: "raw " + name, folder: name + "-container", url: url)
        store = try StrataSaveStore(root: cloud, state: work.appendingPathComponent(name + "/State"), device: name, old: earlier)
        store.now = { clock }
    }
    func path(_ name: String) -> URL { game.url.appendingPathComponent(name) }
    func report() throws -> StrataSaveStore.Report { try store.report(game, shelves: store.shelves(), games: [game]) }
    @discardableResult func backUp(_ kind: String = "manual") throws -> StrataSaveStore.Backup {
        clock += 60
        let snapshot = try store.snapshot(game, include: StrataSaveStore.include(report().latest)); defer { store.discard(snapshot) }
        return try store.store(snapshot, of: game, kind: kind, shelves: store.shelves(), games: [game])
    }
    func restore(_ backup: StrataSaveStore.Backup? = nil) throws {
        guard let backup = try backup ?? report().latest else { throw StrataSaveError("none") }
        let fetched = try store.fetch(backup, for: game); defer { store.discard(fetched) }
        try store.replace(game, with: fetched, from: backup)
    }
}

// Names match the script's.
check(StrataSaveGame.clean("Zelda: Echoes™ ") == "Zelda - Echoes", "clean")
check(StrataSaveGame.clean("Mario/Luigi*?.app") == "Mario - Luigi", "clean 2")
check(StrataSaveGame.safe("a/b:c") == "a_b_c", "safe")
check(StrataSaveFiles.usable(["../x"]) == nil && StrataSaveFiles.usable([]) == nil && StrataSaveFiles.usable(["LCContainerInfo.plist"]) == nil, "paths")
check(StrataSaveFiles.usable(["Documents/Save/", "documents/save/a"])! == ["documents/save"], "nested paths")
check(StrataSaveStore.realName(".Manifest.json.icloud") == "Manifest.json", "placeholder")

let one = try Phone("one"), two = try Phone("two")
check(try one.report().state == .none, "no save")
fails("backing up nothing") { try one.backUp() }
try write(one.path("Documents/Save/0/game.sav"), "heart 1")
try write(one.path("Documents/Save/0/meta.bin"), "m")
try write(one.path("Documents/Save/tmp/cache"), "junk")
try write(one.path("Documents/env.txt"), "DM_LAUNCHER=0")
try write(one.path("Library/other"), "keep")
check(try one.report().state == .first, "first")
check(try !one.store.changed(one.game), "no baseline, no automatic backup")
let first = try one.backUp()
check(first.url.path.hasPrefix(cloud.path + "/Zelda - Echoes/Saves/"), "folder " + first.url.path)
check(files(first.url) == ["Data", "Data/Documents", "Data/Documents/Save", "Data/Documents/Save/0", "Data/Documents/Save/0/game.sav", "Data/Documents/Save/0/meta.bin", "Manifest.json"], "layout \(files(first.url))")
check(first.manifest.revision == 1 && first.manifest.parent == nil && first.manifest.files == 2, "manifest")
let fresh = try StrataSaveStore(root: cloud, state: work.appendingPathComponent("one/State"), device: "one")
check(try fresh.shelves().first?.backups.first?.manifest == first.manifest, "read back")
check(try one.report().state == .same, "same")

// A second device with nothing gets it, then goes back and forth.
check(try two.report().state == .older, "older when nothing here")
try write(two.path("Documents/env.txt"), "mine"); try two.restore()
check(text(two.path("Documents/Save/0/game.sav")) == "heart 1" && text(two.path("Documents/env.txt")) == "mine", "restored")
check(!files(two.game.url).contains { $0.hasPrefix(".omni") }, "nothing left behind")
check(try two.report().state == .same, "same after restore")
try write(two.path("Documents/Save/0/game.sav"), "heart 1", at: 1_770_000_000)
check(try two.report().state == .same, "same content written again is no change")
try write(two.path("Documents/Save/0/game.sav"), "heart 2", at: 1_770_000_000)
try fm.removeItem(at: two.path("Documents/Save/0/meta.bin"))
check(try two.report().state == .newer && two.store.changed(two.game), "newer")
check(try two.backUp().manifest.revision == 2, "revision 2")
check(try one.report().state == .older, "older")
try one.restore()
check(text(one.path("Documents/Save/0/game.sav")) == "heart 2" && !fm.fileExists(atPath: one.path("Documents/Save/0/meta.bin").path), "removed file is gone")
check(text(one.path("Documents/Save/tmp/cache")) == "junk" && text(one.path("Library/other")) == "keep" && text(one.path("Documents/env.txt")) == "DM_LAUNCHER=0", "the rest stays")

// Both played.
try write(one.path("Documents/Save/0/game.sav"), "heart 3 one", at: 1_780_000_000); try write(two.path("Documents/Save/0/game.sav"), "heart 3 two", at: 1_780_000_100)
try one.backUp(); check(try two.report().state == .both, "both changed")
// Both backed up at the same moment, before iCloud showed either the other's.
let three = try Phone("three", bundle: "com.mario", title: "Mario"), four = try Phone("four", bundle: "com.mario", title: "Mario")
try write(three.path("Data/Documents/Save/a"), "1"); try three.backUp(); try four.restore()
try write(three.path("Data/Documents/Save/a"), "three", at: 1_780_000_000); try write(four.path("Data/Documents/Save/a"), "four", at: 1_780_000_000)
let hidden = work.appendingPathComponent("hidden"), theirs = try three.backUp()
try fm.moveItem(at: theirs.url, to: hidden); let mine = try four.backUp(); try fm.moveItem(at: hidden, to: theirs.url)
check(theirs.manifest.revision == mine.manifest.revision, "same revision")
check(try four.report().state == .same && three.report().state == .both, "parallel backups are noticed")

// Damaged or incomplete backups never touch the save.
let before = text(one.path("Documents/Save/0/game.sav")), latest = try one.report().latest!
try write(latest.url.appendingPathComponent("Data/Documents/Save/0/game.sav"), "damaged")
fails("damaged") { try one.restore() }
try fm.removeItem(at: latest.url.appendingPathComponent("Data/Documents/Save/0/game.sav"))
fails("missing file") { try one.restore() }
fails("another game's") { _ = try three.store.fetch(latest, for: three.game) }
check(text(one.path("Documents/Save/0/game.sav")) == before && !one.store.interrupted(one.game), "untouched")

// A restore cut off between renames puts the old save back, also when it is cut off twice.
for step in 0..<3 {
    let five = try Phone("five\(step)", bundle: "com.five")
    let journal = five.path(".omni-restore")
    try write(journal.appendingPathComponent("plan.json"), #"{"old":["Documents/Save"],"new":["Data/Documents/Save","Documents/Save"]}"#)
    try write(step == 0 ? five.path("Documents/Save/a") : journal.appendingPathComponent("old/Documents/Save/a"), "old")
    try write(step == 2 ? five.path("Documents/Save/a") : journal.appendingPathComponent("new/Documents/Save/a"), "new")
    try write(step >= 1 ? five.path("Data/Documents/Save/b") : journal.appendingPathComponent("new/Data/Documents/Save/b"), "new")
    try five.store.recover(five.game); try five.store.recover(five.game)
    check(text(five.path("Documents/Save/a")) == "old" && !fm.fileExists(atPath: five.path("Data/Documents/Save").path) && !five.store.interrupted(five.game), "recover \(step)")
}

// Backups made by the script: no hashes, their own names, null values.
func script(_ folder: String, _ name: String, revision: String, parent: String = "null", data: [String: String], bundle: String = "com.old", status: String = "SUCCESS", played: String = "2025-10-09T08:53:20.000Z") throws {
    let url = earlier.appendingPathComponent(folder + "/" + name)
    for (path, value) in data { try write(url.appendingPathComponent("Data/" + path), value) }
    try write(url.appendingPathComponent("Manifest.json"), """
    {"version":"3.1.5","bundleId":"\(bundle)","containerName":"\(folder)","rawContainerName":"Old","sourceFolder":"ABC","backupType":"sync","device":"iPhone","createdAt":"2026-11-0\(revision == "null" ? "1" : revision)T10:00:00.123Z","sourceSaveDataTimestamp":"\(played)","revision":\(revision),"parentRevision":\(parent),"totalSizeKB":0,"files":[],"fileCount":\(data.count),"includedRelativePaths":["documents/save","data/documents/save"],"status":"\(status)"}
    """)
}
let old = try Phone("old", bundle: "com.old", title: "Old Game")
try write(old.path("Documents/Save/a"), "a")
try script("Renamed", "2026-11-02_x", revision: "2", data: ["Documents/Save/a": "a"])
check(try old.report().state == .same, "script backup linked by time")
check(try old.report().latest?.url.path == cloud.path + "/Renamed/Saves/2026-11-02_x" && !fm.fileExists(atPath: earlier.path), "moved to the game's folder, and the empty one is gone")
// Something unfinished or unknown stays where it is, and the same name is never replaced.
try write(earlier.appendingPathComponent("Renamed/half/Data/a"), "half"); try write(earlier.appendingPathComponent("notes.txt"), "mine")
try script("Renamed", "2026-11-02_x", revision: "2", data: ["Documents/Save/a": "other"])
_ = try old.store.shelves()
check(text(earlier.appendingPathComponent("Renamed/half/Data/a")) == "half" && text(earlier.appendingPathComponent("notes.txt")) == "mine" && text(cloud.appendingPathComponent("Renamed/Saves/2026-11-02_x/Data/Documents/Save/a")) == "a", "nothing lost or replaced")
try fm.removeItem(at: earlier)
try script("Renamed", "2026-11-03_x", revision: "3", parent: "2", data: ["Documents/Save/a": "b"], played: "2025-10-10T08:53:20.000Z")
check(try old.report().state == .older, "script backup is newer")
try script("Renamed", "2026-11-04_x", revision: "4", parent: "3", data: ["Documents/Save/a": "c"], status: "INCOMPLETE")
try old.restore(); check(text(old.path("Documents/Save/a")) == "b", "incomplete is skipped")
try write(old.path("Documents/Save/a"), "z", at: 1_790_000_000)
let next = try old.backUp(); check(next.manifest.revision == 5 && next.url.path.contains("/Renamed/"), "goes on in the script's folder")
let odd = try Phone("odd", bundle: "com.odd", title: "Odd"); try write(odd.path("Documents/Save/a"), "x")
try script("Odd", "2026-11-02_x", revision: "2", data: ["Documents/Save/a": "yy"], bundle: "com.odd", played: "2024-01-01T00:00:00.000Z")
check(try odd.report().state == .choose, "unknown saves are left to the person")
// The script backed up the save that is on this device, although Omni remembers an older number.
try write(old.path("Documents/Save/a"), "q", at: 1_792_000_000)
try script("Renamed", "2026-11-06_x", revision: "6", parent: "5", data: ["Documents/Save/a": "q"], played: "2026-10-14T17:46:40.000Z")
check(try old.report().state == .same, "the script's backup of this save")
try script("Renamed", "2026-11-07_x", revision: "7", parent: "6", data: ["Documents/Save/a": "q", "Documents/Save/b": "q"], played: "2026-10-14T17:46:40.000Z")
check(try old.report().state == .older, "one more file is another save")
// A name already used by another game.
let taken = try Phone("taken", bundle: "com.taken", title: "Odd"); try write(taken.path("Documents/Save/a"), "t")
check(try taken.backUp().url.path.contains("/Odd (com.taken)/"), "own folder")
check(try taken.report().state == .same && odd.report().backups.count == 1, "not mixed up")
// Missing in iCloud, and a manifest that can't be read yet.
try fm.removeItem(at: cloud.appendingPathComponent("Odd (com.taken)")); check(try taken.report().state == .missing, "missing")

// Two data folders of one app.
let twins = StrataSaveGame.named([.init(bundle: "b", name: "Game", rawName: "Main", folder: "1", url: work), .init(bundle: "b", name: "Game", rawName: "Second", folder: "2", url: work)])
check(twins.map { $0.name } == ["Game - Main", "Game - Second"], "twins")

// Only Omni's own old automatic copies are cleared, and unfinished backups.
let six = try Phone("six", bundle: "com.six", title: "Six")
for number in 0..<13 { try write(six.path("Documents/Save/a"), "\(number)", at: 1_760_000_000 + Double(number) * 100); try six.backUp(number == 0 ? "manual" : "auto") }
six.store.prune(try six.report().backups)
let left = try six.report(); check(left.backups.count == 11 && left.backups.last?.manifest.kind == "manual" && left.state == .same, "prune \(left.backups.count)")
fails("deleting something else") { try six.store.delete(.init(url: cloud, manifest: left.backups[0].manifest)) }
let cut = cloud.appendingPathComponent("Six/Saves/cut"); try write(cut.appendingPathComponent("Data/a"), "half")
try write(work.appendingPathComponent("six/State/unfinished.txt"), cut.path); six.store.tidy([six.game])
check(!fm.fileExists(atPath: cut.path), "unfinished backup removed")
try write(work.appendingPathComponent("six/State/unfinished.txt"), left.backups[0].url.path); six.store.tidy([six.game])
check(fm.fileExists(atPath: left.backups[0].url.path), "finished backup kept")
// Only the latest: nothing goes while the newest is damaged, while another save waits, or while a restore could still be undone.
let keepers = six.store, newest = try six.report().latest!
let saved = newest.url.appendingPathComponent("Data/Documents/Save/a"), good = text(saved)!
try write(saved, "xx"); fails("damaged newest") { try keepers.keepLatest(six.game, six.report()) }
check(try six.report().backups.count == 11, "all kept")
try write(saved, good)
clock += 60; try write(six.path("Documents/Save/a"), "undo", at: 1_761_000_000); try six.backUp("pre-restore")
check(try keepers.keepLatest(six.game, six.report()) == 10, "older ones go")
check(try six.report().backups.map(\.manifest.kind) == ["pre-restore", "auto"] && six.report().latest?.id == newest.id, "newest and today's safety copy stay")
clock += 90_000; check(try keepers.keepLatest(six.game, six.report()) == 1 && six.report().backups.map(\.id) == [newest.id], "safety copy goes after a day")
check(try keepers.keepLatest(six.game, six.report()) == 0, "nothing more")
let count = try two.report().backups.count
check(try two.report().state == .both && two.store.keepLatest(two.game, two.report()) == 0 && two.report().backups.count == count, "undecided saves keep everything")
// Saves of a game that is gone
let gone = try two.store.shelves()[0]
check(!gone.backups.isEmpty, "something to remove")
try two.store.delete(gone)
check(!fm.fileExists(atPath: gone.url.deletingLastPathComponent().path) && fm.fileExists(atPath: two.store.root.path), "the game's folder goes, the others stay")
// Links are refused.
try fm.createSymbolicLink(at: six.path("Documents/Save/link"), withDestinationURL: work); fails("link") { try six.backUp() }
print("PASS: saves.")
