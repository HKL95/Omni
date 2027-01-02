import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: " + what); exit(1) } }
let W = StrataModWebLogic.self

let list = Data(#"{"_aRecords":[{"_idRow":1,"_sModelName":"Mod","_sName":"Fine","_nLikeCount":3,"_aSubmitter":{"_sName":"me"},"_aPreviewMedia":{"_aImages":[{"_sBaseUrl":"https://images.gamebanana.com/img/ss/mods","_sFile":"a.jpg"}]}},{"_idRow":2,"_sModelName":"Mod","_sName":"Rated","_bHasContentRatings":true},{"_idRow":3,"_sModelName":"Tool","_sName":"Tool"},{"_idRow":4,"_sModelName":"Game","_sName":"A Game"}]}"#.utf8)
check(W.mods(list).map(\.name) == ["Fine"] && W.mods(list)[0].picture != nil, "mods")
check(W.games(list) == [StrataModWebLogic.Game(id: 4, name: "A Game")], "games")

let files = Data(#"{"_aFiles":[{"_sFile":"ok.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/1","_sMd5Checksum":"AB","_sAvState":"done","_sAvResult":"clean"},{"_sFile":"bad.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/2","_sAvResult":"infected"},{"_sFile":"wait.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/3","_sAvState":"queued","_sAvResult":"clean"},{"_sFile":"far.zip","_nFilesize":10,"_sDownloadUrl":"https://evil.example/dl/4","_sAvState":"done","_sAvResult":"clean"},{"_sFile":"huge.zip","_nFilesize":900000000,"_sDownloadUrl":"https://gamebanana.com/dl/5","_sAvState":"done","_sAvResult":"clean"}]}"#.utf8)
check(W.cleanFiles(files).map(\.name) == ["ok.zip"], "clean files only: \(W.cleanFiles(files).map(\.name))")
check(W.cleanFiles(Data(#"{"_bIsTrashed":true,"_aFiles":[]}"#.utf8)).isEmpty, "trashed")

for good in ["gamebanana.com", "files.gamebanana.com", "filecache1.gamebanana.com", "filecache07.gamebanana.com"] { check(W.allowed(URL(string: "https://\(good)/x.zip")!), "mirror \(good)") }
for bad in ["filecache.gamebanana.com", "filecache07x.gamebanana.com", "filecache1234.gamebanana.com", "gamebanana.com.evil.net", "evilgamebanana.com"] { check(!W.allowed(URL(string: "https://\(bad)/x.zip")!), "not \(bad)") }
let page = W.details(Data("""
{"_sName":"Skin","_sText":"<p>Hello &amp; welcome</p><ul><li>one</li></ul><script>bad()</script>","_aSubmitter":{"_sName":"Ann"},"_nDownloadCount":7,
 "_aPreviewMedia":{"_aImages":[{"_sBaseUrl":"https://images.gamebanana.com/img/ss/mods","_sFile":"a.jpg","_sFile530":"530_a.jpg"},{"_sBaseUrl":"https://evil.example/x","_sFile":"b.jpg"}]}}
""".utf8))
check(page.name == "Skin" && page.author == "Ann" && page.downloads == 7, "preview facts")
check(page.text == "Hello & welcome\n\n• one" || page.text == "Hello & welcome\n• one", "plain text: \(page.text.debugDescription)")
check(page.pictures.map(\.absoluteString) == ["https://images.gamebanana.com/img/ss/mods/530_a.jpg"], "only GameBanana pictures")
check(W.link("gamebanana.com/mods/12345") == .mod(12345), "page link")
check(W.link("https://example.org/a.zip") == .direct(URL(string: "https://example.org/a.zip")!), "direct")
check(W.link("http://example.org/a.zip") == .refused && W.link("https://example.org/page") == .refused, "refused")
check(W.searchName("Zelda: Tears™ (v1.2) [USA]") == "Zelda Tears", "search name: \(W.searchName("Zelda: Tears™ (v1.2) [USA]"))")
check(W.safeFile("../../.x.zip") == "mod.x.zip" && W.safeFile("a b.zip") == "a b.zip", "file name")
check(W.mods(game: 7, search: "a&b", page: 1)!.absoluteString.contains("a%26b"), "search is encoded")
let db = Data(#"{"ABCDEF0123456789":{"[Max]":"[Max]\n04000000 00000000 0000FFFF\n\n","[Bad]":"[Bad]\nrm -rf everything\n","[Old]":"[Old]\n04000000 00000000 00000001\n"}}"#.utf8)
let got = W.cheatText(db, build: "abcdef0123456789", have: "[Old]\n04000000 00000000 00000001\n")
check(got.count == 1 && got.text.hasPrefix("[Max]"), "cheats: \(got)")
check(W.cheatText(db, build: "0000000000000000", have: "").count == 0, "other version")
check(W.cheats(title: "../x") == nil && W.cheats(title: "0100000000010000") != nil, "title")
// Sources.
typealias S = StrataModSource
check(S.decode("").map(\.id) == ["gamebanana", "cheatdb"], "built in")
check(S.make("github.com/someone/mods")?.kind == .github && S.make("https://a.example/list.json")?.kind == .list && S.make("https://a.example/{TITLE_ID}.json")?.kind == .cheats, "kinds")
check(S.make("http://a.example/list.json") == nil && S.make("https://a.example/page") == nil, "refused")
var saved = S.decode(""); saved[0].on = false; saved.append(S.make("github.com/a/b")!)
let back = S.decode(S.encode(saved))
check(back.count == 3 && !back[0].on && back[1].on && back[2].name == "a/b", "kept")
let offered = Data(#"{"mods":[{"name":"Mine","url":"https://a.example/m.zip","game":"Zelda"},{"name":"Other","url":"https://a.example/o.zip","game":"Mario"},{"name":"Any","url":"https://a.example/x.7z"},{"name":"Bad","url":"https://a.example/run.exe"},{"name":"Plain","url":"http://a.example/m.zip"}]}"#.utf8)
check(S.offers(list: offered, game: "The Legend of Zelda", title: "0100000000010000").map(\.name) == ["Mine", "Any"], "list")
let releases = Data(#"[{"tag_name":"v1","assets":[{"name":"m.zip","browser_download_url":"https://github.com/a/b/releases/download/v1/m.zip"},{"name":"s.apk","browser_download_url":"https://github.com/a/b/releases/download/v1/s.apk"}]}]"#.utf8)
check(S.offers(releases: releases).map(\.name) == ["m.zip"], "releases")
check(S.cheatAddress("https://a.example/{TITLE_ID}.json", title: "0100abc000010000")?.absoluteString == "https://a.example/0100ABC000010000.json", "cheat address")
print("PASS: mod web logic.")
