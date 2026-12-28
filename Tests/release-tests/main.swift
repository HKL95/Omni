import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
check(StrataRelease.number("Omni 1.1 (r03)") == [1, 1, 0, 3] && StrataRelease.number("1.1 (r03)") == [1, 1, 0, 3] && StrataRelease.number("Omni 2") == [2, 0, 0, 0], "numbers")
for (next, now, newer) in [("Omni 1.1 (r04)", "1.1 (r03)", true), ("Omni 1.1 (r10)", "1.1 (r9)", true), ("Omni 1.2", "1.1 (r04)", true), ("Omni 1.10", "1.9 (r01)", true),
                           ("Omni 1.1 (r03)", "1.1 (r03)", false), ("Omni 1.0", "1.1 (r01)", false), ("Omni", "1.1 (r01)", false), ("Omni 1.x", "1.1 (r01)", false)] {
    check(StrataRelease.isNewer(next, than: now) == newer, next + " after " + now)
}
func newest(_ data: Data, _ bundled: Bool, beta: Bool = false) -> StrataRelease? { StrataRelease.newest(data, bundled: bundled, beta: beta) }
func json(_ host: String = "github.com", draft: Bool = false) -> Data {
    let base = "https://\(host)/HKL95/Omni/releases"
    return Data("""
    {"name": "Omni 1.1 (r04)", "html_url": "\(base)/tag/v1.1", "draft": \(draft), "prerelease": false, "assets": [
      {"name": "Omni+SideStore.ipa", "size": 57, "browser_download_url": "\(base)/download/v1.1/Omni%2BSideStore.ipa"},
      {"name": "Omni.ipa", "size": 38, "browser_download_url": "\(base)/download/v1.1/Omni.ipa"}]}
    """.utf8)
}
let full = newest(json(), true), plain = newest(json(), false)
check(full?.bytes == 57 && plain?.bytes == 38 && full?.title == "Omni 1.1 (r04)", "the matching file")
check(newest(json("example.com"), true) == nil && newest(json(draft: true), true) == nil && newest(Data("{}".utf8), true) == nil, "nothing from elsewhere")
let link = full!.link("sidestore")!, items = URLComponents(url: link, resolvingAgainstBaseURL: false)!.queryItems!
check(link.host == "install" && items.count == 1 && items[0].value == full!.file.absoluteString, "SideStore reads the same address")
if CommandLine.arguments.count > 1 { print(StrataRelease.newest(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), bundled: true, beta: true) as Any) }
// Betas are only offered to those who asked, and the highest version wins whatever the order
func item(_ name: String, _ beta: Bool) -> String { #"{"name":"\#(name)","html_url":"https://github.com/HKL95/Omni/releases/tag/x","draft":false,"prerelease":\#(beta),"assets":[{"name":"Omni.ipa","size":1,"browser_download_url":"https://github.com/HKL95/Omni/releases/download/x/Omni.ipa"}]}"# }
let list = Data(("[" + [item("Omni 1.1 (r06)", false), item("Omni 1.2 (r02) Beta", true), item("Omni 1.0", false), item("Something 9", true).replacingOccurrences(of: "HKL95", with: "other")].joined(separator: ",") + "]").utf8)
check(newest(list, false, beta: true)?.title == "Omni 1.2 (r02) Beta" && newest(list, false)?.title == "Omni 1.1 (r06)", "betas by choice")
check(StrataRelease.isNewer("Omni 1.2 (r03)", than: "1.2 (r02)") && StrataRelease.feed(beta: false).path.hasSuffix("/latest"), "from a beta to its release")
print("PASS: release.")
