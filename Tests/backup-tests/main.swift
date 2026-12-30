import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent("omni-backup-" + UUID().uuidString)
func put(_ url: URL, _ text: String) { try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try! Data(text.utf8).write(to: url) }
func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
func store(_ phone: String) -> StrataBackupStore {
    let home = base.appendingPathComponent(phone)
    return StrataBackupStore(root: cloud, parts: ["Settings": home.appendingPathComponent("Settings"), "Wallpapers": home.appendingPathComponent("Artwork/Wallpapers"), "Game Pictures": home.appendingPathComponent("Artwork")])
}
let cloud = base.appendingPathComponent("Omni"), old = base.appendingPathComponent("old"), new = base.appendingPathComponent("new")
try! fm.createDirectory(at: cloud, withIntermediateDirectories: true)
put(cloud.appendingPathComponent("Saves/Game/save.dat"), "save"); put(cloud.appendingPathComponent("Wallpapers/mine.txt"), "not Omni's")
put(old.appendingPathComponent("Settings/Settings.plist"), "s1"); put(old.appendingPathComponent("Artwork/Wallpapers/a.jpg"), "aaa"); put(old.appendingPathComponent("Artwork/Covers/b.jpg"), "bbb")
let first = store("old")
check(try! first.state(seen: nil) == .none, "no backup yet")
let one = try! first.backUp(over: nil, device: "Old", full: false)
check(Set(one.files.keys) == ["Settings/Settings.plist", "Wallpapers/a.jpg", "Game Pictures/Covers/b.jpg"], "each kind once, in its own folder")
check(text(cloud.appendingPathComponent("Omni UI/Wallpapers/a.jpg")) == "aaa", "copied")
if case .mine(let again) = try! first.state(seen: one.id) { check(try! first.backUp(over: again, device: "Old", full: false) == again, "nothing written when nothing changed") } else { check(false, "ours") }
try! fm.removeItem(at: old.appendingPathComponent("Artwork/Wallpapers/a.jpg")); put(old.appendingPathComponent("Artwork/Covers/b.jpg"), "changed")
let two = try! first.backUp(over: one, device: "Old", full: false)
check(text(cloud.appendingPathComponent("Omni UI/Wallpapers/a.jpg")) == nil && text(cloud.appendingPathComponent("Omni UI/Other Pictures/Covers/b.jpg")) == "changed", "follows changes")
check(text(cloud.appendingPathComponent("Wallpapers/mine.txt")) == "not Omni's" && text(cloud.appendingPathComponent("Saves/Game/save.dat")) == "save", "other files are left alone")
// A new iPhone
let second = store("new")
put(new.appendingPathComponent("Settings/Settings.plist"), "fresh")
guard case .other(let found) = try! second.state(seen: nil) else { check(false, "a new iPhone must ask"); exit(1) }
let stage = base.appendingPathComponent("stage")
check(try! second.fetch(found, to: stage).isEmpty && text(new.appendingPathComponent("Settings/Settings.plist")) == "fresh", "fetching changes nothing")
try! second.apply(found, from: stage)
check(text(new.appendingPathComponent("Settings/Settings.plist")) == "s1" && text(new.appendingPathComponent("Artwork/Covers/b.jpg")) == "changed", "restored")
if case .other = try! first.state(seen: one.id) {} else { check(false, "a newer backup from elsewhere must ask") }
try! fm.removeItem(at: cloud.appendingPathComponent("Omni UI/Other Pictures/Covers/b.jpg"))
check(try! second.fetch(two, to: stage) == ["Game Pictures/Covers/b.jpg"], "missing files are named")
_ = try! first.backUp(over: two, device: "Old", full: true)
check(text(cloud.appendingPathComponent("Omni UI/Other Pictures/Covers/b.jpg")) == "changed", "a full backup repairs the folder")
// A folder for each game
let sorted = StrataBackupStore(root: cloud, parts: first.parts, owner: { $0.hasPrefix("Game Pictures/") ? "Zelda: DX" : nil })
let three = try! first.manifest()!, four = try! sorted.backUp(over: three, device: "Old", full: false)
let place = four.place("Game Pictures/Covers/b.jpg")
check(place.hasPrefix("Games/Zelda_ DX/Pictures/Icon ") && place.hasSuffix(".jpg") && text(cloud.appendingPathComponent(place)) == "changed", "sorted by game: " + place)
check(!fm.fileExists(atPath: cloud.appendingPathComponent("Omni UI/Other Pictures").path) && fm.fileExists(atPath: cloud.appendingPathComponent("Omni UI/Omni Backup.json").path), "the old folder is gone")
check(text(cloud.appendingPathComponent("Wallpapers/mine.txt")) == "not Omni's", "still left alone")
check(try! sorted.backUp(over: four, device: "Old", full: false) == four, "stays put")
check(try! second.fetch(four, to: stage).isEmpty && text(stage.appendingPathComponent("Game Pictures/Covers/b.jpg")) == "changed", "comes back to its own place")
let renamed = StrataBackupStore(root: cloud, parts: first.parts, owner: { $0.hasPrefix("Game Pictures/") ? "zelda_ dx" : nil })
let five = try! renamed.backUp(over: four, device: "Old", full: false)
check(text(cloud.appendingPathComponent(five.place("Game Pictures/Covers/b.jpg"))) == "changed", "only capitals changed")
var bad = four; bad.places = ["Game Pictures/Covers/b.jpg": "../old/Settings/Settings.plist"]
check(try! second.fetch(bad, to: stage).contains("Game Pictures/Covers/b.jpg"), "a place outside is not followed")
try! fm.removeItem(at: old.appendingPathComponent("Artwork/Covers/b.jpg"))
_ = try! sorted.backUp(over: try! sorted.backUp(over: five, device: "Old", full: true), device: "Old", full: false)
check(!fm.fileExists(atPath: cloud.appendingPathComponent("Games/zelda_ dx").path), "a removed game leaves nothing")
for bad in ["../x", "Wallpapers/../../x", "Unknown/x", "Wallpapers", "Wallpapers//x", "/etc/x"] { check(second.local(bad) == nil, "refused: " + bad) }
// The folder of an earlier version is rearranged
let before = base.appendingPathComponent("Before"), was = base.appendingPathComponent("was")
put(was.appendingPathComponent("Wallpapers/w.jpg"), "w"); put(was.appendingPathComponent("Sounds/Found Music.json"), "{}"); put(was.appendingPathComponent("Details/Zelda/Music.json"), "{}")
let moving = StrataBackupStore(root: before, parts: ["Wallpapers": was.appendingPathComponent("Wallpapers"), "Game Music": was.appendingPathComponent("Sounds"), StrataBackupDetails.part: was.appendingPathComponent("Details")])
let entry = moving.current()["Wallpapers/w.jpg"]!
put(before.appendingPathComponent("Wallpapers/w.jpg"), "w"); put(before.appendingPathComponent("Game Music/Found Music.json"), "{}")
let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
try! encoder.encode(StrataBackupStore.Manifest(id: "old", device: "Old", date: Date(), files: ["Wallpapers/w.jpg": entry, "Game Music/Found Music.json": entry])).write(to: before.appendingPathComponent("Omni Backup.json"))
guard case .mine(let earlier) = try! moving.state(seen: "old") else { check(false, "the earlier list is found"); exit(1) }
check(try! moving.fetch(earlier, to: stage).isEmpty, "an earlier backup can still be restored")
_ = try! moving.backUp(over: earlier, device: "Old", full: false)
check((fm.enumerator(atPath: before.path)!.allObjects as! [String]).filter { !$0.hasSuffix("/") && $0.contains(".") }.sorted() == ["Games/Zelda/Music.json", "Omni UI/Omni Backup.json", "Omni UI/Wallpapers/w.jpg"], "only Games and Omni UI")
check(try! fm.contentsOfDirectory(atPath: before.path).sorted() == ["Games", "Omni UI"], "no empty folders")
// A list for each game
let whole: [String: Any] = ["StrataMusicChoices": ["shared:z.app": "off", "shared:hid.app": "auto"], "StrataMusicRemoved": ["shared:z.app": ["o/a"]], "StrataAppIcons": ["shared:m.app": "i.png"], "LiveBoardMode": "ios",
    "LiveBoardConsoleArtwork": ["shared:cover:shared:z.app": "c.jpg", "background:shared:hid.app": "h.jpg"], "StrataMorePictures": ["background:shared:z.app", "background:shared:hid.app"],
    "StrataOriginalPictures": #"{"tall:shared:z.app":{"file":"o.jpg","x":0.5,"y":0.5,"zoom":1}}"#]
let heard: [String: Any] = ["shared:z.app": ["stamp": "2"], "online|shared:z.app": ["stamp": "4"], "shared:hid.app": ["stamp": "9"]]
var rest = whole; let lists = StrataBackupDetails.split(&rest, found: heard, games: ["shared:z.app": "Zelda", "shared:m.app": "Mario"])
check(Set(lists.keys) == ["Zelda/Music.json", "Zelda/Pictures.json", "Mario/Pictures.json"], "one list per game")
check(!lists.values.contains { "\($0)".contains("hid.app") } && "\(rest)".contains("hid.app") && !"\(rest)".contains("z.app"), "hidden games are never named, and nothing is in both")
var back = rest; let tracks = StrataBackupDetails.join(&back, Array(lists.values))
check(NSDictionary(dictionary: back).isEqual(to: whole.merging(["StrataMorePictures": ["background:shared:hid.app", "background:shared:z.app"]]) { $1 }), "all of it comes back")
check(tracks.count == 2 && (tracks["online|shared:z.app"] as? [String: String]) == ["stamp": "4"], "and the music that was found")
let shelf = base.appendingPathComponent("lists"); try! StrataBackupDetails.write(lists, to: shelf); try! StrataBackupDetails.write(["Zelda/Music.json": lists["Zelda/Music.json"]!], to: shelf)
check((fm.enumerator(atPath: shelf.path)!.allObjects as! [String]).sorted() == ["Zelda", "Zelda/Music.json"], "lists of gone games go")
// Settings
let suite = UserDefaults(suiteName: "omni.test.a")!, other = UserDefaults(suiteName: "omni.test.b")!, plist = base.appendingPathComponent("p/Settings.plist")
suite.set(["a": "b"], forKey: "StrataAppNames"); suite.set(0.4, forKey: "StrataMusicVolume"); suite.set("secret", forKey: "StrataJITDeviceAddress")
try! StrataBackupSettings.save(suite, to: plist); try! StrataBackupSettings.load(plist, into: other)
check(other.dictionary(forKey: "StrataAppNames") as? [String: String] == ["a": "b"] && other.double(forKey: "StrataMusicVolume") == 0.4, "settings travel")
check(other.object(forKey: "StrataJITDeviceAddress") == nil, "device settings stay")
suite.set([0.2, 0.3], forKey: "StrataSharedPadDropTall"); suite.set([0.5, 0.9], forKey: "StrataPlayHandlePlaceWide")
try! StrataBackupSettings.save(suite, to: plist); try! StrataBackupSettings.load(plist, into: other)
check(other.array(forKey: "StrataSharedPadDropTall") as? [Double] == [0.2, 0.3] && other.array(forKey: "StrataPlayHandlePlaceWide") as? [Double] == [0.5, 0.9], "controller and handle positions travel")
suite.removePersistentDomain(forName: "omni.test.a"); other.removePersistentDomain(forName: "omni.test.b")
try? fm.removeItem(at: base)
print("PASS: backup.")
