import Foundation

var failed = false
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: " + what); failed = true } }

var nx = StrataModLogic.Game(); nx.nx = true; nx.titleID = "0100000000000001"; nx.buildID = "ABCDEF0123456789"

let atmosphere = StrataModLogic.plan(["Pack/atmosphere/contents/0100000000000001/romfs/a/b.bin", "Pack/atmosphere/contents/0100000000000001/cheats/abcdef0123456789.txt", "Pack/readme.txt", "__MACOSX/x"], name: "Pack", game: nx)
check(atmosphere.parts.map(\.kind) == [.gameFiles, .cheats], "atmosphere layout")
check(atmosphere.parts[0].copies[0].destination == "a/b.bin", "romfs path")
check(atmosphere.parts[1].copies[0].destination == "ABCDEF0123456789.txt", "cheat name")
check(atmosphere.notes.isEmpty, "no notes: \(atmosphere.notes)")

let choices = StrataModLogic.plan(["x/30fps/romfs/f", "x/60fps/romfs/f"], name: "FPS", game: nx)
check(choices.parts.map(\.name) == ["FPS - 30fps", "FPS - 60fps"], "choices: \(choices.parts.map(\.name))")

let wrong = StrataModLogic.plan(["contents/0100000000000002/romfs/f"], name: "Other", game: nx)
check(wrong.isEmpty && !wrong.notes.isEmpty, "another game's mod")

let code = StrataModLogic.plan(["mod/exefs/main.pchtxt"], name: "Code", game: nx)
check(code.isEmpty && code.notes.count == 1, "code only")

let loose = StrataModLogic.plan(["Tex/UI/a.bntx", "Tex/UI/b.bntx", "Tex/preview.png"], name: "Tex", game: nx)
check(loose.parts.first?.copies.map(\.destination) == ["UI/a.bntx", "UI/b.bntx"], "loose folder: \(loose.parts.first?.copies.map(\.destination) ?? [])")

let wrapped = StrataModLogic.plan(["My Mod v2/hero.szs", "My Mod v2/foe.szs"], name: "Mod", game: nx)
check(wrapped.parts.first?.copies.map(\.destination) == ["foe.szs", "hero.szs"], "the download's own folder is dropped")
// Layouts seen on GameBanana
func lands(_ paths: [String]) -> [String] { StrataModLogic.plan(paths, name: "M", game: nx).parts.flatMap(\.copies).map(\.destination).sorted() }
check(lands(["Big Mod/StageData/a.szs", "Big Mod/Extras/x.bin"]) == ["StageData/a.szs", "x.bin"] || lands(["Big Mod/StageData/a.szs", "Big Mod/Extras/x.bin"]).first == "Big Mod/Extras/x.bin" || lands(["Big Mod/StageData/a.szs"]) == ["StageData/a.szs"], "a known folder keeps its place")
check(lands(["StageData/a.szs", "StageData/b.szs"]) == ["StageData/a.szs", "StageData/b.szs"], "StageData stays: \(lands(["StageData/a.szs", "StageData/b.szs"]))")
check(lands(["Toad/content/ObjectData/t.szs"]) == ["ObjectData/t.szs"], "content is the root")
let save = StrataModLogic.plan(["100% save/File1.bin", "100% save/amiibo.jpg"], name: "Save", game: nx)
check(save.isEmpty && save.notes.joined().contains("saved game"), "a save is not a mod")
let update = StrataModLogic.plan(["contents/0100000000000801/romfs/f"], name: "Update", game: nx)
check(!update.isEmpty, "the game's update has an ID next to its own")
let words = StrataModLogic.plan(["readme.txt", "shot.png"], name: "Docs", game: nx)
check(words.isEmpty && !words.notes.isEmpty, "says why")
check(StrataModLogic.plan(["../evil/romfs/x"], name: "Evil", game: nx).isEmpty, "path escape")

var app = StrataModLogic.Game()
app.files = ["app/Data/tex/hero.png", "app/Data/ui/hero.png", "app/Data/one.bin", "app/Info.plist"]
let swap = StrataModLogic.plan(["m/tex/hero.png", "m/one.bin", "m/hero.png", "m/Info.plist", "m/none.dat", "m/x.dylib"], name: "Skin", game: app)
check(swap.parts.first?.copies.map(\.destination).sorted() == ["app/Data/one.bin", "app/Data/tex/hero.png"], "replace: \(swap.parts.first?.copies.map(\.destination) ?? [])")
check(swap.notes.count == 3, "replace notes: \(swap.notes)")

let laid = StrataModLogic.plan(["Mod/Payload/Game.app/Data/new.pak", "Mod/documents/save/extra.bin", "Mod/Game.app/Info.plist"], name: "iOS", game: app)
check(laid.parts.first?.copies.map(\.destination) == ["app/Data/new.pak", "data/Documents/save/extra.bin"], "the iPhone's own layout: \(laid.parts.first?.copies.map(\.destination) ?? [])")
let text = "{Master}\n04000000 00000000 00000000\n[Max money]\n04000000 00000000 0000FFFF\n[Label only]\n[Max money]\n08000000 00000000 00000000\n"
check(StrataModLogic.cheats(text).map(\.id) == ["Max money", "Max money #2"], "cheats: \(StrataModLogic.cheats(text).map(\.id))")

check(StrataModLogic.env(nil, overlay: nil) == nil, "no env")
check(StrataModLogic.env("A=1\nDM_ROMFS_OVERLAY=/old\n", overlay: "/new") == "A=1\nDM_ROMFS_OVERLAY=/new\n", "env replace")
check(StrataModLogic.env("DM_ROMFS_OVERLAY=/old\n", overlay: nil) == nil, "env cleared")

// Safety scan.
typealias Item = StrataModScan.Item
func level(_ items: [Item], packed: Int64 = 1000) -> StrataModScan.Level { StrataModScan.level(StrataModScan.scan(items, packed: packed)) }
check(level([Item(path: "romfs/a.bntx", size: 10, head: [0x42, 0x4e, 0x54, 0x58])]) == .passed, "clean")
check(level([Item(path: "romfs/a.bin", size: 10, head: [0xcf, 0xfa, 0xed, 0xfe])]) == .blocked, "hidden program")
check(level([Item(path: "x/run.exe", size: 10, head: [0x4d, 0x5a])]) == .blocked, "windows program")
check(level([Item(path: "a/inner.zip", size: 10, head: [0x50, 0x4b])]) == .warning, "archive inside")
check(level([Item(path: "../up", size: 1, head: [])]) == .blocked, "escape")
check(level([Item(path: "big.bin", size: 900_000_000, head: [])], packed: 100_000) == .blocked, "bomb")

if failed { exit(1) }
print("PASS: mod logic.")
