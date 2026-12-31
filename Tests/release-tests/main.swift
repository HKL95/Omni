import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
check(StrataRelease.number("Omni 1.4.0.3") == [1, 4, 0, 3] && StrataRelease.number("1.4.0.10") == [1, 4, 0, 10] && StrataRelease.number("Omni 1.1 (r03)") == [1, 1, 0, -997] && StrataRelease.number("Omni 1.2.3.4.5") == nil, "numbers")
for (next, now, newer) in [("Omni 1.4.0.0", "1.4 (r08)", true), ("Omni 1.4.0.0", "1.2 (r08)", true), ("Omni 1.4 (r09) Beta", "1.4.0.0", false), ("Omni 1.4.0.10", "1.4.0.9", true),
                           ("Omni 1.4.1.0", "1.4.0.10", true), ("Omni 1.4.0.1 Beta", "1.4.0.0", true), ("Omni 1.4.0.0", "1.4.0.0", false), ("Omni 1.5 (r01)", "1.4.0.7", true)] {
    check(StrataRelease.isNewer(next, than: now) == newer, next + " after " + now)
}
for (next, now, newer) in [("Omni 1.1 (r04)", "1.1 (r03)", true), ("Omni 1.1 (r10)", "1.1 (r9)", true), ("Omni 1.2", "1.1 (r04)", true), ("Omni 1.10", "1.9 (r01)", true),
                           ("Omni 1.1 (r03)", "1.1 (r03)", false), ("Omni 1.0", "1.1 (r01)", false), ("Omni", "1.1 (r01)", false), ("Omni 1.x", "1.1 (r01)", false)] {
    check(StrataRelease.isNewer(next, than: now) == newer, next + " after " + now)
}
func newest(_ data: Data, beta: Bool = false) -> StrataRelease? { StrataRelease.newest(data, beta: beta) }
func json(_ host: String = "github.com", draft: Bool = false) -> Data {
    let base = "https://\(host)/HKL95/Omni/releases"
    return Data("""
    {"name": "Omni 1.1 (r04)", "html_url": "\(base)/tag/v1.1", "draft": \(draft), "prerelease": false, "assets": [
      {"name": "Omni+SideStore.ipa", "size": 57, "browser_download_url": "\(base)/download/v1.1/Omni%2BSideStore.ipa"},
      {"name": "Omni.ipa", "size": 38, "browser_download_url": "\(base)/download/v1.1/Omni.ipa"}]}
    """.utf8)
}
let full = newest(json())
check(full?.files[.full]?.bytes == 57 && full?.files[.plain]?.bytes == 38 && full?.title == "Omni 1.1 (r04)", "the matching file")
check(newest(json("example.com")) == nil && newest(json(draft: true)) == nil && newest(Data("{}".utf8)) == nil, "nothing from elsewhere")
let link = full!.link(.full, "sidestore")!, items = URLComponents(url: link, resolvingAgainstBaseURL: false)!.queryItems!
check(link.host == "install" && items.count == 1 && items[0].value == full!.files[.full]!.address.absoluteString, "SideStore reads the same address")
if CommandLine.arguments.count > 1 { print(StrataRelease.newest(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), beta: true) as Any) }
// Betas are only offered to those who asked, and the highest version wins whatever the order
func item(_ name: String, _ beta: Bool) -> String { #"{"name":"\#(name)","html_url":"https://github.com/HKL95/Omni/releases/tag/x","draft":false,"prerelease":\#(beta),"assets":[{"name":"Omni.ipa","size":1,"browser_download_url":"https://github.com/HKL95/Omni/releases/download/x/Omni.ipa"}]}"# }
let list = Data(("[" + [item("Omni 1.1 (r06)", false), item("Omni 1.2 (r02) Beta", true), item("Omni 1.0", false), item("Something 9", true).replacingOccurrences(of: "HKL95", with: "other")].joined(separator: ",") + "]").utf8)
check(newest(list, beta: true)?.title == "Omni 1.2 (r02) Beta" && newest(list)?.title == "Omni 1.1 (r06)", "betas by choice")
check(StrataRelease.isNewer("Omni 1.2 (r03)", than: "1.2 (r02)") && StrataRelease.feed(beta: false).path.hasSuffix("/latest"), "from a beta to its release")
check(newest(list)?.link(.full, "sidestore") == nil && newest(list)?.link(.plain, "altstore") != nil, "a release with one file")
// Who installs it: told where it is certain, asked where it isn't
func way(_ bundled: Bool, _ store: StrataInstaller.Store, _ reachable: Bool = true, _ chosen: String? = nil) -> StrataInstaller? { .known(bundled: bundled, store: store, reachable: reachable, chosen: chosen) }
check(way(true, .unknown) == .builtIn && way(false, .sideStore) == .sideStore && way(false, .altStore) == .altStore, "told")
check(way(false, .sideStore, false) == nil && way(false, .unknown) == nil, "asked")
check(way(false, .unknown, true, "file") == .file && way(false, .sideStore, true, "builtIn") == .sideStore && way(true, .sideStore, true, "sideStore") == .builtIn, "an earlier answer, while it still applies")
// How the extensions were signed
func signed(_ id: String) -> Data { Data([0x30, 0x82]) + Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>UUID</key><string>\(id)</string></dict></plist>".utf8) + Data([0]) }
check(StrataExtensions.read(main: signed("A"), part: signed("A"), installed: true) == .mainProfile && StrataExtensions.read(main: signed("A"), part: signed("B"), installed: true) == .ownIDs, "main profile or own IDs")
check(StrataExtensions.read(main: signed("A"), part: nil, installed: true) == .unknown && StrataExtensions.read(main: nil, part: nil, installed: false) == .missing && StrataExtensions.missing.answer == "Use Main Profile", "neither")
print("PASS: release.")

// BariStore: a-Shell decodes what follows the scheme once and runs it as a command.
func ran(_ link: URL?) -> String { (link?.absoluteString ?? "").replacingOccurrences(of: "ashell://", with: "").removingPercentEncoding ?? "" }
let ipa = URL(string: "https://github.com/HKL95/Omni/releases/download/v1.2-beta/Omni%2BSideStore.ipa")!
precondition(ran(StrataBariStore.refresh) == "baristore refresh")
precondition(ran(StrataBariStore.install(ipa)) == "baristore open ipa '\(ipa.absoluteString)'")
precondition(StrataBariStore.refresh?.scheme == "ashell")
precondition(StrataInstaller.choices(bundled: true) == [.builtIn, .bariStore, .file])
print("PASS: BariStore links.")

// The notes, as the update window shows them.
precondition(StrataRelease.lines("## New\r\n\r\n- **One:** text\nplain") == ["New", "• **One:** text", "plain"])
let noted = Data(#"{"name":"Omni 9.0","html_url":"https://github.com/HKL95/Omni/releases/tag/v9.0","draft":false,"prerelease":false,"body":"- a","assets":[{"name":"Omni.ipa","size":1,"browser_download_url":"https://github.com/HKL95/Omni/releases/download/v9.0/Omni.ipa"}]}"#.utf8)
precondition(StrataRelease.newest(noted, beta: false)?.notes == "- a")
print("PASS: release notes.")
// Numbering started again: the two 1.4 releases still on GitHub are never offered.
let restarted = Data(#"[{"name":"Omni 1.4.0.1","html_url":"https://github.com/HKL95/Omni/releases/tag/v1.4.0.1","draft":false,"prerelease":false,"body":"","assets":[{"name":"Omni.ipa","size":1,"browser_download_url":"https://github.com/HKL95/Omni/releases/download/v1.4.0.1/Omni.ipa"}]},{"name":"Omni 1.0.0.0","html_url":"https://github.com/HKL95/Omni/releases/tag/v1.0.0.0","draft":false,"prerelease":false,"body":"","assets":[{"name":"Omni.ipa","size":1,"browser_download_url":"https://github.com/HKL95/Omni/releases/download/v1.0.0.0/Omni.ipa"}]}]"#.utf8)
check(StrataRelease.newest(restarted, beta: false)?.title == "Omni 1.0.0.0", "the retired releases are skipped")
check(!StrataRelease.isNewer("Omni 1.0.0.0", than: "1.0.0.0") && StrataRelease.isNewer("Omni 1.0.0.1", than: "1.0.0.0") && StrataRelease.isNewer("Omni 1.0.0.0", than: "1.0"), "the new series")
