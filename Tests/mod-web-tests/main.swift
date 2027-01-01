import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: " + what); exit(1) } }
let W = StrataModWebLogic.self

let list = Data(#"{"_aRecords":[{"_idRow":1,"_sModelName":"Mod","_sName":"Fine","_nLikeCount":3,"_aSubmitter":{"_sName":"me"},"_aPreviewMedia":{"_aImages":[{"_sBaseUrl":"https://images.gamebanana.com/img/ss/mods","_sFile":"a.jpg"}]}},{"_idRow":2,"_sModelName":"Mod","_sName":"Rated","_bHasContentRatings":true},{"_idRow":3,"_sModelName":"Tool","_sName":"Tool"},{"_idRow":4,"_sModelName":"Game","_sName":"A Game"}]}"#.utf8)
check(W.mods(list).map(\.name) == ["Fine"] && W.mods(list)[0].picture != nil, "mods")
check(W.games(list) == [StrataModWebLogic.Game(id: 4, name: "A Game")], "games")

let files = Data(#"{"_aFiles":[{"_sFile":"ok.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/1","_sMd5Checksum":"AB","_sAvState":"done","_sAvResult":"clean"},{"_sFile":"bad.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/2","_sAvResult":"infected"},{"_sFile":"wait.zip","_nFilesize":10,"_sDownloadUrl":"https://gamebanana.com/dl/3","_sAvState":"queued","_sAvResult":"clean"},{"_sFile":"far.zip","_nFilesize":10,"_sDownloadUrl":"https://evil.example/dl/4","_sAvState":"done","_sAvResult":"clean"},{"_sFile":"huge.zip","_nFilesize":900000000,"_sDownloadUrl":"https://gamebanana.com/dl/5","_sAvState":"done","_sAvResult":"clean"}]}"#.utf8)
check(W.cleanFiles(files).map(\.name) == ["ok.zip"], "clean files only: \(W.cleanFiles(files).map(\.name))")
check(W.cleanFiles(Data(#"{"_bIsTrashed":true,"_aFiles":[]}"#.utf8)).isEmpty, "trashed")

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
print("PASS: mod web logic.")
