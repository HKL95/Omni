import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
check(StrataRelease.number("Omni 1.1 (r03)") == [1, 1, 0, 3] && StrataRelease.number("1.1 (r03)") == [1, 1, 0, 3] && StrataRelease.number("Omni 2") == [2, 0, 0, 0], "numbers")
for (next, now, newer) in [("Omni 1.1 (r04)", "1.1 (r03)", true), ("Omni 1.1 (r10)", "1.1 (r9)", true), ("Omni 1.2", "1.1 (r04)", true), ("Omni 1.10", "1.9 (r01)", true),
                           ("Omni 1.1 (r03)", "1.1 (r03)", false), ("Omni 1.0", "1.1 (r01)", false), ("Omni", "1.1 (r01)", false), ("Omni 1.x", "1.1 (r01)", false)] {
    check(StrataRelease.isNewer(next, than: now) == newer, next + " after " + now)
}
func json(_ host: String = "github.com", draft: Bool = false) -> Data {
    let base = "https://\(host)/HKL95/Omni/releases"
    return Data("""
    {"name": "Omni 1.1 (r04)", "html_url": "\(base)/tag/v1.1", "draft": \(draft), "prerelease": false, "assets": [
      {"name": "Omni+SideStore.ipa", "size": 57, "browser_download_url": "\(base)/download/v1.1/Omni%2BSideStore.ipa"},
      {"name": "Omni.ipa", "size": 38, "browser_download_url": "\(base)/download/v1.1/Omni.ipa"}]}
    """.utf8)
}
let full = StrataRelease(json(), bundled: true), plain = StrataRelease(json(), bundled: false)
check(full?.bytes == 57 && plain?.bytes == 38 && full?.title == "Omni 1.1 (r04)", "the matching file")
check(StrataRelease(json("example.com"), bundled: true) == nil && StrataRelease(json(draft: true), bundled: true) == nil && StrataRelease(Data("{}".utf8), bundled: true) == nil, "nothing from elsewhere")
let link = full!.link("sidestore")!, items = URLComponents(url: link, resolvingAgainstBaseURL: false)!.queryItems!
check(link.host == "install" && items.count == 1 && items[0].value == full!.file.absoluteString, "SideStore reads the same address")
if CommandLine.arguments.count > 1 { print(StrataRelease(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), bundled: true) as Any) }
print("PASS: release.")
